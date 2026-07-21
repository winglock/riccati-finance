// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { console2 } from "forge-std/console2.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { RiccatiScriptBase } from "./RiccatiScriptBase.s.sol";
import { RiccatiCashflowMarket } from "../contracts/RiccatiCashflowMarket.sol";

/// @notice Deploys an isolated PT/YT market backed by deposited principal and a
/// separately notified token cashflow. It is never activated as lending collateral.
contract DeployCashflowMarket is RiccatiScriptBase {
    uint256 internal constant MIN_TERM = 7 days;
    uint256 internal constant MAX_TERM = 730 days;
    uint256 internal constant MAX_CASHFLOW_FEE_BPS = 1_000;

    error CashflowAssetCollision();
    error DeployerCannotOwnMarket();
    error InvalidCashflowFee(uint256 feeBps);
    error InvalidCashflowMaturity(uint256 maturity);

    struct Settings {
        address principalAsset;
        address rewardToken;
        uint64 maturity;
        address protocolAdmin;
        address guardian;
        address notifier;
        address feeRecipient;
        uint16 feeBps;
        string label;
    }

    function run() external returns (RiccatiCashflowMarket market) {
        address usdc = vm.envOr("USDC_ADDRESS", ARC_TESTNET_USDC);
        _validateNetwork(usdc);
        Settings memory settings = _settings();

        address deployer = _configuredDeployerAddress();
        if (
            deployer == settings.protocolAdmin || deployer == settings.guardian
                || settings.protocolAdmin == settings.guardian
        ) revert RoleSeparationRequired();

        _startBroadcastFor(deployer);
        market = new RiccatiCashflowMarket(
            IERC20(settings.principalAsset),
            IERC20(settings.rewardToken),
            settings.maturity,
            settings.protocolAdmin,
            settings.notifier,
            settings.feeRecipient,
            settings.feeBps,
            settings.label
        );
        vm.stopBroadcast();

        if (market.owner() != settings.protocolAdmin) revert DeployerCannotOwnMarket();
        _print(deployer, market, settings);
        if (vm.envOr("WRITE_DEPLOYMENT", false)) _write(deployer, market, settings);
    }

    function _settings() internal view returns (Settings memory settings) {
        settings.principalAsset = vm.envAddress("CASHFLOW_PRINCIPAL_ASSET");
        settings.rewardToken = vm.envAddress("CASHFLOW_REWARD_TOKEN");
        settings.protocolAdmin = vm.envAddress("PROTOCOL_ADMIN");
        settings.guardian = vm.envAddress("GUARDIAN");
        settings.notifier = vm.envAddress("CASHFLOW_NOTIFIER");
        settings.feeRecipient = vm.envAddress("CASHFLOW_FEE_RECIPIENT");
        settings.maturity = _toUint64("CASHFLOW_MATURITY", vm.envUint("CASHFLOW_MATURITY"));
        settings.feeBps = _toUint16("CASHFLOW_FEE_BPS", vm.envOr("CASHFLOW_FEE_BPS", uint256(300)));
        settings.label = vm.envOr("CASHFLOW_LABEL", string("ARC-CASHFLOW"));

        _requiredAddress("CASHFLOW_PRINCIPAL_ASSET", settings.principalAsset);
        _requiredAddress("CASHFLOW_REWARD_TOKEN", settings.rewardToken);
        _requiredAddress("PROTOCOL_ADMIN", settings.protocolAdmin);
        _requiredAddress("GUARDIAN", settings.guardian);
        _requiredAddress("CASHFLOW_NOTIFIER", settings.notifier);
        _requiredAddress("CASHFLOW_FEE_RECIPIENT", settings.feeRecipient);
        if (vm.envOr("ENFORCE_ROLE_CONTRACTS", true)) {
            if (settings.protocolAdmin.code.length == 0) revert AddressHasNoCode(settings.protocolAdmin);
            if (settings.guardian.code.length == 0) revert AddressHasNoCode(settings.guardian);
        }
        if (settings.principalAsset == settings.rewardToken) revert CashflowAssetCollision();
        if (settings.principalAsset.code.length == 0) revert AddressHasNoCode(settings.principalAsset);
        if (settings.rewardToken.code.length == 0) revert AddressHasNoCode(settings.rewardToken);
        if (settings.feeRecipient.code.length == 0) revert AddressHasNoCode(settings.feeRecipient);
        if (settings.maturity < block.timestamp + MIN_TERM || settings.maturity > block.timestamp + MAX_TERM) revert InvalidCashflowMaturity(settings.maturity);
        if (settings.feeBps > MAX_CASHFLOW_FEE_BPS) revert InvalidCashflowFee(settings.feeBps);
    }

    function _configuredDeployerAddress() internal view returns (address deployer) {
        // CI-only process-secret injection; local flows use the encrypted CLI account.
        uint256 privateKey = vm.envOr("DEPLOYER_PRIVATE_KEY", uint256(0));
        address configured = vm.envOr("DEPLOYER_ADDRESS", address(0));
        if (privateKey != 0) {
            deployer = vm.addr(privateKey);
            if (configured != address(0) && configured != deployer) {
                revert PrivateKeyAddressMismatch(configured, deployer);
            }
        } else {
            deployer = _requiredAddress("DEPLOYER_ADDRESS", configured);
        }
    }

    function _startBroadcastFor(address deployer) internal {
        uint256 privateKey = vm.envOr("DEPLOYER_PRIVATE_KEY", uint256(0));
        if (privateKey == 0) vm.startBroadcast(deployer);
        else vm.startBroadcast(privateKey);
    }

    function _print(address deployer, RiccatiCashflowMarket market, Settings memory settings) internal view {
        console2.log("Riccati cashflow market deployment simulation complete");
        console2.log("deployer", deployer);
        console2.log("market", address(market));
        console2.log("principalAsset", settings.principalAsset);
        console2.log("rewardToken", settings.rewardToken);
        console2.log("principalToken", address(market.principalToken()));
        console2.log("yieldToken", address(market.yieldToken()));
        console2.log("owner", settings.protocolAdmin);
        console2.log("notifier", settings.notifier);
        console2.log("intendedGuardian", settings.guardian);
        console2.log("ADMIN ACTION REQUIRED: set guardian through the Protocol Admin Safe");
        console2.log("NOT LENDING COLLATERAL: do not add this market to LoopRouter");
    }

    function _write(address deployer, RiccatiCashflowMarket market, Settings memory settings) internal {
        string memory key = "riccatiCashflowMarket";
        vm.serializeString(key, "schema", "riccati.cashflow-market-deployment.v1");
        vm.serializeUint(key, "chainId", block.chainid);
        vm.serializeUint(key, "deployedAtBlock", block.number);
        vm.serializeAddress(key, "deployer", deployer);
        vm.serializeAddress(key, "protocolAdmin", settings.protocolAdmin);
        vm.serializeAddress(key, "guardian", settings.guardian);
        vm.serializeAddress(key, "notifier", settings.notifier);
        vm.serializeAddress(key, "feeRecipient", settings.feeRecipient);
        vm.serializeAddress(key, "principalAsset", settings.principalAsset);
        vm.serializeAddress(key, "rewardToken", settings.rewardToken);
        vm.serializeUint(key, "maturity", settings.maturity);
        vm.serializeUint(key, "cashflowFeeBps", settings.feeBps);
        vm.serializeBool(key, "lendingCollateral", false);
        vm.serializeAddress(key, "principalToken", address(market.principalToken()));
        vm.serializeAddress(key, "yieldToken", address(market.yieldToken()));
        string memory json = vm.serializeAddress(key, "cashflowMarket", address(market));
        vm.writeJson(
            json,
            vm.envOr(
                "CASHFLOW_DEPLOYMENT_OUTPUT",
                string.concat("deployments/", vm.toString(block.chainid), ".cashflow.latest.json")
            )
        );
    }
}
