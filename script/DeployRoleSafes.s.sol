// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { console2 } from "forge-std/console2.sol";
import { VmSafe } from "forge-std/Vm.sol";
import { RiccatiScriptBase } from "./RiccatiScriptBase.s.sol";

interface ISafeProxyFactory {
    function createProxyWithNonce(address singleton, bytes calldata initializer, uint256 saltNonce)
        external
        returns (address proxy);
}

interface ISafe {
    function VERSION() external view returns (string memory);

    function setup(
        address[] calldata owners,
        uint256 threshold,
        address to,
        bytes calldata data,
        address fallbackHandler,
        address paymentToken,
        uint256 payment,
        address payable paymentReceiver
    ) external;

    function getOwners() external view returns (address[] memory);

    function getThreshold() external view returns (uint256);
}

interface ISafeProxy {
    function masterCopy() external view returns (address);
}

/// @notice Deploys four separate 1-of-1 Safe role accounts for Riccati on Arc Testnet.
/// @dev The owner remains an EOA only for signing Safe transactions; protocol permissions
/// are assigned to the deployed Safe proxies. Rotate to a multisig before mainnet use.
contract DeployRoleSafes is RiccatiScriptBase {
    address internal constant SAFE_L2_SINGLETON = 0x29fcB43b46531BcA003ddC8FCB67FFE91900C762;
    address internal constant SAFE_PROXY_FACTORY = 0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67;
    address internal constant SAFE_FALLBACK_HANDLER = 0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99;

    string internal constant EXPECTED_SAFE_VERSION = "1.4.1";
    string internal constant ROLE_SALT_DOMAIN = "RICCATI_ROLE_SAFE_V1";

    error DuplicateRoleSafe(address safe);
    error RoleDeploymentArtifactRequiresBroadcast();
    error SafeInvariantFailed(address safe, string invariantName);
    error SafeOwnerIsDeployer(address owner);
    error UnsupportedSafeVersion(address safe, string actualVersion);

    struct Deployment {
        address protocolAdmin;
        address guardian;
        address treasury;
        address securityFund;
        uint256 protocolAdminSalt;
        uint256 guardianSalt;
        uint256 treasurySalt;
        uint256 securityFundSalt;
    }

    function run() external {
        if (block.chainid != ARC_TESTNET_CHAIN_ID) {
            revert UnexpectedChain(ARC_TESTNET_CHAIN_ID, block.chainid);
        }

        address safeOwner = _requiredAddress("SAFE_OWNER_ADDRESS", vm.envAddress("SAFE_OWNER_ADDRESS"));
        _validateSafeInfrastructure();

        address deployer = _startConfiguredBroadcast();
        if (safeOwner == deployer) revert SafeOwnerIsDeployer(safeOwner);

        Deployment memory deployed = _deploy(safeOwner);
        vm.stopBroadcast();

        _assertDeployment(safeOwner, deployed);
        _printDeployment(deployer, safeOwner, deployed);
        if (vm.envOr("WRITE_ROLE_DEPLOYMENT", false)) {
            if (!_isBroadcastContext()) revert RoleDeploymentArtifactRequiresBroadcast();
            _writeDeployment(deployer, safeOwner, deployed);
        }
    }

    function _validateSafeInfrastructure() internal view {
        if (SAFE_L2_SINGLETON.code.length == 0) revert AddressHasNoCode(SAFE_L2_SINGLETON);
        if (SAFE_PROXY_FACTORY.code.length == 0) revert AddressHasNoCode(SAFE_PROXY_FACTORY);
        if (SAFE_FALLBACK_HANDLER.code.length == 0) revert AddressHasNoCode(SAFE_FALLBACK_HANDLER);

        string memory actualVersion = ISafe(SAFE_L2_SINGLETON).VERSION();
        if (keccak256(bytes(actualVersion)) != keccak256(bytes(EXPECTED_SAFE_VERSION))) {
            revert UnsupportedSafeVersion(SAFE_L2_SINGLETON, actualVersion);
        }
    }

    function _deploy(address safeOwner) internal returns (Deployment memory deployed) {
        bytes memory initializer = _initializer(safeOwner);
        ISafeProxyFactory factory = ISafeProxyFactory(SAFE_PROXY_FACTORY);

        deployed.protocolAdminSalt = _roleSalt(safeOwner, "PROTOCOL_ADMIN");
        deployed.guardianSalt = _roleSalt(safeOwner, "GUARDIAN");
        deployed.treasurySalt = _roleSalt(safeOwner, "TREASURY");
        deployed.securityFundSalt = _roleSalt(safeOwner, "SECURITY_FUND");

        deployed.protocolAdmin =
            factory.createProxyWithNonce(SAFE_L2_SINGLETON, initializer, deployed.protocolAdminSalt);
        deployed.guardian =
            factory.createProxyWithNonce(SAFE_L2_SINGLETON, initializer, deployed.guardianSalt);
        deployed.treasury =
            factory.createProxyWithNonce(SAFE_L2_SINGLETON, initializer, deployed.treasurySalt);
        deployed.securityFund =
            factory.createProxyWithNonce(SAFE_L2_SINGLETON, initializer, deployed.securityFundSalt);
    }

    function _initializer(address safeOwner) internal pure returns (bytes memory) {
        address[] memory owners = new address[](1);
        owners[0] = safeOwner;

        return abi.encodeCall(
            ISafe.setup,
            (owners, 1, address(0), bytes(""), SAFE_FALLBACK_HANDLER, address(0), 0, payable(address(0)))
        );
    }

    function _roleSalt(address safeOwner, string memory role) internal view returns (uint256) {
        return uint256(keccak256(abi.encode(ROLE_SALT_DOMAIN, block.chainid, safeOwner, role)));
    }

    function _assertDeployment(address safeOwner, Deployment memory deployed) internal view {
        address[4] memory safes =
            [deployed.protocolAdmin, deployed.guardian, deployed.treasury, deployed.securityFund];

        for (uint256 i; i < safes.length; ++i) {
            _assertSafe(safes[i], safeOwner);
            for (uint256 j = i + 1; j < safes.length; ++j) {
                if (safes[i] == safes[j]) revert DuplicateRoleSafe(safes[i]);
            }
        }
    }

    function _assertSafe(address safe, address safeOwner) internal view {
        if (safe.code.length == 0) revert AddressHasNoCode(safe);
        if (ISafeProxy(safe).masterCopy() != SAFE_L2_SINGLETON) {
            revert SafeInvariantFailed(safe, "master copy");
        }

        ISafe roleSafe = ISafe(safe);
        string memory actualVersion = roleSafe.VERSION();
        if (keccak256(bytes(actualVersion)) != keccak256(bytes(EXPECTED_SAFE_VERSION))) {
            revert UnsupportedSafeVersion(safe, actualVersion);
        }

        address[] memory owners = roleSafe.getOwners();
        if (owners.length != 1) revert SafeInvariantFailed(safe, "owner count");
        if (owners[0] != safeOwner) revert SafeInvariantFailed(safe, "owner address");
        if (roleSafe.getThreshold() != 1) revert SafeInvariantFailed(safe, "threshold");
    }

    function _isBroadcastContext() internal view returns (bool) {
        return
            vm.isContext(VmSafe.ForgeContext.ScriptBroadcast)
                || vm.isContext(VmSafe.ForgeContext.ScriptResume);
    }

    function _printDeployment(address deployer, address safeOwner, Deployment memory deployed) internal view {
        console2.log("Riccati role Safe deployment simulation complete");
        console2.log("chainId", block.chainid);
        console2.log("deployer", deployer);
        console2.log("safeOwner", safeOwner);
        console2.log("safeL2Singleton", SAFE_L2_SINGLETON);
        console2.log("safeProxyFactory", SAFE_PROXY_FACTORY);
        console2.log("fallbackHandler", SAFE_FALLBACK_HANDLER);
        console2.log("protocolAdmin", deployed.protocolAdmin);
        console2.log("guardian", deployed.guardian);
        console2.log("treasury", deployed.treasury);
        console2.log("securityFund", deployed.securityFund);
    }

    function _writeDeployment(address deployer, address safeOwner, Deployment memory deployed) internal {
        string memory objectKey = "riccatiRoleSafes";
        vm.serializeString(objectKey, "schema", "riccati.role-safes.v1");
        vm.serializeUint(objectKey, "chainId", block.chainid);
        vm.serializeUint(objectKey, "deployedAtBlock", block.number);
        vm.serializeUint(objectKey, "deployedAtTimestamp", block.timestamp);
        vm.serializeAddress(objectKey, "deployer", deployer);
        vm.serializeAddress(objectKey, "safeOwner", safeOwner);
        vm.serializeAddress(objectKey, "safeL2Singleton", SAFE_L2_SINGLETON);
        vm.serializeAddress(objectKey, "safeProxyFactory", SAFE_PROXY_FACTORY);
        vm.serializeAddress(objectKey, "fallbackHandler", SAFE_FALLBACK_HANDLER);
        vm.serializeUint(objectKey, "protocolAdminSalt", deployed.protocolAdminSalt);
        vm.serializeAddress(objectKey, "protocolAdmin", deployed.protocolAdmin);
        vm.serializeUint(objectKey, "guardianSalt", deployed.guardianSalt);
        vm.serializeAddress(objectKey, "guardian", deployed.guardian);
        vm.serializeUint(objectKey, "treasurySalt", deployed.treasurySalt);
        vm.serializeAddress(objectKey, "treasury", deployed.treasury);
        vm.serializeUint(objectKey, "securityFundSalt", deployed.securityFundSalt);
        string memory json = vm.serializeAddress(objectKey, "securityFund", deployed.securityFund);

        string memory defaultPath =
            string.concat("deployments/", vm.toString(block.chainid), ".roles.latest.json");
        vm.writeJson(json, vm.envOr("ROLE_DEPLOYMENT_OUTPUT", defaultPath));
    }
}
