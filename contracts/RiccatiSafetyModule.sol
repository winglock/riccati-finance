// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { ERC20 } from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import { ERC4626 } from "@openzeppelin/contracts/token/ERC20/extensions/ERC4626.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Ownable2Step } from "@openzeppelin/contracts/access/Ownable2Step.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @notice Real-USDC junior reserve. Shares are deliberately non-transferable and never accepted as collateral.
contract RiccatiSafetyModule is ERC4626, Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    struct WithdrawalRequest {
        uint128 shares;
        uint64 unlockTime;
    }

    struct CoverLimit {
        uint128 maximum;
        uint128 used;
    }

    error CooldownActive();
    error CooldownExpired();
    error CoverLimitExceeded();
    error DepositsPaused();
    error DirectExitDisabled();
    error InvalidAddress();
    error InvalidCooldown();
    error NotBootstrapped();
    error NoRequest();
    error NonTransferable();
    error ReserveFloor();

    uint256 public constant MIN_COOLDOWN = 7 days;
    uint256 public constant MAX_COOLDOWN = 30 days;
    uint256 public constant WITHDRAWAL_WINDOW = 2 days;
    uint256 public constant MIN_BOOTSTRAP_ASSETS = 100e6;
    address public constant LOCKED_SHARES_HOLDER = address(0x000000000000000000000000000000000000dEaD);

    uint64 public cooldown;
    bool public depositsPaused;
    bool public bootstrapped;
    uint256 public minimumReserveAssets;
    mapping(address account => WithdrawalRequest request) public withdrawalRequests;
    mapping(address market => CoverLimit limit) public coverLimits;

    event WithdrawalRequested(address indexed account, uint256 shares, uint256 unlockTime);
    event WithdrawalCancelled(address indexed account);
    event WithdrawalExecuted(
        address indexed account, address indexed receiver, uint256 shares, uint256 assets
    );
    event MarketCoverLimitSet(address indexed market, uint256 maximum);
    event MarketCovered(address indexed market, uint256 assets, uint256 cumulativeUsed);
    event DepositsPauseSet(bool paused);
    event MinimumReserveSet(uint256 assets);
    event CooldownSet(uint256 cooldown);
    event Bootstrapped(uint256 seedAssets, uint256 lockedAssets, uint256 lockedShares);

    constructor(IERC20 asset_, address admin_, uint64 cooldown_)
        ERC20("Riccati Junior Reserve", "jFLOW")
        ERC4626(asset_)
        Ownable(admin_)
    {
        if (address(asset_) == address(0) || admin_ == address(0)) {
            revert InvalidAddress();
        }
        depositsPaused = true;
        _setCooldown(cooldown_);
        emit DepositsPauseSet(true);
    }

    /// @notice Seeds real USDC and permanently locks the initial ownership before public deposits open.
    function bootstrap(uint256 seedAssets) external onlyOwner nonReentrant returns (uint256 lockedShares) {
        if (bootstrapped || totalSupply() != 0 || seedAssets < MIN_BOOTSTRAP_ASSETS) {
            revert NotBootstrapped();
        }
        uint256 balanceBefore = IERC20(asset()).balanceOf(address(this));
        IERC20(asset()).safeTransferFrom(msg.sender, address(this), seedAssets);
        if (IERC20(asset()).balanceOf(address(this)) - balanceBefore != seedAssets) {
            revert NotBootstrapped();
        }

        uint256 lockedAssets = totalAssets();
        lockedShares = lockedAssets;
        bootstrapped = true;
        _mint(LOCKED_SHARES_HOLDER, lockedShares);
        emit Bootstrapped(seedAssets, lockedAssets, lockedShares);
    }

    function deposit(uint256 assets, address receiver) public override returns (uint256 shares) {
        if (depositsPaused) revert DepositsPaused();
        return super.deposit(assets, receiver);
    }

    function mint(uint256 shares, address receiver) public override returns (uint256 assets) {
        if (depositsPaused) revert DepositsPaused();
        return super.mint(shares, receiver);
    }

    function withdraw(uint256, address, address) public pure override returns (uint256) {
        revert DirectExitDisabled();
    }

    function redeem(uint256, address, address) public pure override returns (uint256) {
        revert DirectExitDisabled();
    }

    function maxWithdraw(address) public pure override returns (uint256) {
        return 0;
    }

    function maxRedeem(address) public pure override returns (uint256) {
        return 0;
    }

    function requestRedeem(uint128 shares) external {
        if (shares == 0 || shares > balanceOf(msg.sender)) revert NoRequest();
        uint64 unlockTime = uint64(block.timestamp + cooldown);
        withdrawalRequests[msg.sender] = WithdrawalRequest({ shares: shares, unlockTime: unlockTime });
        emit WithdrawalRequested(msg.sender, shares, unlockTime);
    }

    function cancelRedeem() external {
        if (withdrawalRequests[msg.sender].shares == 0) revert NoRequest();
        delete withdrawalRequests[msg.sender];
        emit WithdrawalCancelled(msg.sender);
    }

    function executeRedeem(address receiver) external nonReentrant returns (uint256 assets) {
        if (receiver == address(0)) revert InvalidAddress();
        WithdrawalRequest memory request = withdrawalRequests[msg.sender];
        if (request.shares == 0) revert NoRequest();
        if (block.timestamp < request.unlockTime) revert CooldownActive();
        if (block.timestamp > uint256(request.unlockTime) + WITHDRAWAL_WINDOW) revert CooldownExpired();

        assets = previewRedeem(request.shares);
        if (totalAssets() - assets < minimumReserveAssets) revert ReserveFloor();
        delete withdrawalRequests[msg.sender];
        _withdraw(msg.sender, receiver, msg.sender, assets, request.shares);
        emit WithdrawalExecuted(msg.sender, receiver, request.shares, assets);
    }

    function coverMarket(address market, uint256 assets) external onlyOwner nonReentrant {
        CoverLimit storage limit = coverLimits[market];
        uint256 usedAfter = uint256(limit.used) + assets;
        if (market == address(0) || assets == 0 || usedAfter > limit.maximum) revert CoverLimitExceeded();
        uint256 reserveAssets = totalAssets();
        if (assets > reserveAssets || reserveAssets - assets < minimumReserveAssets) revert ReserveFloor();
        limit.used = uint128(usedAfter);
        IERC20(asset()).safeTransfer(market, assets);
        emit MarketCovered(market, assets, usedAfter);
    }

    function setMarketCoverLimit(address market, uint128 maximum) external onlyOwner {
        if (market == address(0)) revert InvalidAddress();
        CoverLimit storage limit = coverLimits[market];
        if (maximum < limit.used) revert CoverLimitExceeded();
        limit.maximum = maximum;
        emit MarketCoverLimitSet(market, maximum);
    }

    function setDepositsPaused(bool paused_) external onlyOwner {
        if (!paused_ && !bootstrapped) revert NotBootstrapped();
        depositsPaused = paused_;
        emit DepositsPauseSet(paused_);
    }

    function setMinimumReserveAssets(uint256 assets) external onlyOwner {
        minimumReserveAssets = assets;
        emit MinimumReserveSet(assets);
    }

    function setCooldown(uint64 cooldown_) external onlyOwner {
        _setCooldown(cooldown_);
    }

    function _setCooldown(uint64 cooldown_) internal {
        if (cooldown_ < MIN_COOLDOWN || cooldown_ > MAX_COOLDOWN) revert InvalidCooldown();
        cooldown = cooldown_;
        emit CooldownSet(cooldown_);
    }

    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to != address(0)) revert NonTransferable();
        super._update(from, to, value);
    }
}
