// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Test } from "forge-std/Test.sol";
import { MockUSDC } from "../mocks/MockUSDC.sol";
import { RiccatiCashflowMarket } from "../RiccatiCashflowMarket.sol";
import { RiccatiYieldToken } from "../tokens/RiccatiYieldToken.sol";

contract RiccatiCashflowMarketTest is Test {
    uint256 internal constant UNIT = 1e6;

    MockUSDC internal meme;
    MockUSDC internal usdc;
    RiccatiCashflowMarket internal market;
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal fees = makeAddr("fees");

    function setUp() public {
        meme = new MockUSDC();
        usdc = new MockUSDC();
        market = new RiccatiCashflowMarket(
            meme, usdc, block.timestamp + 90 days, address(this), address(this), fees, 300, "MEME-FEE-90D"
        );
        meme.mint(alice, 10_000 * UNIT);
        usdc.mint(address(this), 10_000 * UNIT);
        vm.prank(alice);
        meme.approve(address(market), type(uint256).max);
        usdc.approve(address(market), type(uint256).max);
    }

    function testSeparateUSDCFlowBelongsToCurrentYTAndTransfersPreserveHistory() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);
        market.notifyReward(100 * UNIT);

        RiccatiYieldToken yt = market.yieldToken();
        vm.prank(alice);
        yt.transfer(bob, 500 * UNIT);
        assertApproxEqAbs(market.pendingReward(alice), 97 * UNIT, 1);
        assertEq(market.pendingReward(bob), 0);

        market.notifyReward(100 * UNIT);
        assertApproxEqAbs(market.pendingReward(alice), 145_500_000, 1);
        assertApproxEqAbs(market.pendingReward(bob), 48_500_000, 1);
        assertEq(usdc.balanceOf(fees), 6 * UNIT);
    }

    function testMaturityRedeemsNativePrincipalAndLeavesRewardClaim() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);
        market.notifyReward(100 * UNIT);
        vm.warp(market.maturity());
        market.settleMaturity();

        uint256 principalBefore = meme.balanceOf(alice);
        vm.prank(alice);
        market.redeemPrincipal(1_000 * UNIT, alice);
        assertEq(meme.balanceOf(alice) - principalBefore, 1_000 * UNIT);

        uint256 rewardBefore = usdc.balanceOf(alice);
        vm.prank(alice);
        market.claimReward(alice);
        assertApproxEqAbs(usdc.balanceOf(alice) - rewardBefore, 97 * UNIT, 1);
    }

    function testOnlyNotifierCanFundCashflow() public {
        vm.prank(alice);
        market.split(1_000 * UNIT, alice);
        vm.expectRevert(RiccatiCashflowMarket.OnlyNotifier.selector);
        vm.prank(bob);
        market.notifyReward(100 * UNIT);
    }
}
