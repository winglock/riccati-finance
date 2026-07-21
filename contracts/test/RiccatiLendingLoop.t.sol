// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Test } from "forge-std/Test.sol";
import { MockUSDC } from "../mocks/MockUSDC.sol";
import { MockYieldVault } from "../mocks/MockYieldVault.sol";
import { RiccatiTermMarket } from "../RiccatiTermMarket.sol";
import { RiccatiIsolatedLending, IRiccatiMaturitySeries } from "../RiccatiIsolatedLending.sol";
import { RiccatiLoopRouter, IRiccatiLoopLending } from "../RiccatiLoopRouter.sol";
import { RiccatiPTOracle, IPTSeriesView } from "../oracles/RiccatiPTOracle.sol";

contract RiccatiLendingLoopTest is Test {
    uint256 internal constant UNIT = 1e6;

    MockUSDC internal usdc;
    MockYieldVault internal yieldVault;
    RiccatiTermMarket internal term;
    RiccatiPTOracle internal oracle;
    RiccatiIsolatedLending internal lending;
    RiccatiLoopRouter internal router;
    address internal lender = makeAddr("lender");
    address internal borrower = makeAddr("borrower");
    address internal fees = makeAddr("fees");

    function setUp() public {
        usdc = new MockUSDC();
        yieldVault = new MockYieldVault(usdc, address(this));
        uint64 maturity = uint64(block.timestamp + 90 days);
        term = new RiccatiTermMarket(yieldVault, maturity, address(this), fees, 300, "USDC-90D");
        oracle = new RiccatiPTOracle(IPTSeriesView(address(term)), 9_000);
        lending = new RiccatiIsolatedLending(
            usdc,
            term.principalToken(),
            oracle,
            IRiccatiMaturitySeries(address(term)),
            address(this),
            address(this),
            fees,
            6_500,
            7_500,
            500,
            5,
            1_000,
            1 days,
            maturity - 14 days,
            maturity,
            uint64(0.02e18),
            uint64(0.08e18),
            uint64(1e18),
            uint64(0.8e18),
            2_000_000 * UNIT,
            1_000_000 * UNIT,
            "USDC-PT"
        );
        router = new RiccatiLoopRouter(address(this), fees, 3);
        router.setMarketAllowed(address(term), true, true);
        router.setMarketAllowed(address(lending), false, true);

        usdc.mint(lender, 1_000_000 * UNIT);
        usdc.mint(borrower, 10_000 * UNIT);
        vm.startPrank(lender);
        usdc.approve(address(lending), type(uint256).max);
        lending.deposit(1_000_000 * UNIT, lender);
        vm.stopPrank();

        vm.startPrank(borrower);
        usdc.approve(address(router), type(uint256).max);
        lending.setOperator(address(router), true);
        vm.stopPrank();
    }

    function testOpenLoopCreatesPTCollateralAndYTExposure() public {
        vm.prank(borrower);
        (uint256 ytOut, uint256 debtAdded) = router.openLoop(
            term,
            IRiccatiLoopLending(address(lending)),
            1_000 * UNIT,
            3,
            6_000,
            1_700 * UNIT,
            type(uint256).max,
            block.timestamp + 1 hours
        );

        assertGt(ytOut, 1_700 * UNIT);
        assertGt(debtAdded, 700 * UNIT);
        assertEq(term.yieldToken().balanceOf(borrower), ytOut);
        assertEq(term.principalToken().balanceOf(address(lending)), lending.collateral(borrower));
        assertGt(lending.healthFactor(borrower), 1e18);
        assertEq(usdc.allowance(address(router), address(term)), 0);
        assertEq(term.principalToken().allowance(address(router), address(lending)), 0);
    }

    function testOpenLoopRevertsAboveSignedDebtLimit() public {
        vm.expectRevert(RiccatiLoopRouter.Slippage.selector);
        vm.prank(borrower);
        router.openLoop(
            term,
            IRiccatiLoopLending(address(lending)),
            1_000 * UNIT,
            3,
            6_000,
            1_000 * UNIT,
            1,
            block.timestamp + 1 hours
        );
    }

    function testOpenLoopCannotSweepPreexistingRouterBalance() public {
        uint256 strandedBalance = 17 * UNIT;
        usdc.mint(address(router), strandedBalance);

        vm.prank(borrower);
        router.openLoop(
            term,
            IRiccatiLoopLending(address(lending)),
            1_000 * UNIT,
            2,
            5_000,
            1_000 * UNIT,
            type(uint256).max,
            block.timestamp + 1 hours
        );

        assertEq(usdc.balanceOf(address(router)), strandedBalance);
    }

    function testLoopGuardianCanPauseButCannotUnpause() public {
        address pauseGuardian = makeAddr("pauseGuardian");
        router.setGuardian(pauseGuardian);
        vm.prank(pauseGuardian);
        router.setPaused(true);

        vm.expectRevert(RiccatiLoopRouter.Paused.selector);
        vm.prank(borrower);
        router.openLoop(
            term,
            IRiccatiLoopLending(address(lending)),
            1_000 * UNIT,
            2,
            5_000,
            1_000 * UNIT,
            type(uint256).max,
            block.timestamp + 1 hours
        );

        vm.expectRevert(RiccatiLoopRouter.GuardianCannotUnpause.selector);
        vm.prank(pauseGuardian);
        router.setPaused(false);
        router.setPaused(false);
    }

    function testLendingGuardianCanPauseButCannotUnpause() public {
        address pauseGuardian = makeAddr("lendingGuardian");
        lending.setGuardian(pauseGuardian);

        vm.prank(pauseGuardian);
        lending.setPaused(true, false);
        assertTrue(lending.supplyPaused());
        assertFalse(lending.borrowPaused());

        vm.expectRevert(RiccatiIsolatedLending.GuardianCannotUnpause.selector);
        vm.prank(pauseGuardian);
        lending.setPaused(false, false);

        vm.prank(pauseGuardian);
        lending.setPaused(true, true);
        assertTrue(lending.borrowPaused());

        lending.setPaused(false, false);
        assertFalse(lending.supplyPaused());
        assertFalse(lending.borrowPaused());
    }

    function testVirtualSharesMakeDonationAttackUnprofitable() public {
        RiccatiIsolatedLending fresh = _deployFreshLending();
        address attacker = makeAddr("attacker");
        address victim = makeAddr("victim");
        uint256 donation = 1_000 * UNIT;
        uint256 victimDeposit = 1_000 * UNIT;

        usdc.mint(attacker, donation + 1);
        usdc.mint(victim, victimDeposit);

        vm.startPrank(attacker);
        usdc.approve(address(fresh), type(uint256).max);
        uint256 attackerShares = fresh.deposit(1, attacker);
        usdc.transfer(address(fresh), donation);
        vm.stopPrank();

        vm.startPrank(victim);
        usdc.approve(address(fresh), victimDeposit);
        uint256 victimShares = fresh.deposit(victimDeposit, victim);
        vm.stopPrank();

        vm.prank(attacker);
        uint256 attackerRecovered = fresh.redeem(attackerShares, attacker, attacker);
        vm.prank(victim);
        uint256 victimRecovered = fresh.redeem(victimShares, victim, victim);

        assertGt(victimShares, 0);
        assertLt(attackerRecovered, donation, "attacker cannot recover the donated capital");
        assertGt(victimRecovered, victimDeposit / 2, "victim retains a material redeemable claim");
    }

    function testMaturitySettlementRepaysLoopDebt() public {
        vm.prank(borrower);
        router.openLoop(
            term,
            IRiccatiLoopLending(address(lending)),
            1_000 * UNIT,
            2,
            5_000,
            1_400 * UNIT,
            type(uint256).max,
            block.timestamp + 1 hours
        );

        vm.warp(term.maturity());
        uint256 balanceBefore = usdc.balanceOf(borrower);
        lending.settleMaturedPosition(borrower);
        assertEq(lending.debtAssetsOf(borrower), 0);
        assertEq(lending.collateral(borrower), 0);
        assertGt(usdc.balanceOf(borrower), balanceBefore, "surplus PT returns to borrower");
    }

    function testFixedTermInterestStopsAtMaturity() public {
        _openDirectBorrow(1_000 * UNIT, 500 * UNIT);

        vm.warp(term.maturity());
        lending.accrueInterest();
        uint256 debtAtMaturity = lending.debtAssetsOf(borrower);

        vm.warp(term.maturity() + 30 days);
        assertEq(lending.accrueInterest(), 0);
        assertEq(lending.debtAssetsOf(borrower), debtAtMaturity);
        assertEq(lending.lastAccrual(), term.maturity());
    }

    function testPartialLiquidationImprovesHealth() public {
        _openDirectBorrow(1_000 * UNIT, 580 * UNIT);
        yieldVault.simulateLoss(200 * UNIT, address(0xBEEF));

        uint256 healthBefore = lending.healthFactor(borrower);
        assertLt(healthBefore, 1e18);

        address liquidator = makeAddr("liquidator");
        usdc.mint(liquidator, 100 * UNIT);
        vm.startPrank(liquidator);
        usdc.approve(address(lending), type(uint256).max);
        lending.liquidate(borrower, 100 * UNIT, liquidator);
        vm.stopPrank();

        assertGt(lending.healthFactor(borrower), healthBefore);
        assertGt(term.principalToken().balanceOf(liquidator), 0);
    }

    function testFullLiquidationRecognizesOnlyResidualBadDebt() public {
        _openDirectBorrow(1_000 * UNIT, 500 * UNIT);
        yieldVault.simulateLoss(500 * UNIT, address(0xBEEF));

        address liquidator = makeAddr("liquidator");
        usdc.mint(liquidator, 1_000 * UNIT);
        vm.startPrank(liquidator);
        usdc.approve(address(lending), type(uint256).max);
        lending.liquidate(borrower, type(uint256).max, liquidator);
        vm.stopPrank();

        assertEq(lending.collateral(borrower), 0);
        assertEq(lending.debtAssetsOf(borrower), 0);
        assertGt(lending.cumulativeBadDebt(), 0);
        assertEq(term.principalToken().balanceOf(liquidator), 1_000 * UNIT);
        assertEq(lending.totalAssets(), usdc.balanceOf(address(lending)) + lending.totalBorrowAssets());
    }

    function testUnderwaterMaturityNeverReturnsCollateralProceedsToBorrower() public {
        _openDirectBorrow(1_000 * UNIT, 500 * UNIT);
        yieldVault.simulateLoss(700 * UNIT, address(0xBEEF));
        vm.warp(term.maturity());
        lending.accrueInterest();
        uint256 debtBefore = lending.debtAssetsOf(borrower);
        uint256 balanceBefore = usdc.balanceOf(borrower);
        (uint256 repaid, uint256 surplus) = lending.settleMaturedPosition(borrower);

        assertEq(repaid, 300 * UNIT);
        assertEq(surplus, 0);
        assertEq(usdc.balanceOf(borrower), balanceBefore);
        assertEq(lending.debtAssetsOf(borrower), 0);
        assertApproxEqAbs(lending.cumulativeBadDebt(), debtBefore - repaid, 1);
    }

    function testInterestFeeSharesNeverExceedConfiguredReserveFactor() public {
        _openDirectBorrow(1_000 * UNIT, 500 * UNIT);
        uint256 feeSharesBefore = lending.balanceOf(fees);
        uint256 lenderAssetsBefore = lending.totalAssets();

        vm.warp(block.timestamp + 30 days);
        uint256 interest = lending.accrueInterest();
        uint256 feeShares = lending.balanceOf(fees) - feeSharesBefore;
        uint256 feeAssets = feeShares == 0 ? 0 : feeShares * lending.totalAssets() / lending.totalSupply();

        assertGt(interest, 0);
        assertLe(feeAssets, interest * lending.reserveFactorBps() / lending.BPS() + 1);
        assertGt(lending.totalAssets(), lenderAssetsBefore);
    }

    function _openDirectBorrow(uint256 collateralAssets, uint256 borrowAssets) internal {
        vm.startPrank(borrower);
        usdc.approve(address(term), type(uint256).max);
        term.split(collateralAssets, borrower);
        term.principalToken().approve(address(lending), type(uint256).max);
        lending.supplyCollateral(collateralAssets, borrower);
        lending.borrow(borrowAssets, borrower, borrower);
        vm.stopPrank();
    }

    function _deployFreshLending() internal returns (RiccatiIsolatedLending fresh) {
        fresh = new RiccatiIsolatedLending(
            usdc,
            term.principalToken(),
            oracle,
            IRiccatiMaturitySeries(address(term)),
            address(this),
            address(this),
            fees,
            6_500,
            7_500,
            500,
            5,
            1_000,
            1 days,
            uint64(term.maturity() - 14 days),
            uint64(term.maturity()),
            uint64(0.02e18),
            uint64(0.08e18),
            uint64(1e18),
            uint64(0.8e18),
            2_000_000 * UNIT,
            1_000_000 * UNIT,
            "USDC-PT-FRESH"
        );
    }
}
