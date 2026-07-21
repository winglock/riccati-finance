// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

interface IYieldTokenHook {
    function checkpointTransfer(address from, address to) external;
    function finishTransfer(address from, address to) external;
}
