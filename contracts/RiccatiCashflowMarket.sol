// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IERC20Metadata } from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";
import { Ownable2Step } from "@openzeppelin/contracts/access/Ownable2Step.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { RiccatiPrincipalToken } from "./tokens/RiccatiPrincipalToken.sol";
import { RiccatiYieldToken } from "./tokens/RiccatiYieldToken.sol";

/// @notice Tokenizes a native-denominated principal and a separately transferred cashflow.
/// @dev Intended for real USDC creator/launchpad/claimable-fee streams, not embedded LP appreciation.
///      PT from this market is deliberately not enabled as lending collateral by this contract.
contract RiccatiCashflowMarket is Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant INDEX_SCALE = 1e27;
    uint256 public constant RATE_SCALE = 1e18;
    uint256 public constant BPS = 10_000;
    uint256 public constant MAX_CASHFLOW_FEE_BPS = 1_000;
    uint256 public constant CLAIM_WINDOW = 180 days;

    error BadFee();
    error FeeOnTransferUnsupported();
    error GuardianCannotUnpause();
    error InvalidAddress();
    error MarketMatured();
    error MarketNotMatured();
    error MarketUnderwater();
    error NewSplitsPaused();
    error NoSupply();
    error NothingToClaim();
    error NotAuthorized();
    error OnlyNotifier();
    error OnlyYieldToken();
    error ZeroAmount();

    IERC20 public immutable principalAsset;
    IERC20 public immutable rewardToken;
    RiccatiPrincipalToken public immutable principalToken;
    RiccatiYieldToken public immutable yieldToken;
    uint256 public immutable maturity;
    address public immutable feeRecipient;
    uint16 public immutable cashflowFeeBps;

    address public notifier;
    address public guardian;
    bool public newSplitsPaused;
    bool public settled;
    uint256 public totalPrincipal;
    uint256 public accumulatedRewardPerToken;
    uint256 public rewardReserve;
    uint256 public settlementReserve;
    uint256 public settlementRate;

    mapping(address account => uint256 amount) public accruedReward;
    mapping(address account => uint256 remainder) public accruedRewardRemainder;
    mapping(address account => uint256 debt) public rewardIndexDebt;
    mapping(address account => uint256 remainder) public rewardIndexDebtRemainder;

    event Split(address indexed caller, address indexed receiver, uint256 principal);
    event Merged(address indexed caller, address indexed receiver, uint256 units, uint256 principalOut);
    event CashflowNotified(uint256 grossReward, uint256 feeReward, uint256 netReward, uint256 index);
    event RewardClaimed(address indexed account, address indexed receiver, uint256 reward);
    event MarketSettled(uint256 principalSupply, uint256 principalAssets, uint256 rate);
    event PrincipalRedeemed(address indexed account, address indexed receiver, uint256 units, uint256 assets);
    event NotifierSet(address indexed notifier);
    event NewSplitsPauseSet(bool paused);
    event ExpiredRewardSwept(uint256 reward);
    event GuardianSet(address indexed guardian);

    constructor(
        IERC20 principalAsset_,
        IERC20 rewardToken_,
        uint256 maturity_,
        address admin_,
        address notifier_,
        address feeRecipient_,
        uint16 cashflowFeeBps_,
        string memory marketLabel_
    ) Ownable(admin_) {
        if (
            address(principalAsset_) == address(0) || address(rewardToken_) == address(0)
                || address(principalAsset_) == address(rewardToken_) || admin_ == address(0)
                || notifier_ == address(0) || feeRecipient_ == address(0)
        ) revert InvalidAddress();
        if (maturity_ <= block.timestamp) revert MarketMatured();
        if (cashflowFeeBps_ > MAX_CASHFLOW_FEE_BPS) revert BadFee();

        principalAsset = principalAsset_;
        rewardToken = rewardToken_;
        maturity = maturity_;
        notifier = notifier_;
        guardian = admin_;
        feeRecipient = feeRecipient_;
        cashflowFeeBps = cashflowFeeBps_;

        uint8 decimals_ = IERC20Metadata(address(principalAsset_)).decimals();
        principalToken = new RiccatiPrincipalToken(
            string.concat("Riccati Cashflow Principal ", marketLabel_),
            string.concat("PT-", marketLabel_),
            decimals_,
            maturity_
        );
        yieldToken = new RiccatiYieldToken(
            string.concat("Riccati Cashflow Yield ", marketLabel_),
            string.concat("YT-", marketLabel_),
            decimals_,
            maturity_
        );
        emit GuardianSet(admin_);
    }

    function split(uint256 principal, address receiver) external nonReentrant returns (uint256 units) {
        if (block.timestamp >= maturity) revert MarketMatured();
        if (newSplitsPaused) revert NewSplitsPaused();
        if (principal == 0) revert ZeroAmount();
        if (receiver == address(0)) revert InvalidAddress();
        if (totalPrincipal != 0 && principalAsset.balanceOf(address(this)) < totalPrincipal) {
            revert MarketUnderwater();
        }

        _settleAccount(receiver);
        uint256 balanceBefore = principalAsset.balanceOf(address(this));
        principalAsset.safeTransferFrom(msg.sender, address(this), principal);
        if (principalAsset.balanceOf(address(this)) - balanceBefore != principal) {
            revert FeeOnTransferUnsupported();
        }

        totalPrincipal += principal;
        principalToken.mint(receiver, principal);
        yieldToken.mint(receiver, principal);
        _syncDebt(receiver);
        emit Split(msg.sender, receiver, principal);
        return principal;
    }

    function merge(uint256 units, address receiver) external nonReentrant returns (uint256 principalOut) {
        if (block.timestamp >= maturity) revert MarketMatured();
        if (units == 0) revert ZeroAmount();
        if (receiver == address(0)) revert InvalidAddress();

        _settleAccount(msg.sender);
        uint256 principalBefore = totalPrincipal;
        uint256 backing = principalAsset.balanceOf(address(this));
        uint256 rate = principalBefore == 0
            ? 0
            : Math.min(RATE_SCALE, Math.mulDiv(backing, RATE_SCALE, principalBefore));
        principalOut = Math.mulDiv(units, rate, RATE_SCALE);

        principalToken.burn(msg.sender, units);
        yieldToken.burn(msg.sender, units);
        totalPrincipal = principalBefore - units;
        _syncDebt(msg.sender);
        if (principalOut != 0) principalAsset.safeTransfer(receiver, principalOut);
        emit Merged(msg.sender, receiver, units, principalOut);
    }

    function notifyReward(uint256 reward) external nonReentrant returns (uint256 netReward) {
        if (msg.sender != notifier) revert OnlyNotifier();
        if (block.timestamp >= maturity) revert MarketMatured();
        if (reward == 0) revert ZeroAmount();
        uint256 supply = yieldToken.totalSupply();
        if (supply == 0) revert NoSupply();

        uint256 balanceBefore = rewardToken.balanceOf(address(this));
        rewardToken.safeTransferFrom(msg.sender, address(this), reward);
        if (rewardToken.balanceOf(address(this)) - balanceBefore != reward) {
            revert FeeOnTransferUnsupported();
        }

        uint256 feeReward = Math.mulDiv(reward, cashflowFeeBps, BPS);
        netReward = reward - feeReward;
        if (feeReward != 0) rewardToken.safeTransfer(feeRecipient, feeReward);
        rewardReserve += netReward;
        accumulatedRewardPerToken += Math.mulDiv(netReward, INDEX_SCALE, supply);
        emit CashflowNotified(reward, feeReward, netReward, accumulatedRewardPerToken);
    }

    function settleMaturity() public nonReentrant returns (uint256 rate) {
        return _settleMaturity();
    }

    function redeemPrincipal(uint256 units, address receiver)
        external
        nonReentrant
        returns (uint256 principalOut)
    {
        if (block.timestamp < maturity) revert MarketNotMatured();
        if (units == 0) revert ZeroAmount();
        if (receiver == address(0)) revert InvalidAddress();
        if (!settled) _settleMaturity();

        principalToken.burn(msg.sender, units);
        totalPrincipal -= units;
        principalOut = Math.mulDiv(units, settlementRate, RATE_SCALE);
        settlementReserve -= principalOut;
        principalAsset.safeTransfer(receiver, principalOut);
        emit PrincipalRedeemed(msg.sender, receiver, units, principalOut);
    }

    function claimReward(address receiver) external nonReentrant returns (uint256 rewardOut) {
        if (receiver == address(0)) revert InvalidAddress();
        if (block.timestamp >= maturity && !settled) _settleMaturity();
        _settleAccount(msg.sender);

        uint256 owed = accruedReward[msg.sender];
        rewardOut = Math.min(owed, rewardReserve);
        if (rewardOut == 0) revert NothingToClaim();
        accruedReward[msg.sender] = owed - rewardOut;
        rewardReserve -= rewardOut;
        rewardToken.safeTransfer(receiver, rewardOut);
        emit RewardClaimed(msg.sender, receiver, rewardOut);
    }

    function pendingReward(address account) external view returns (uint256) {
        (uint256 unsettled, uint256 remainder) = _pendingIndexDelta(account);
        return
            accruedReward[account] + unsettled + (accruedRewardRemainder[account] + remainder) / INDEX_SCALE;
    }

    function checkpointTransfer(address from, address to) external nonReentrant {
        if (msg.sender != address(yieldToken)) revert OnlyYieldToken();
        if (block.timestamp >= maturity && !settled) _settleMaturity();
        _settleAccount(from);
        if (to != from) _settleAccount(to);
    }

    function finishTransfer(address from, address to) external {
        if (msg.sender != address(yieldToken)) revert OnlyYieldToken();
        _syncDebt(from);
        if (to != from) _syncDebt(to);
    }

    function setNotifier(address notifier_) external onlyOwner {
        if (notifier_ == address(0)) revert InvalidAddress();
        notifier = notifier_;
        emit NotifierSet(notifier_);
    }

    function setNewSplitsPaused(bool paused_) external {
        if (msg.sender != owner()) {
            if (msg.sender != guardian) revert NotAuthorized();
            if (!paused_) revert GuardianCannotUnpause();
        }
        newSplitsPaused = paused_;
        emit NewSplitsPauseSet(paused_);
    }

    function setGuardian(address guardian_) external onlyOwner {
        if (guardian_ == address(0)) revert InvalidAddress();
        guardian = guardian_;
        emit GuardianSet(guardian_);
    }

    function sweepExpiredReward() external onlyOwner nonReentrant returns (uint256 reward) {
        if (!settled || block.timestamp < maturity + CLAIM_WINDOW) revert MarketNotMatured();
        reward = rewardReserve;
        rewardReserve = 0;
        if (reward != 0) rewardToken.safeTransfer(feeRecipient, reward);
        emit ExpiredRewardSwept(reward);
    }

    function _settleMaturity() internal returns (uint256 rate) {
        if (block.timestamp < maturity) revert MarketNotMatured();
        if (settled) return settlementRate;

        uint256 supply = principalToken.totalSupply();
        uint256 principalAssets = Math.min(principalAsset.balanceOf(address(this)), supply);
        rate = supply == 0 ? 0 : Math.mulDiv(principalAssets, RATE_SCALE, supply);
        settlementRate = rate;
        settlementReserve = principalAssets;
        settled = true;
        emit MarketSettled(supply, principalAssets, rate);
    }

    function _settleAccount(address account) internal {
        if (account == address(0)) return;
        (uint256 unsettled, uint256 remainder) = _pendingIndexDelta(account);
        uint256 totalRemainder = accruedRewardRemainder[account] + remainder;
        accruedReward[account] += unsettled + totalRemainder / INDEX_SCALE;
        accruedRewardRemainder[account] = totalRemainder % INDEX_SCALE;
        _syncDebt(account);
    }

    function _syncDebt(address account) internal {
        if (account == address(0)) return;
        uint256 balance = yieldToken.balanceOf(account);
        rewardIndexDebt[account] = Math.mulDiv(balance, accumulatedRewardPerToken, INDEX_SCALE);
        rewardIndexDebtRemainder[account] = mulmod(balance, accumulatedRewardPerToken, INDEX_SCALE);
    }

    function _pendingIndexDelta(address account) internal view returns (uint256 whole, uint256 remainder) {
        uint256 balance = yieldToken.balanceOf(account);
        uint256 accumulated = Math.mulDiv(balance, accumulatedRewardPerToken, INDEX_SCALE);
        uint256 accumulatedRemainder = mulmod(balance, accumulatedRewardPerToken, INDEX_SCALE);
        uint256 debt = rewardIndexDebt[account];
        uint256 debtRemainder = rewardIndexDebtRemainder[account];
        if (accumulated < debt || (accumulated == debt && accumulatedRemainder <= debtRemainder)) {
            return (0, 0);
        }
        if (accumulatedRemainder >= debtRemainder) {
            return (accumulated - debt, accumulatedRemainder - debtRemainder);
        }
        return (accumulated - debt - 1, INDEX_SCALE - debtRemainder + accumulatedRemainder);
    }
}
