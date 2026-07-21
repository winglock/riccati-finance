// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { ERC20 } from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import { IYieldTokenHook } from "../interfaces/IYieldTokenHook.sol";

contract RiccatiYieldToken is ERC20 {
    error OnlyMarket();

    address public immutable market;
    uint256 public immutable maturity;
    uint8 private immutable _tokenDecimals;

    constructor(string memory name_, string memory symbol_, uint8 decimals_, uint256 maturity_)
        ERC20(name_, symbol_)
    {
        market = msg.sender;
        maturity = maturity_;
        _tokenDecimals = decimals_;
    }

    modifier onlyMarket() {
        if (msg.sender != market) revert OnlyMarket();
        _;
    }

    function decimals() public view override returns (uint8) {
        return _tokenDecimals;
    }

    function mint(address to, uint256 amount) external onlyMarket {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external onlyMarket {
        _burn(from, amount);
    }

    function _update(address from, address to, uint256 amount) internal override {
        bool isTransfer = from != address(0) && to != address(0) && amount != 0;
        if (isTransfer) IYieldTokenHook(market).checkpointTransfer(from, to);
        super._update(from, to, amount);
        if (isTransfer) IYieldTokenHook(market).finishTransfer(from, to);
    }
}
