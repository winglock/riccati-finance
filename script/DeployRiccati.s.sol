// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { console2 } from "forge-std/console2.sol";
import { VmSafe } from "forge-std/Vm.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { RiccatiScriptBase } from "./RiccatiScriptBase.s.sol";
import { RiccatiFeeController } from "../contracts/RiccatiFeeController.sol";
import { RiccatiLoopRouter } from "../contracts/RiccatiLoopRouter.sol";
import { RiccatiRFQSettlement } from "../contracts/RiccatiRFQSettlement.sol";
import { RiccatiSafetyModule } from "../contracts/RiccatiSafetyModule.sol";
import { RiccatiSeriesFactory } from "../contracts/RiccatiSeriesFactory.sol";

/// @notice Deploys only the permissionless Riccati core. A yield source or lending
/// market is activated later through explicit Safe transactions.
contract DeployRiccati is RiccatiScriptBase {
    error DeploymentInvariantFailed(string invariantName);

    struct Settings {
        address usdc;
        address protocolAdmin;
        address guardian;
        address treasury;
        address securityFund;
        uint16 yieldFeeBps;
        uint16 rfqFeeBps;
        uint16 loopFeeBps;
        uint64 safetyCooldown;
    }

    struct Deployment {
        RiccatiSafetyModule safetyModule;
        RiccatiFeeController feeController;
        RiccatiSeriesFactory seriesFactory;
        RiccatiRFQSettlement rfqSettlement;
        RiccatiLoopRouter loopRouter;
    }

    function run() external {
        Settings memory settings = _settings();
        _validateNetwork(settings.usdc);

        address deployer = _configuredDeployer();
        _validateRoles(
            deployer, settings.protocolAdmin, settings.guardian, settings.treasury, settings.securityFund
        );

        _beginBroadcast(deployer);
        Deployment memory deployed = _deploy(settings);
        vm.stopBroadcast();

        _assertDeployment(settings, deployed);
        _printDeployment(deployer, settings, deployed);
        if (
            vm.envOr("WRITE_DEPLOYMENT", false)
                && (vm.isContext(VmSafe.ForgeContext.ScriptBroadcast)
                    || vm.isContext(VmSafe.ForgeContext.ScriptResume))
        ) _writeDeployment(deployer, settings, deployed);
    }

    function _settings() internal view returns (Settings memory settings) {
        settings.usdc = vm.envOr("USDC_ADDRESS", ARC_TESTNET_USDC);
        settings.protocolAdmin = vm.envAddress("PROTOCOL_ADMIN");
        settings.guardian = vm.envAddress("GUARDIAN");
        settings.treasury = vm.envAddress("TREASURY");
        settings.securityFund = vm.envAddress("SECURITY_FUND");
        settings.yieldFeeBps =
            _toUint16("DEFAULT_YIELD_FEE_BPS", vm.envOr("DEFAULT_YIELD_FEE_BPS", uint256(300)));
        settings.rfqFeeBps = _toUint16("RFQ_FEE_BPS", vm.envOr("RFQ_FEE_BPS", uint256(10)));
        settings.loopFeeBps = _toUint16("LOOP_FEE_BPS", vm.envOr("LOOP_FEE_BPS", uint256(3)));
        settings.safetyCooldown =
            _toUint64("SAFETY_COOLDOWN_SECONDS", vm.envOr("SAFETY_COOLDOWN_SECONDS", uint256(14 days)));
    }

    function _configuredDeployer() internal view returns (address deployer) {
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

    function _beginBroadcast(address deployer) internal {
        uint256 privateKey = vm.envOr("DEPLOYER_PRIVATE_KEY", uint256(0));
        if (privateKey == 0) vm.startBroadcast(deployer);
        else vm.startBroadcast(privateKey);
    }

    function _deploy(Settings memory settings) internal returns (Deployment memory deployed) {
        deployed.safetyModule =
            new RiccatiSafetyModule(IERC20(settings.usdc), settings.protocolAdmin, settings.safetyCooldown);
        deployed.feeController = new RiccatiFeeController(
            settings.protocolAdmin, address(deployed.safetyModule), settings.treasury, settings.securityFund
        );
        deployed.seriesFactory = new RiccatiSeriesFactory(
            settings.protocolAdmin, address(deployed.feeController), settings.yieldFeeBps
        );
        deployed.rfqSettlement = new RiccatiRFQSettlement(
            settings.protocolAdmin, address(deployed.feeController), settings.rfqFeeBps
        );
        deployed.loopRouter = new RiccatiLoopRouter(
            settings.protocolAdmin, address(deployed.feeController), settings.loopFeeBps
        );
    }

    function _assertDeployment(Settings memory settings, Deployment memory deployed) internal view {
        if (deployed.safetyModule.owner() != settings.protocolAdmin) {
            revert DeploymentInvariantFailed("safety owner");
        }
        if (deployed.feeController.owner() != settings.protocolAdmin) {
            revert DeploymentInvariantFailed("fee controller owner");
        }
        if (deployed.seriesFactory.owner() != settings.protocolAdmin) {
            revert DeploymentInvariantFailed("series factory owner");
        }
        if (deployed.rfqSettlement.owner() != settings.protocolAdmin) {
            revert DeploymentInvariantFailed("rfq owner");
        }
        if (deployed.loopRouter.owner() != settings.protocolAdmin) {
            revert DeploymentInvariantFailed("loop owner");
        }
        if (deployed.safetyModule.asset() != settings.usdc) {
            revert DeploymentInvariantFailed("safety asset");
        }
        if (!deployed.safetyModule.depositsPaused() || deployed.safetyModule.bootstrapped()) {
            revert DeploymentInvariantFailed("safety starts paused and unbootstrapped");
        }
        if (deployed.feeController.safetyReserve() != address(deployed.safetyModule)) {
            revert DeploymentInvariantFailed("safety recipient");
        }
        if (deployed.feeController.accountingAsset() != settings.usdc) {
            revert DeploymentInvariantFailed("fee accounting asset");
        }
        if (
            deployed.feeController.safetyShareBps() != 5_000
                || deployed.feeController.treasuryShareBps() != 3_000
                || deployed.feeController.securityShareBps() != 2_000
        ) revert DeploymentInvariantFailed("50/30/20 revenue split");
        if (
            deployed.seriesFactory.feeRecipient() != address(deployed.feeController)
                || deployed.rfqSettlement.feeRecipient() != address(deployed.feeController)
                || deployed.loopRouter.feeRecipient() != address(deployed.feeController)
        ) revert DeploymentInvariantFailed("fee routing");
        if (
            deployed.rfqSettlement.guardian() != settings.protocolAdmin
                || deployed.loopRouter.guardian() != settings.protocolAdmin
        ) revert DeploymentInvariantFailed("initial guardian");
    }

    function _printDeployment(address deployer, Settings memory settings, Deployment memory deployed)
        internal
        view
    {
        console2.log("Riccati deployment simulation complete");
        console2.log("chainId", block.chainid);
        console2.log("deployer", deployer);
        console2.log("protocolAdmin", settings.protocolAdmin);
        console2.log("guardian", settings.guardian);
        console2.log("USDC", settings.usdc);
        console2.log("safetyModule", address(deployed.safetyModule));
        console2.log("feeController", address(deployed.feeController));
        console2.log("seriesFactory", address(deployed.seriesFactory));
        console2.log("rfqSettlement", address(deployed.rfqSettlement));
        console2.log("loopRouter", address(deployed.loopRouter));
        console2.log("ADMIN ACTION REQUIRED: configure guardian and bootstrap safety module");
    }

    function _writeDeployment(address deployer, Settings memory settings, Deployment memory deployed)
        internal
    {
        string memory objectKey = "riccatiDeployment";
        vm.serializeString(objectKey, "schema", "riccati.deployment.v1");
        vm.serializeUint(objectKey, "chainId", block.chainid);
        vm.serializeUint(objectKey, "deployedAtBlock", block.number);
        vm.serializeUint(objectKey, "deployedAtTimestamp", block.timestamp);
        vm.serializeAddress(objectKey, "deployer", deployer);
        vm.serializeAddress(objectKey, "protocolAdmin", settings.protocolAdmin);
        vm.serializeAddress(objectKey, "guardian", settings.guardian);
        vm.serializeAddress(objectKey, "treasury", settings.treasury);
        vm.serializeAddress(objectKey, "securityFund", settings.securityFund);
        vm.serializeAddress(objectKey, "usdc", settings.usdc);
        vm.serializeUint(objectKey, "defaultYieldFeeBps", settings.yieldFeeBps);
        vm.serializeUint(objectKey, "rfqFeeBps", settings.rfqFeeBps);
        vm.serializeUint(objectKey, "loopFeeBps", settings.loopFeeBps);
        vm.serializeUint(objectKey, "safetyCooldownSeconds", settings.safetyCooldown);
        vm.serializeAddress(objectKey, "safetyModule", address(deployed.safetyModule));
        vm.serializeAddress(objectKey, "feeController", address(deployed.feeController));
        vm.serializeAddress(objectKey, "seriesFactory", address(deployed.seriesFactory));
        vm.serializeAddress(objectKey, "rfqSettlement", address(deployed.rfqSettlement));
        string memory json = vm.serializeAddress(objectKey, "loopRouter", address(deployed.loopRouter));
        string memory defaultPath = string.concat("deployments/", vm.toString(block.chainid), ".latest.json");
        vm.writeJson(json, vm.envOr("DEPLOYMENT_OUTPUT", defaultPath));
    }
}
