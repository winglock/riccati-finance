// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { console2 } from "forge-std/console2.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { RiccatiScriptBase } from "./RiccatiScriptBase.s.sol";
import { MockYieldVault } from "../contracts/mocks/MockYieldVault.sol";

/// @notice Testnet-only ERC-4626 source used to exercise yield, loss and watermark paths.
/// It must never be referenced by an Arc mainnet configuration.
contract DeployArcTestYieldSource is RiccatiScriptBase {
    function run() external returns (MockYieldVault vault) {
        if (block.chainid != ARC_TESTNET_CHAIN_ID) {
            revert UnexpectedChain(ARC_TESTNET_CHAIN_ID, block.chainid);
        }
        _validateNetwork(ARC_TESTNET_USDC);
        address admin = vm.envAddress("PROTOCOL_ADMIN");
        _requiredAddress("PROTOCOL_ADMIN", admin);
        if (vm.envOr("ENFORCE_ROLE_CONTRACTS", true) && admin.code.length == 0) {
            revert AddressHasNoCode(admin);
        }

        address deployer = _startConfiguredBroadcast();
        if (vm.envOr("ENFORCE_ROLE_SEPARATION", true) && deployer == admin) {
            revert RoleSeparationRequired();
        }
        vault = new MockYieldVault(IERC20(ARC_TESTNET_USDC), admin);
        vm.stopBroadcast();

        console2.log("TESTNET ONLY MockYieldVault", address(vault));
        console2.log("deployer", deployer);
        console2.log("owner", admin);

        if (vm.envOr("WRITE_DEPLOYMENT", false)) {
            string memory key = "riccatiTestYieldSource";
            vm.serializeString(key, "schema", "riccati.test-yield-source.v1");
            vm.serializeUint(key, "chainId", block.chainid);
            vm.serializeBool(key, "testOnly", true);
            vm.serializeAddress(key, "asset", ARC_TESTNET_USDC);
            vm.serializeAddress(key, "owner", admin);
            string memory json = vm.serializeAddress(key, "yieldSource", address(vault));
            vm.writeJson(
                json,
                vm.envOr(
                    "TEST_YIELD_SOURCE_OUTPUT",
                    string.concat(
                        "deployments/", vm.toString(block.chainid), ".test-yield-source.latest.json"
                    )
                )
            );
        }
    }
}
