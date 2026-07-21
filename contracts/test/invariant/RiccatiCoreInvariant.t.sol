// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { Test } from "forge-std/Test.sol";
import { StdInvariant } from "forge-std/StdInvariant.sol";
import { MockUSDC } from "../../mocks/MockUSDC.sol";
import { MockYieldVault } from "../../mocks/MockYieldVault.sol";
import { RiccatiTermMarket } from "../../RiccatiTermMarket.sol";

contract RiccatiTermHandler is Test {
    MockUSDC internal immutable usdc;
    MockYieldVault internal immutable vault;
    RiccatiTermMarket internal immutable market;
    address internal immutable sink;

    constructor(MockUSDC usdc_, MockYieldVault vault_, RiccatiTermMarket market_, address sink_) {
        usdc = usdc_;
        vault = vault_;
        market = market_;
        sink = sink_;
        usdc.approve(address(market_), type(uint256).max);
        usdc.approve(address(vault_), type(uint256).max);
    }

    function split(uint96 seed) external {
        uint256 balance = usdc.balanceOf(address(this));
        if (balance == 0) return;
        market.split(bound(uint256(seed), 1, balance), address(this));
    }

    function donate(uint96 seed) external {
        uint256 balance = usdc.balanceOf(address(this));
        if (balance == 0 || market.totalPrincipal() == 0) return;
        vault.donateYield(bound(uint256(seed), 1, balance));
    }

    function harvest() external {
        if (market.totalPrincipal() != 0) market.harvest();
    }

    function transferYield(uint96 seed) external {
        uint256 balance = market.yieldToken().balanceOf(address(this));
        if (balance == 0) return;
        market.yieldToken().transfer(sink, bound(uint256(seed), 1, balance));
    }

    function claim() external {
        if (market.pendingYield(address(this)) != 0) market.claimYield(address(this));
    }
}

contract RiccatiCoreInvariantTest is StdInvariant, Test {
    uint256 internal constant UNIT = 1e6;

    MockUSDC internal usdc;
    MockYieldVault internal vault;
    RiccatiTermMarket internal market;
    RiccatiTermHandler internal handler;
    address internal sink = makeAddr("sink");

    function setUp() public {
        usdc = new MockUSDC();
        vault = new MockYieldVault(usdc, address(this));
        market = new RiccatiTermMarket(
            vault, block.timestamp + 365 days, address(this), makeAddr("fees"), 300, "INV"
        );
        handler = new RiccatiTermHandler(usdc, vault, market, sink);
        usdc.mint(address(handler), 1_000_000 * UNIT);
        targetContract(address(handler));
    }

    function invariant_PYSuppliesAndPrincipalStayEqual() public view {
        assertEq(market.principalToken().totalSupply(), market.yieldToken().totalSupply());
        assertEq(market.principalToken().totalSupply(), market.totalPrincipal());
    }

    function invariant_YTLiabilitiesNeverExceedRealizedReserve() public view {
        uint256 liabilities = market.pendingYield(address(handler)) + market.pendingYield(sink);
        assertLe(liabilities, market.yieldReserve());
    }

    function invariant_ReservesAreActuallyHeld() public view {
        assertGe(usdc.balanceOf(address(market)), market.yieldReserve() + market.settlementReserve());
    }
}
