// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Test } from "forge-std/Test.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { MockUSDC } from "../mocks/MockUSDC.sol";
import { MockYieldVault } from "../mocks/MockYieldVault.sol";
import { RiccatiTermMarket } from "../RiccatiTermMarket.sol";
import { RiccatiPairVault } from "../RiccatiPairVault.sol";
import { RiccatiYieldToken } from "../tokens/RiccatiYieldToken.sol";

contract RiccatiTermMarketTest is Test {
    uint256 internal constant UNIT = 1e6;

    MockUSDC internal usdc;
    MockYieldVault internal yieldVault;
    RiccatiTermMarket internal market;
    address internal feeRecipient = makeAddr("feeRecipient");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    function setUp() public {
        usdc = new MockUSDC();
        yieldVault = new MockYieldVault(usdc, address(this));
        market = new RiccatiTermMarket(
            yieldVault, block.timestamp + 90 days, address(this), feeRecipient, 300, "USDC-90D"
        );
        usdc.mint(alice, 10_000 * UNIT);
        usdc.mint(address(this), 10_000 * UNIT);
        vm.prank(alice);
        usdc.approve(address(market), type(uint256).max);
        usdc.approve(address(yieldVault), type(uint256).max);
    }

    function testSplitHarvestTransferAndClaim() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);

        yieldVault.donateYield(100 * UNIT);
        market.harvest();
        assertApproxEqAbs(usdc.balanceOf(feeRecipient), 3 * UNIT, 1);
        assertApproxEqAbs(market.pendingYield(alice), 97 * UNIT, 1);

        RiccatiYieldToken yt = market.yieldToken();
        vm.prank(alice);
        yt.transfer(bob, 500 * UNIT);
        assertApproxEqAbs(market.pendingYield(alice), 97 * UNIT, 1, "past yield stays with sender");
        assertEq(market.pendingYield(bob), 0, "buyer receives no historical yield");

        yieldVault.donateYield(100 * UNIT);
        market.harvest();
        assertApproxEqAbs(market.pendingYield(alice), 145_500_000, 1);
        assertApproxEqAbs(market.pendingYield(bob), 48_500_000, 1);

        vm.prank(alice);
        market.claimYield(alice);
        vm.prank(bob);
        market.claimYield(bob);
        assertApproxEqAbs(usdc.balanceOf(bob), 48_500_000, 1);
    }

    function testNegativeYieldWatermarkAndFairMerge() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);

        yieldVault.simulateLoss(100 * UNIT, address(0xBEEF));
        yieldVault.donateYield(100 * UNIT);
        assertEq(market.harvest(), 0, "recovery is not yield");

        yieldVault.donateYield(10 * UNIT);
        assertApproxEqAbs(market.harvest(), 9_700_000, 1);

        yieldVault.simulateLoss(200 * UNIT, address(0xBEEF));
        vm.prank(alice);
        uint256 assetsOut = market.merge(500 * UNIT, alice);
        assertApproxEqAbs(assetsOut, 400 * UNIT, 1, "loss is socialized pro rata");
        assertEq(market.totalPrincipal(), 500 * UNIT);
        assertEq(market.principalToken().totalSupply(), 500 * UNIT);
        assertEq(market.yieldToken().totalSupply(), 500 * UNIT);
    }

    function testNewSplitIsBlockedWhileExistingSeriesIsUnderwater() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);
        yieldVault.simulateLoss(100 * UNIT, address(0xBEEF));
        usdc.mint(bob, 100 * UNIT);
        vm.prank(bob);
        usdc.approve(address(market), type(uint256).max);

        vm.expectRevert(RiccatiTermMarket.MarketUnderwater.selector);
        vm.prank(bob);
        market.split(100 * UNIT, bob);
    }

    function testGuardianCanOnlyEmergencyPauseNewSplits() public {
        address pauseGuardian = makeAddr("pauseGuardian");
        market.setGuardian(pauseGuardian);
        vm.prank(pauseGuardian);
        market.setNewSplitsPaused(true);

        vm.expectRevert(RiccatiTermMarket.NewSplitsPaused.selector);
        vm.prank(alice);
        market.split(UNIT, alice);

        vm.expectRevert(RiccatiTermMarket.GuardianCannotUnpause.selector);
        vm.prank(pauseGuardian);
        market.setNewSplitsPaused(false);

        market.setNewSplitsPaused(false);
        vm.prank(alice);
        market.split(UNIT, alice);
    }

    function testMaturityLocksRedemptionRate() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);
        yieldVault.donateYield(50 * UNIT);
        market.harvest();

        vm.warp(market.maturity());
        market.settleMaturity();
        assertApproxEqAbs(market.settlementRate(), 1e18, 1e10);

        vm.prank(alice);
        uint256 redeemed = market.redeemPrincipal(1_000 * UNIT, alice);
        assertApproxEqAbs(redeemed, 1_000 * UNIT, 1);
        assertEq(market.settlementReserve(), 0);
    }

    function testMaturityAllocatesUnharvestedSurplusToYT() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);
        yieldVault.donateYield(50 * UNIT);

        vm.warp(market.maturity());
        market.settleMaturity();

        assertEq(market.settlementRate(), 1e18, "PT may not receive post-split yield");
        assertEq(market.settlementReserve(), 1_000 * UNIT);
        assertApproxEqAbs(usdc.balanceOf(feeRecipient), 1_500_000, 1);
        assertApproxEqAbs(market.pendingYield(alice), 48_500_000, 1);

        uint256 beforeBalance = usdc.balanceOf(alice);
        vm.prank(alice);
        market.claimYield(alice);
        assertApproxEqAbs(usdc.balanceOf(alice) - beforeBalance, 48_500_000, 1);
    }

    function testMaturitySocializesPrincipalLossWithoutYTAccrual() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);
        yieldVault.simulateLoss(100 * UNIT, address(0xBEEF));

        vm.warp(market.maturity());
        market.settleMaturity();

        assertEq(market.settlementRate(), 0.9e18);
        assertEq(market.settlementReserve(), 900 * UNIT);
        assertEq(market.pendingYield(alice), 0);
    }

    function testPairVaultCanCollectFinalMaturityYield() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);
        RiccatiPairVault pair = new RiccatiPairVault(market, "USDC-90D");

        vm.startPrank(alice);
        market.principalToken().approve(address(pair), type(uint256).max);
        market.yieldToken().approve(address(pair), type(uint256).max);
        pair.depositPair(1_000 * UNIT, alice);
        vm.stopPrank();

        yieldVault.donateYield(100 * UNIT);
        vm.warp(market.maturity());

        vm.prank(alice);
        uint256 claimed = pair.claimYield(alice);
        assertApproxEqAbs(claimed, 97 * UNIT, 1);
        assertTrue(market.settled());
    }

    function testExpiredTermYieldCannotTrapPairTokens() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);
        RiccatiPairVault pair = new RiccatiPairVault(market, "USDC-90D");

        vm.startPrank(alice);
        market.principalToken().approve(address(pair), type(uint256).max);
        market.yieldToken().approve(address(pair), type(uint256).max);
        pair.depositPair(1_000 * UNIT, alice);
        vm.stopPrank();

        yieldVault.donateYield(100 * UNIT);
        vm.warp(market.maturity());
        market.settleMaturity();
        vm.warp(market.maturity() + market.CLAIM_WINDOW());
        market.sweepExpiredYield();
        assertEq(market.yieldReserve(), 0);
        assertGt(market.pendingYield(address(pair)), 0, "expired accounting remains historical");

        vm.prank(alice);
        pair.withdrawPair(1_000 * UNIT, alice, alice);
        assertEq(pair.balanceOf(alice), 0);
        assertEq(market.principalToken().balanceOf(alice), 1_000 * UNIT);
        assertEq(market.yieldToken().balanceOf(alice), 1_000 * UNIT);
    }

    function testFuzzYTRoundingNeverOverAllocates(uint64 depositSeed, uint64 yieldSeed, uint64 transferSeed)
        public
    {
        uint256 depositAssets = bound(uint256(depositSeed), UNIT, 9_000 * UNIT);
        uint256 donatedYield = bound(uint256(yieldSeed), 1, 1_000 * UNIT);
        uint256 transferAmount = bound(uint256(transferSeed), 1, depositAssets - 1);

        vm.prank(alice);
        market.split(depositAssets, alice);
        yieldVault.donateYield(donatedYield);
        market.harvest();

        RiccatiYieldToken yt = market.yieldToken();
        vm.prank(alice);
        yt.transfer(bob, transferAmount);

        uint256 liabilities = market.pendingYield(alice) + market.pendingYield(bob);
        assertLe(liabilities, market.yieldReserve());
        assertLe(market.yieldReserve() - liabilities, 2, "rounding dust is bounded per holder");
    }

    function testPairVaultPreservesYieldOwnership() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);
        RiccatiPairVault pair = new RiccatiPairVault(market, "USDC-90D");

        vm.startPrank(alice);
        market.principalToken().approve(address(pair), type(uint256).max);
        market.yieldToken().approve(address(pair), type(uint256).max);
        pair.depositPair(1_000 * UNIT, alice);
        vm.stopPrank();

        yieldVault.donateYield(100 * UNIT);
        vm.prank(alice);
        pair.transfer(bob, 500 * UNIT);
        assertApproxEqAbs(pair.pendingYield(alice), 97 * UNIT, 1);
        assertEq(pair.pendingYield(bob), 0);

        vm.prank(bob);
        pair.withdrawPair(500 * UNIT, bob, bob);
        assertEq(market.principalToken().balanceOf(bob), 500 * UNIT);
        assertEq(market.yieldToken().balanceOf(bob), 500 * UNIT);
    }
}
