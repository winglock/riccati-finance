// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

interface IRiccatiTermMarket {
    function asset() external view returns (address);
    function principalToken() external view returns (address);
    function yieldToken() external view returns (address);
    function maturity() external view returns (uint256);
    function split(uint256 assets, address receiver) external returns (uint256 units);
    function merge(uint256 units, address receiver) external returns (uint256 assetsOut);
    function redeemPrincipal(uint256 units, address receiver) external returns (uint256 assetsOut);
}
