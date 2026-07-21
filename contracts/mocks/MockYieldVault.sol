// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { ERC20 } from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import { ERC4626 } from "@openzeppelin/contracts/token/ERC20/extensions/ERC4626.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";

contract MockYieldVault is ERC4626, Ownable {
    using SafeERC20 for IERC20;

    constructor(IERC20 asset_, address admin_)
        ERC20("Mock Arc Yield USDC", "myUSDC")
        ERC4626(asset_)
        Ownable(admin_)
    { }

    function donateYield(uint256 assets) external {
        IERC20(asset()).safeTransferFrom(msg.sender, address(this), assets);
    }

    function simulateLoss(uint256 assets, address receiver) external onlyOwner {
        IERC20(asset()).safeTransfer(receiver, assets);
    }
}
