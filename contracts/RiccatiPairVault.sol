// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IERC20Metadata } from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { ERC20 } from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { RiccatiTermMarket } from "./RiccatiTermMarket.sol";

/// @notice Wraps exactly one PT plus one YT into one collateral token. Unmatched YT can never enter.
contract RiccatiPairVault is ERC20, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant INDEX_SCALE = 1e27;

    error InvalidAddress();
    error MarketMatured();
    error NothingToClaim();
    error ZeroAmount();

    RiccatiTermMarket public immutable termMarket;
    IERC20 public immutable principalToken;
    IERC20 public immutable yieldToken;
    IERC20 public immutable accountingAsset;
    uint8 private immutable _pairDecimals;

    uint256 public accumulatedYieldPerPair;
    uint256 public yieldReserve;
    mapping(address account => uint256 amount) public accruedYield;
    mapping(address account => uint256 remainder) public accruedYieldRemainder;
    mapping(address account => uint256 debt) public yieldIndexDebt;
    mapping(address account => uint256 remainder) public yieldIndexDebtRemainder;

    event PairDeposited(address indexed caller, address indexed receiver, uint256 units);
    event PairWithdrawn(
        address indexed caller, address indexed receiver, address indexed account, uint256 units
    );
    event PairMerged(address indexed caller, address indexed receiver, uint256 units, uint256 assetsOut);
    event PairYieldClaimed(address indexed account, address indexed receiver, uint256 assets);

    constructor(RiccatiTermMarket termMarket_, string memory label_)
        ERC20(string.concat("Riccati Paired ", label_), string.concat("PAIR-", label_))
    {
        if (address(termMarket_) == address(0)) revert InvalidAddress();
        termMarket = termMarket_;
        principalToken = IERC20(address(termMarket_.principalToken()));
        yieldToken = IERC20(address(termMarket_.yieldToken()));
        accountingAsset = termMarket_.asset();
        _pairDecimals = IERC20Metadata(address(principalToken)).decimals();
        principalToken.forceApprove(address(termMarket_), type(uint256).max);
        yieldToken.forceApprove(address(termMarket_), type(uint256).max);
    }

    function decimals() public view override returns (uint8) {
        return _pairDecimals;
    }

    function depositPair(uint256 units, address receiver) external nonReentrant returns (uint256 shares) {
        if (units == 0) revert ZeroAmount();
        if (receiver == address(0)) revert InvalidAddress();
        _harvestPairYield();
        _settleAccount(receiver);
        principalToken.safeTransferFrom(msg.sender, address(this), units);
        yieldToken.safeTransferFrom(msg.sender, address(this), units);
        _mint(receiver, units);
        _syncDebt(receiver);
        emit PairDeposited(msg.sender, receiver, units);
        return units;
    }

    function withdrawPair(uint256 units, address receiver, address account) external nonReentrant {
        if (units == 0) revert ZeroAmount();
        if (receiver == address(0)) revert InvalidAddress();
        _harvestPairYield();
        _settleAccount(account);
        if (msg.sender != account) _spendAllowance(account, msg.sender, units);
        _burn(account, units);
        _syncDebt(account);
        principalToken.safeTransfer(receiver, units);
        yieldToken.safeTransfer(receiver, units);
        emit PairWithdrawn(msg.sender, receiver, account, units);
    }

    function mergeToAsset(uint256 units, address receiver) external nonReentrant returns (uint256 assetsOut) {
        if (units == 0) revert ZeroAmount();
        if (receiver == address(0)) revert InvalidAddress();
        if (block.timestamp >= termMarket.maturity()) revert MarketMatured();
        _harvestPairYield();
        _settleAccount(msg.sender);
        _burn(msg.sender, units);
        _syncDebt(msg.sender);
        assetsOut = termMarket.merge(units, receiver);
        emit PairMerged(msg.sender, receiver, units, assetsOut);
    }

    function claimYield(address receiver) external nonReentrant returns (uint256 assets) {
        if (receiver == address(0)) revert InvalidAddress();
        _harvestPairYield();
        _settleAccount(msg.sender);
        uint256 owed = accruedYield[msg.sender];
        assets = Math.min(owed, yieldReserve);
        if (assets == 0) revert NothingToClaim();
        accruedYield[msg.sender] = owed - assets;
        yieldReserve -= assets;
        accountingAsset.safeTransfer(receiver, assets);
        emit PairYieldClaimed(msg.sender, receiver, assets);
    }

    function pendingYield(address account) external view returns (uint256) {
        (uint256 unsettled, uint256 remainder) = _pendingIndexDelta(account);
        return accruedYield[account] + unsettled + (accruedYieldRemainder[account] + remainder) / INDEX_SCALE;
    }

    function _update(address from, address to, uint256 amount) internal override {
        bool isTransfer = from != address(0) && to != address(0) && amount != 0;
        if (isTransfer) {
            _harvestPairYield();
            _settleAccount(from);
            if (to != from) _settleAccount(to);
        }
        super._update(from, to, amount);
        if (isTransfer) {
            _syncDebt(from);
            if (to != from) _syncDebt(to);
        }
    }

    function _harvestPairYield() internal {
        if (block.timestamp < termMarket.maturity()) {
            termMarket.harvest();
        } else if (!termMarket.settled()) {
            termMarket.settleMaturity();
        }
        uint256 pending = termMarket.pendingYield(address(this));
        // Once the term claim window has expired, historical accounting can remain non-zero even
        // though the backing reserve was deliberately swept. Pair exits must never be held hostage
        // by an expired reward claim.
        if (pending == 0 || termMarket.yieldReserve() == 0) return;
        uint256 beforeBalance = accountingAsset.balanceOf(address(this));
        termMarket.claimYield(address(this));
        uint256 received = accountingAsset.balanceOf(address(this)) - beforeBalance;
        uint256 supply = totalSupply();
        if (received == 0 || supply == 0) return;
        yieldReserve += received;
        accumulatedYieldPerPair += Math.mulDiv(received, INDEX_SCALE, supply);
    }

    function _settleAccount(address account) internal {
        if (account == address(0)) return;
        (uint256 unsettled, uint256 remainder) = _pendingIndexDelta(account);
        uint256 totalRemainder = accruedYieldRemainder[account] + remainder;
        accruedYield[account] += unsettled + totalRemainder / INDEX_SCALE;
        accruedYieldRemainder[account] = totalRemainder % INDEX_SCALE;
        _syncDebt(account);
    }

    function _syncDebt(address account) internal {
        if (account == address(0)) return;
        uint256 balance = balanceOf(account);
        yieldIndexDebt[account] = Math.mulDiv(balance, accumulatedYieldPerPair, INDEX_SCALE);
        yieldIndexDebtRemainder[account] = mulmod(balance, accumulatedYieldPerPair, INDEX_SCALE);
    }

    function _pendingIndexDelta(address account) internal view returns (uint256 whole, uint256 remainder) {
        uint256 balance = balanceOf(account);
        uint256 accumulated = Math.mulDiv(balance, accumulatedYieldPerPair, INDEX_SCALE);
        uint256 accumulatedRemainder = mulmod(balance, accumulatedYieldPerPair, INDEX_SCALE);
        uint256 debt = yieldIndexDebt[account];
        uint256 debtRemainder = yieldIndexDebtRemainder[account];
        if (accumulated < debt || (accumulated == debt && accumulatedRemainder <= debtRemainder)) {
            return (0, 0);
        }

        if (accumulatedRemainder >= debtRemainder) {
            return (accumulated - debt, accumulatedRemainder - debtRemainder);
        }
        return (accumulated - debt - 1, INDEX_SCALE - debtRemainder + accumulatedRemainder);
    }
}
