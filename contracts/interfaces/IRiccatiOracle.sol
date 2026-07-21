// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @notice Price is loan-token base units per collateral-token base unit, scaled by 1e18.
interface IRiccatiOracle {
    function latestPrice() external view returns (uint256 price, uint256 updatedAt);
}
