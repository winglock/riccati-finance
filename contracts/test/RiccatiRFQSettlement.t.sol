// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Test } from "forge-std/Test.sol";
import { MockUSDC } from "../mocks/MockUSDC.sol";
import { RiccatiRFQSettlement } from "../RiccatiRFQSettlement.sol";

contract RiccatiRFQSettlementTest is Test {
    uint256 internal constant UNIT = 1e6;
    uint256 internal constant MAKER_KEY = 0xA11CE;

    MockUSDC internal sellToken;
    MockUSDC internal buyToken;
    RiccatiRFQSettlement internal settlement;
    address internal maker;
    address internal taker = makeAddr("taker");
    address internal otherTaker = makeAddr("otherTaker");
    address internal fees = makeAddr("fees");

    function setUp() public {
        maker = vm.addr(MAKER_KEY);
        sellToken = new MockUSDC();
        buyToken = new MockUSDC();
        settlement = new RiccatiRFQSettlement(address(this), fees, 25);
        sellToken.mint(maker, 1_000 * UNIT);
        buyToken.mint(taker, 1_000 * UNIT);

        vm.prank(maker);
        sellToken.approve(address(settlement), type(uint256).max);
        vm.prank(taker);
        buyToken.approve(address(settlement), type(uint256).max);
    }

    function testFillUsesEIP712SignatureAndChargesBuyTokenFee() public {
        RiccatiRFQSettlement.Order memory order = _order(taker, 100 * UNIT, 50 * UNIT, 1);
        bytes memory signature = _sign(order, MAKER_KEY);

        vm.prank(taker);
        bytes32 digest = settlement.fill(order, signature);

        assertEq(sellToken.balanceOf(taker), 100 * UNIT);
        assertEq(buyToken.balanceOf(maker), 49_875_000);
        assertEq(buyToken.balanceOf(fees), 125_000);
        assertTrue(settlement.isUnavailable(digest));
    }

    function testReplayIsRejected() public {
        RiccatiRFQSettlement.Order memory order = _order(taker, 100 * UNIT, 50 * UNIT, 2);
        bytes memory signature = _sign(order, MAKER_KEY);
        vm.prank(taker);
        settlement.fill(order, signature);

        vm.expectRevert(RiccatiRFQSettlement.OrderUnavailable.selector);
        vm.prank(taker);
        settlement.fill(order, signature);
    }

    function testMakerNonceCannotAuthorizeTwoDifferentOrders() public {
        RiccatiRFQSettlement.Order memory first = _order(taker, 100 * UNIT, 50 * UNIT, 8);
        RiccatiRFQSettlement.Order memory second = _order(taker, 101 * UNIT, 50 * UNIT, 8);
        bytes memory firstSignature = _sign(first, MAKER_KEY);
        bytes memory secondSignature = _sign(second, MAKER_KEY);

        vm.prank(taker);
        settlement.fill(first, firstSignature);

        vm.expectRevert(RiccatiRFQSettlement.OrderUnavailable.selector);
        vm.prank(taker);
        settlement.fill(second, secondSignature);
    }

    function testFillCannotExceedMakerSignedFeeLimit() public {
        RiccatiRFQSettlement.Order memory order = _order(taker, 100 * UNIT, 50 * UNIT, 9);
        order.maxFeeBps = 25;
        bytes memory signature = _sign(order, MAKER_KEY);
        settlement.setFeeConfiguration(fees, 26);

        vm.expectRevert(RiccatiRFQSettlement.InvalidOrder.selector);
        vm.prank(taker);
        settlement.fill(order, signature);
    }

    function testWrongSignerAndWrongTakerAreRejected() public {
        RiccatiRFQSettlement.Order memory order = _order(taker, 100 * UNIT, 50 * UNIT, 3);
        bytes memory wrongSignature = _sign(order, 0xB0B);
        vm.expectRevert(RiccatiRFQSettlement.InvalidSignature.selector);
        vm.prank(taker);
        settlement.fill(order, wrongSignature);

        bytes memory signature = _sign(order, MAKER_KEY);
        vm.expectRevert(RiccatiRFQSettlement.InvalidOrder.selector);
        vm.prank(otherTaker);
        settlement.fill(order, signature);
    }

    function testMakerCanCancelSignedOrder() public {
        RiccatiRFQSettlement.Order memory order = _order(taker, 100 * UNIT, 50 * UNIT, 4);
        bytes memory signature = _sign(order, MAKER_KEY);
        vm.prank(maker);
        bytes32 digest = settlement.cancel(order);

        assertTrue(settlement.isUnavailable(digest));
        vm.expectRevert(RiccatiRFQSettlement.OrderUnavailable.selector);
        vm.prank(taker);
        settlement.fill(order, signature);
    }

    function testDomainSeparatorPreventsCrossChainReplay() public {
        RiccatiRFQSettlement.Order memory order = _order(taker, 100 * UNIT, 50 * UNIT, 5);
        bytes32 originalDigest = settlement.hashOrder(order);
        vm.chainId(block.chainid + 1);
        assertNotEq(settlement.hashOrder(order), originalDigest);
    }

    function testExpiredOrderIsRejected() public {
        RiccatiRFQSettlement.Order memory order = _order(taker, 100 * UNIT, 50 * UNIT, 6);
        bytes memory signature = _sign(order, MAKER_KEY);
        vm.warp(order.expiry + 1);
        vm.expectRevert(RiccatiRFQSettlement.DeadlineExpired.selector);
        vm.prank(taker);
        settlement.fill(order, signature);
    }

    function testGuardianCanPauseButOnlyOwnerCanUnpause() public {
        address pauseGuardian = makeAddr("pauseGuardian");
        settlement.setGuardian(pauseGuardian);
        vm.prank(pauseGuardian);
        settlement.setPaused(true);

        RiccatiRFQSettlement.Order memory order = _order(taker, 100 * UNIT, 50 * UNIT, 7);
        bytes memory signature = _sign(order, MAKER_KEY);
        vm.expectRevert(RiccatiRFQSettlement.Paused.selector);
        vm.prank(taker);
        settlement.fill(order, signature);

        vm.expectRevert(RiccatiRFQSettlement.GuardianCannotUnpause.selector);
        vm.prank(pauseGuardian);
        settlement.setPaused(false);
        settlement.setPaused(false);
    }

    function _order(address allowedTaker, uint256 sellAmount, uint256 buyAmount, uint256 nonce)
        internal
        view
        returns (RiccatiRFQSettlement.Order memory)
    {
        return RiccatiRFQSettlement.Order({
            maker: maker,
            taker: allowedTaker,
            sellToken: address(sellToken),
            buyToken: address(buyToken),
            sellAmount: sellAmount,
            buyAmount: buyAmount,
            maxFeeBps: settlement.feeBps(),
            expiry: block.timestamp + 1 days,
            nonce: nonce
        });
    }

    function _sign(RiccatiRFQSettlement.Order memory order, uint256 privateKey)
        internal
        view
        returns (bytes memory)
    {
        bytes32 digest = settlement.hashOrder(order);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(privateKey, digest);
        return abi.encodePacked(r, s, v);
    }
}
