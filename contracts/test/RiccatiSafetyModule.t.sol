// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Test } from "forge-std/Test.sol";
import { MockUSDC } from "../mocks/MockUSDC.sol";
import { RiccatiSafetyModule } from "../RiccatiSafetyModule.sol";

contract RiccatiSafetyModuleTest is Test {
    uint256 internal constant UNIT = 1e6;

    MockUSDC internal usdc;
    RiccatiSafetyModule internal safety;
    address internal underwriter = makeAddr("underwriter");
    address internal market = makeAddr("market");

    function setUp() public {
        usdc = new MockUSDC();
        safety = new RiccatiSafetyModule(usdc, address(this), 7 days);
        usdc.mint(address(this), 100 * UNIT);
        usdc.approve(address(safety), type(uint256).max);
        safety.bootstrap(100 * UNIT);
        safety.setDepositsPaused(false);
        usdc.mint(underwriter, 1_000 * UNIT);
        vm.startPrank(underwriter);
        usdc.approve(address(safety), type(uint256).max);
        safety.deposit(1_000 * UNIT, underwriter);
        vm.stopPrank();
        safety.setMarketCoverLimit(market, uint128(200 * UNIT));
    }

    function testCooldownHolderSharesLossAtExecutionNAV() public {
        vm.prank(underwriter);
        safety.requestRedeem(uint128(500 * UNIT));
        safety.coverMarket(market, 100 * UNIT);

        vm.warp(block.timestamp + 7 days);
        uint256 expectedAssets = safety.previewRedeem(500 * UNIT);
        vm.prank(underwriter);
        uint256 assets = safety.executeRedeem(underwriter);
        assertEq(assets, expectedAssets, "withdrawal uses post-loss NAV");
        assertEq(usdc.balanceOf(market), 100 * UNIT);
    }

    function testPublicDepositsCannotOpenBeforeRealSeedIsLocked() public {
        RiccatiSafetyModule fresh = new RiccatiSafetyModule(usdc, address(this), 7 days);
        vm.expectRevert(RiccatiSafetyModule.DepositsPaused.selector);
        vm.prank(underwriter);
        fresh.deposit(UNIT, underwriter);

        vm.expectRevert(RiccatiSafetyModule.NotBootstrapped.selector);
        fresh.setDepositsPaused(false);
    }

    function testBootstrapLocksDonationAndRealSeedAgainstCapture() public {
        RiccatiSafetyModule fresh = new RiccatiSafetyModule(usdc, address(this), 7 days);
        usdc.mint(address(fresh), 50 * UNIT);
        usdc.mint(address(this), 100 * UNIT);
        usdc.approve(address(fresh), type(uint256).max);
        fresh.bootstrap(100 * UNIT);

        assertEq(fresh.totalAssets(), 150 * UNIT);
        assertEq(fresh.balanceOf(fresh.LOCKED_SHARES_HOLDER()), 150 * UNIT);
        fresh.setDepositsPaused(false);
    }

    function testSharesCannotTransfer() public {
        vm.prank(underwriter);
        vm.expectRevert(RiccatiSafetyModule.NonTransferable.selector);
        safety.transfer(makeAddr("buyer"), UNIT);
    }

    function testWithdrawalRequestExpiresAndRequiresFreshCooldown() public {
        uint128 underwriterShares = uint128(safety.balanceOf(underwriter));
        vm.prank(underwriter);
        safety.requestRedeem(underwriterShares);

        vm.warp(block.timestamp + safety.cooldown() + safety.WITHDRAWAL_WINDOW() + 1);
        vm.expectRevert(RiccatiSafetyModule.CooldownExpired.selector);
        vm.prank(underwriter);
        safety.executeRedeem(underwriter);

        vm.prank(underwriter);
        safety.requestRedeem(underwriterShares);
        vm.expectRevert(RiccatiSafetyModule.CooldownActive.selector);
        vm.prank(underwriter);
        safety.executeRedeem(underwriter);
    }
}
