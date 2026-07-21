// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Test } from "forge-std/Test.sol";
import { MockUSDC } from "../mocks/MockUSDC.sol";
import { RiccatiFeeController } from "../RiccatiFeeController.sol";
import { RiccatiSafetyModule } from "../RiccatiSafetyModule.sol";

contract RiccatiFeeControllerTest is Test {
    uint256 internal constant UNIT = 1e6;

    MockUSDC internal usdc;
    MockUSDC internal foreignToken;
    RiccatiSafetyModule internal safety;
    RiccatiFeeController internal controller;
    address internal treasury = makeAddr("treasury");
    address internal securityFund = makeAddr("securityFund");

    function setUp() public {
        usdc = new MockUSDC();
        foreignToken = new MockUSDC();
        safety = new RiccatiSafetyModule(usdc, address(this), 7 days);
        controller = new RiccatiFeeController(address(this), address(safety), treasury, securityFund);
    }

    function testAccountingAssetUsesConfiguredSafetySplit() public {
        usdc.mint(address(controller), 1_000 * UNIT);

        controller.distribute(usdc);

        assertEq(controller.accountingAsset(), address(usdc));
        assertEq(usdc.balanceOf(address(safety)), 500 * UNIT);
        assertEq(usdc.balanceOf(treasury), 300 * UNIT);
        assertEq(usdc.balanceOf(securityFund), 200 * UNIT);
    }

    function testForeignRevenueRoutesEntirelyToConversionTreasury() public {
        foreignToken.mint(address(controller), 1_000 * UNIT);

        controller.distribute(foreignToken);

        assertEq(foreignToken.balanceOf(address(safety)), 0);
        assertEq(foreignToken.balanceOf(treasury), 1_000 * UNIT);
        assertEq(foreignToken.balanceOf(securityFund), 0);
        assertEq(foreignToken.balanceOf(address(controller)), 0);
    }

    function testSafetyReserveCannotChangeToDifferentAccountingAsset() public {
        RiccatiSafetyModule foreignSafety = new RiccatiSafetyModule(foreignToken, address(this), 7 days);

        vm.expectRevert(RiccatiFeeController.InvalidSafetyReserve.selector);
        controller.setConfiguration(address(foreignSafety), treasury, securityFund, 5_000, 3_000, 2_000);
    }
}
