// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Ownable2Step } from "@openzeppelin/contracts/access/Ownable2Step.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { IRiccatiOracle } from "../interfaces/IRiccatiOracle.sol";

/// @notice Testnet and emergency oracle. Production volatile markets require a decentralized adapter instead.
contract RiccatiManualOracle is Ownable2Step, IRiccatiOracle {
    error BadPrice();

    uint256 public price;
    uint256 public updatedAt;

    event PriceUpdated(uint256 price, uint256 updatedAt);

    constructor(address admin_, uint256 initialPrice_) Ownable(admin_) {
        _setPrice(initialPrice_);
    }

    function setPrice(uint256 newPrice) external onlyOwner {
        _setPrice(newPrice);
    }

    function latestPrice() external view returns (uint256, uint256) {
        return (price, updatedAt);
    }

    function _setPrice(uint256 newPrice) internal {
        if (newPrice == 0) revert BadPrice();
        price = newPrice;
        updatedAt = block.timestamp;
        emit PriceUpdated(newPrice, block.timestamp);
    }
}
