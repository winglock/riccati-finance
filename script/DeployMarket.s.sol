// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { console2 } from "forge-std/console2.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IERC4626 } from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import { RiccatiScriptBase } from "./RiccatiScriptBase.s.sol";
import { RiccatiIsolatedLending, IRiccatiMaturitySeries } from "../contracts/RiccatiIsolatedLending.sol";
import { RiccatiPairVault } from "../contracts/RiccatiPairVault.sol";
import { RiccatiSeriesFactory } from "../contracts/RiccatiSeriesFactory.sol";
import { RiccatiTermMarket } from "../contracts/RiccatiTermMarket.sol";
import { RiccatiPTOracle, IPTSeriesView } from "../contracts/oracles/RiccatiPTOracle.sol";

/// @notice Creates one allowlisted term series and its isolated PT/SY lending market.
/// The Protocol Admin Safe must separately allowlist the resulting term and lending
/// market in RiccatiLoopRouter before loops become available.
contract DeployMarket is RiccatiScriptBase {
    error InvalidMarketConfiguration(string reason);
    error SourceNotApproved(address source);

    struct LendingSettings {
        address protocolAdmin;
        address guardian;
        address feeRecipient;
        uint16 maxLtvBps;
        uint16 liquidationLtvBps;
        uint16 liquidationBonusBps;
        uint16 ptStartingDiscountBps;
        uint16 originationFeeBps;
        uint16 reserveFactorBps;
        uint64 oracleMaxDelay;
        uint64 borrowCutoff;
        uint64 maturity;
        uint64 baseRatePerYear;
        uint64 slopeOnePerYear;
        uint64 slopeTwoPerYear;
        uint64 kinkUtilization;
        uint256 supplyCap;
        uint256 borrowCap;
        string label;
    }

    function run() external {
        address usdc = vm.envOr("USDC_ADDRESS", ARC_TESTNET_USDC);
        _validateNetwork(usdc);

        RiccatiSeriesFactory factory = RiccatiSeriesFactory(vm.envAddress("SERIES_FACTORY_ADDRESS"));
        IERC4626 yieldSource = IERC4626(vm.envAddress("YIELD_SOURCE_ADDRESS"));
        _requiredAddress("SERIES_FACTORY_ADDRESS", address(factory));
        _requiredAddress("YIELD_SOURCE_ADDRESS", address(yieldSource));
        if (address(factory).code.length == 0) revert AddressHasNoCode(address(factory));
        if (address(yieldSource).code.length == 0) revert AddressHasNoCode(address(yieldSource));
        if (!factory.isYieldSourceAllowed(address(yieldSource))) {
            revert SourceNotApproved(address(yieldSource));
        }
        if (yieldSource.asset() != usdc) revert InvalidMarketConfiguration("yield source asset is not USDC");

        LendingSettings memory settings = _lendingSettings(factory);
        if (factory.owner() != settings.protocolAdmin) {
            revert InvalidMarketConfiguration("factory owner differs from PROTOCOL_ADMIN");
        }

        address deployer = _startConfiguredBroadcast();
        if (
            vm.envOr("ENFORCE_ROLE_SEPARATION", true)
                && (deployer == settings.protocolAdmin
                    || deployer == settings.guardian
                    || settings.protocolAdmin == settings.guardian)
        ) revert RoleSeparationRequired();
        RiccatiTermMarket termMarket = factory.createSeries(yieldSource, settings.maturity, settings.label);
        RiccatiPairVault pairVault = new RiccatiPairVault(termMarket, settings.label);
        RiccatiPTOracle oracle =
            new RiccatiPTOracle(IPTSeriesView(address(termMarket)), settings.ptStartingDiscountBps);
        RiccatiIsolatedLending lendingMarket = _deployLending(usdc, termMarket, oracle, settings);
        vm.stopBroadcast();

        console2.log("Riccati market deployment simulation complete");
        console2.log("deployer", deployer);
        console2.log("termMarket", address(termMarket));
        console2.log("principalToken", address(termMarket.principalToken()));
        console2.log("yieldToken", address(termMarket.yieldToken()));
        console2.log("pairVault", address(pairVault));
        console2.log("ptOracle", address(oracle));
        console2.log("lendingMarket", address(lendingMarket));
        console2.log("ADMIN ACTION REQUIRED: allowlist both markets in LoopRouter");

        if (vm.envOr("WRITE_DEPLOYMENT", false)) {
            _writeMarket(deployer, yieldSource, termMarket, pairVault, oracle, lendingMarket, settings);
        }
    }

    function _lendingSettings(RiccatiSeriesFactory factory)
        internal
        view
        returns (LendingSettings memory settings)
    {
        settings.protocolAdmin = vm.envAddress("PROTOCOL_ADMIN");
        settings.guardian = vm.envAddress("GUARDIAN");
        settings.feeRecipient = factory.feeRecipient();
        settings.maxLtvBps = _toUint16("MAX_LTV_BPS", vm.envOr("MAX_LTV_BPS", uint256(6_000)));
        settings.liquidationLtvBps =
            _toUint16("LIQUIDATION_LTV_BPS", vm.envOr("LIQUIDATION_LTV_BPS", uint256(7_000)));
        settings.liquidationBonusBps =
            _toUint16("LIQUIDATION_BONUS_BPS", vm.envOr("LIQUIDATION_BONUS_BPS", uint256(500)));
        settings.ptStartingDiscountBps =
            _toUint16("PT_STARTING_DISCOUNT_BPS", vm.envOr("PT_STARTING_DISCOUNT_BPS", uint256(9_700)));
        settings.originationFeeBps =
            _toUint16("ORIGINATION_FEE_BPS", vm.envOr("ORIGINATION_FEE_BPS", uint256(5)));
        settings.reserveFactorBps =
            _toUint16("RESERVE_FACTOR_BPS", vm.envOr("RESERVE_FACTOR_BPS", uint256(1_000)));
        settings.oracleMaxDelay =
            _toUint64("ORACLE_MAX_DELAY_SECONDS", vm.envOr("ORACLE_MAX_DELAY_SECONDS", uint256(1 days)));
        settings.maturity = _toUint64("MARKET_MATURITY", vm.envUint("MARKET_MATURITY"));
        settings.borrowCutoff = _toUint64("BORROW_CUTOFF", vm.envUint("BORROW_CUTOFF"));
        settings.baseRatePerYear =
            _toUint64("BASE_RATE_PER_YEAR", vm.envOr("BASE_RATE_PER_YEAR", uint256(0.02e18)));
        settings.slopeOnePerYear =
            _toUint64("SLOPE_ONE_PER_YEAR", vm.envOr("SLOPE_ONE_PER_YEAR", uint256(0.08e18)));
        settings.slopeTwoPerYear =
            _toUint64("SLOPE_TWO_PER_YEAR", vm.envOr("SLOPE_TWO_PER_YEAR", uint256(1e18)));
        settings.kinkUtilization =
            _toUint64("KINK_UTILIZATION", vm.envOr("KINK_UTILIZATION", uint256(0.8e18)));
        settings.supplyCap = vm.envUint("SUPPLY_CAP");
        settings.borrowCap = vm.envUint("BORROW_CAP");
        settings.label = vm.envOr("MARKET_LABEL", string("USDC-90D"));

        _requiredAddress("PROTOCOL_ADMIN", settings.protocolAdmin);
        _requiredAddress("GUARDIAN", settings.guardian);
        if (vm.envOr("ENFORCE_ROLE_CONTRACTS", true)) {
            if (settings.protocolAdmin.code.length == 0) revert AddressHasNoCode(settings.protocolAdmin);
            if (settings.guardian.code.length == 0) revert AddressHasNoCode(settings.guardian);
        }
        if (settings.maturity <= block.timestamp + 7 days) {
            revert InvalidMarketConfiguration("maturity must be more than seven days away");
        }
        if (settings.borrowCutoff == 0 || settings.borrowCutoff >= settings.maturity) {
            revert InvalidMarketConfiguration("borrow cutoff must precede maturity");
        }
        if (settings.supplyCap == 0 || settings.borrowCap == 0 || settings.borrowCap > settings.supplyCap) {
            revert InvalidMarketConfiguration("caps must be non-zero and borrowCap <= supplyCap");
        }
        if (
            settings.maxLtvBps == 0 || settings.maxLtvBps >= settings.liquidationLtvBps
                || settings.liquidationLtvBps > 10_000 || settings.liquidationBonusBps > 2_000
        ) revert InvalidMarketConfiguration("invalid LTV or liquidation configuration");
        if (settings.originationFeeBps > 20 || settings.reserveFactorBps > 2_000) {
            revert InvalidMarketConfiguration("lending fee exceeds contract cap");
        }
        if (settings.ptStartingDiscountBps == 0 || settings.ptStartingDiscountBps > 10_000) {
            revert InvalidMarketConfiguration("invalid PT starting discount");
        }
        if (settings.kinkUtilization == 0 || settings.kinkUtilization > 1e18) {
            revert InvalidMarketConfiguration("invalid kink utilization");
        }
    }

    function _deployLending(
        address usdc,
        RiccatiTermMarket termMarket,
        RiccatiPTOracle oracle,
        LendingSettings memory settings
    ) internal returns (RiccatiIsolatedLending lendingMarket) {
        lendingMarket = new RiccatiIsolatedLending(
            IERC20(usdc),
            IERC20(address(termMarket.principalToken())),
            oracle,
            IRiccatiMaturitySeries(address(termMarket)),
            settings.protocolAdmin,
            settings.guardian,
            settings.feeRecipient,
            settings.maxLtvBps,
            settings.liquidationLtvBps,
            settings.liquidationBonusBps,
            settings.originationFeeBps,
            settings.reserveFactorBps,
            settings.oracleMaxDelay,
            settings.borrowCutoff,
            settings.maturity,
            settings.baseRatePerYear,
            settings.slopeOnePerYear,
            settings.slopeTwoPerYear,
            settings.kinkUtilization,
            settings.supplyCap,
            settings.borrowCap,
            settings.label
        );
    }

    function _writeMarket(
        address deployer,
        IERC4626 yieldSource,
        RiccatiTermMarket termMarket,
        RiccatiPairVault pairVault,
        RiccatiPTOracle oracle,
        RiccatiIsolatedLending lendingMarket,
        LendingSettings memory settings
    ) internal {
        string memory key = "riccatiMarket";
        vm.serializeString(key, "schema", "riccati.market-deployment.v2");
        vm.serializeUint(key, "chainId", block.chainid);
        vm.serializeUint(key, "deployedAtBlock", block.number);
        vm.serializeAddress(key, "deployer", deployer);
        vm.serializeAddress(key, "protocolAdmin", settings.protocolAdmin);
        vm.serializeAddress(key, "guardian", settings.guardian);
        vm.serializeAddress(key, "feeRecipient", settings.feeRecipient);
        vm.serializeAddress(key, "usdc", address(termMarket.asset()));
        vm.serializeAddress(key, "yieldSource", address(yieldSource));
        vm.serializeAddress(key, "termMarket", address(termMarket));
        vm.serializeAddress(key, "principalToken", address(termMarket.principalToken()));
        vm.serializeAddress(key, "yieldToken", address(termMarket.yieldToken()));
        vm.serializeAddress(key, "pairVault", address(pairVault));
        vm.serializeAddress(key, "ptOracle", address(oracle));
        vm.serializeUint(key, "maturity", settings.maturity);
        vm.serializeUint(key, "borrowCutoff", settings.borrowCutoff);
        vm.serializeString(key, "supplyCap", vm.toString(settings.supplyCap));
        vm.serializeString(key, "borrowCap", vm.toString(settings.borrowCap));
        vm.serializeUint(key, "ptStartingDiscountBps", settings.ptStartingDiscountBps);
        vm.serializeUint(key, "maxLtvBps", settings.maxLtvBps);
        vm.serializeUint(key, "liquidationLtvBps", settings.liquidationLtvBps);
        vm.serializeUint(key, "liquidationBonusBps", settings.liquidationBonusBps);
        vm.serializeUint(key, "originationFeeBps", settings.originationFeeBps);
        vm.serializeUint(key, "reserveFactorBps", settings.reserveFactorBps);
        vm.serializeUint(key, "oracleMaxDelay", settings.oracleMaxDelay);
        vm.serializeString(key, "baseRatePerYear", vm.toString(settings.baseRatePerYear));
        vm.serializeString(key, "slopeOnePerYear", vm.toString(settings.slopeOnePerYear));
        vm.serializeString(key, "slopeTwoPerYear", vm.toString(settings.slopeTwoPerYear));
        vm.serializeString(key, "kinkUtilization", vm.toString(settings.kinkUtilization));
        vm.serializeString(key, "label", settings.label);
        vm.serializeBool(key, "requiresAdminActivation", true);
        string memory json = vm.serializeAddress(key, "lendingMarket", address(lendingMarket));
        vm.writeJson(
            json,
            vm.envOr(
                "MARKET_DEPLOYMENT_OUTPUT",
                string.concat("deployments/", vm.toString(block.chainid), ".market.latest.json")
            )
        );
    }
}
