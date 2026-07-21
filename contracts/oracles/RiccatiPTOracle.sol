// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";
import { IRiccatiOracle } from "../interfaces/IRiccatiOracle.sol";

interface IPTSeriesView {
    function maturity() external view returns (uint256);
    function principalRate() external view returns (uint256);
}

/// @notice Deterministic PT/accounting-asset oracle that never values PT above its live backing.
contract RiccatiPTOracle is IRiccatiOracle {
    uint256 public constant BPS = 10_000;

    error BadDiscount();
    error BadMaturity();

    IPTSeriesView public immutable series;
    uint256 public immutable startTime;
    uint256 public immutable maturity;
    uint16 public immutable startingDiscountBps;

    constructor(IPTSeriesView series_, uint16 startingDiscountBps_) {
        uint256 maturity_ = series_.maturity();
        if (maturity_ <= block.timestamp) revert BadMaturity();
        if (startingDiscountBps_ == 0 || startingDiscountBps_ > BPS) revert BadDiscount();
        series = series_;
        startTime = block.timestamp;
        maturity = maturity_;
        startingDiscountBps = startingDiscountBps_;
    }

    function latestPrice() external view returns (uint256 price, uint256 updatedAt) {
        uint256 backingRate = Math.min(1e18, series.principalRate());
        uint256 discountBps;
        if (block.timestamp >= maturity) {
            discountBps = BPS;
        } else {
            uint256 elapsed = block.timestamp - startTime;
            uint256 duration = maturity - startTime;
            discountBps = startingDiscountBps + Math.mulDiv(BPS - startingDiscountBps, elapsed, duration);
        }
        price = Math.mulDiv(backingRate, discountBps, BPS);
        updatedAt = block.timestamp;
    }
}
