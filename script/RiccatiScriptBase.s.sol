// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Script } from "forge-std/Script.sol";

abstract contract RiccatiScriptBase is Script {
    uint256 internal constant ARC_TESTNET_CHAIN_ID = 5_042_002;
    address internal constant ARC_TESTNET_USDC = 0x3600000000000000000000000000000000000000;

    error AddressHasNoCode(address account);
    error InvalidAddress(string field);
    error PrivateKeyAddressMismatch(address configured, address derived);
    error RoleSeparationRequired();
    error UnexpectedChain(uint256 expected, uint256 actual);
    error UnpublishedNetworkBlocked(uint256 chainId);
    error WrongArcTestnetUSDC(address configured);

    function _startConfiguredBroadcast() internal returns (address deployer) {
        // CI-only process-secret injection. Local operators use DEPLOYER_ADDRESS
        // plus the CLI --account keystore/hardware signer; never persist this in .env.
        uint256 privateKey = vm.envOr("DEPLOYER_PRIVATE_KEY", uint256(0));
        address configured = vm.envOr("DEPLOYER_ADDRESS", address(0));

        if (privateKey != 0) {
            deployer = vm.addr(privateKey);
            if (configured != address(0) && configured != deployer) {
                revert PrivateKeyAddressMismatch(configured, deployer);
            }
            vm.startBroadcast(privateKey);
            return deployer;
        }

        deployer = _requiredAddress("DEPLOYER_ADDRESS", configured);
        // A keyless dry-run works with this overload. For a real broadcast, Foundry
        // signs with the encrypted keystore/hardware account passed on the CLI.
        vm.startBroadcast(deployer);
    }

    function _validateNetwork(address usdc) internal view {
        uint256 expectedChainId = vm.envOr("EXPECTED_CHAIN_ID", ARC_TESTNET_CHAIN_ID);
        if (block.chainid != expectedChainId) revert UnexpectedChain(expectedChainId, block.chainid);

        if (block.chainid == ARC_TESTNET_CHAIN_ID) {
            if (usdc != ARC_TESTNET_USDC) revert WrongArcTestnetUSDC(usdc);
        } else if (!vm.envOr("ALLOW_UNPUBLISHED_NETWORK", false)) {
            // Arc has not published public mainnet metadata. This guard prevents an
            // inferred chain ID or token address from becoming a production deploy.
            revert UnpublishedNetworkBlocked(block.chainid);
        }

        if (usdc.code.length == 0) revert AddressHasNoCode(usdc);
    }

    function _validateRoles(
        address deployer,
        address protocolAdmin,
        address guardian,
        address treasury,
        address securityFund
    ) internal view {
        _requiredAddress("PROTOCOL_ADMIN", protocolAdmin);
        _requiredAddress("GUARDIAN", guardian);
        _requiredAddress("TREASURY", treasury);
        _requiredAddress("SECURITY_FUND", securityFund);

        if (vm.envOr("ENFORCE_ROLE_CONTRACTS", true)) {
            if (protocolAdmin.code.length == 0) revert AddressHasNoCode(protocolAdmin);
            if (guardian.code.length == 0) revert AddressHasNoCode(guardian);
            if (treasury.code.length == 0) revert AddressHasNoCode(treasury);
            if (securityFund.code.length == 0) revert AddressHasNoCode(securityFund);
        }

        if (!vm.envOr("ENFORCE_ROLE_SEPARATION", true)) return;
        if (
            deployer == protocolAdmin || deployer == guardian || deployer == treasury
                || deployer == securityFund || protocolAdmin == guardian || protocolAdmin == treasury
                || protocolAdmin == securityFund || guardian == treasury || guardian == securityFund
                || treasury == securityFund
        ) revert RoleSeparationRequired();
    }

    function _requiredAddress(string memory field, address value) internal pure returns (address) {
        if (value == address(0)) revert InvalidAddress(field);
        return value;
    }

    function _toUint16(string memory field, uint256 value) internal pure returns (uint16) {
        if (value > type(uint16).max) revert InvalidAddress(field);
        return uint16(value);
    }

    function _toUint64(string memory field, uint256 value) internal pure returns (uint64) {
        if (value > type(uint64).max) revert InvalidAddress(field);
        return uint64(value);
    }
}
