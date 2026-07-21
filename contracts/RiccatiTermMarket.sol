// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IERC20Metadata } from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { IERC4626 } from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";
import { Ownable2Step } from "@openzeppelin/contracts/access/Ownable2Step.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { RiccatiPrincipalToken } from "./tokens/RiccatiPrincipalToken.sol";
import { RiccatiYieldToken } from "./tokens/RiccatiYieldToken.sol";

/// @notice Splits an ERC-4626 position into a principal claim and a transferable yield claim.
/// @dev All accounting is denominated in the ERC-4626 accounting asset, not vault shares.
contract RiccatiTermMarket is Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant INDEX_SCALE = 1e27;
    uint256 public constant RATE_SCALE = 1e18;
    uint256 public constant BPS = 10_000;
    uint256 public constant MAX_YIELD_FEE_BPS = 500;
    uint256 public constant CLAIM_WINDOW = 180 days;

    error AlreadySettled();
    error BadFee();
    error FeeOnTransferUnsupported();
    error GuardianCannotUnpause();
    error InvalidAddress();
    error MarketMatured();
    error MarketNotMatured();
    error MarketUnderwater();
    error NewSplitsPaused();
    error NotAuthorized();
    error NothingToClaim();
    error OnlyYieldToken();
    error ZeroAmount();
    error ZeroShares();

    IERC20 public immutable asset;
    IERC4626 public immutable yieldSource;
    RiccatiPrincipalToken public immutable principalToken;
    RiccatiYieldToken public immutable yieldToken;
    uint256 public immutable maturity;
    address public immutable feeRecipient;
    uint16 public immutable yieldFeeBps;

    address public guardian;
    bool public newSplitsPaused;
    bool public settled;
    uint256 public totalPrincipal;
    uint256 public accumulatedYieldPerToken;
    uint256 public yieldReserve;
    uint256 public settlementReserve;
    uint256 public settlementRate;
    uint256 public lastHarvest;

    mapping(address account => uint256 amount) public accruedYield;
    mapping(address account => uint256 remainder) public accruedYieldRemainder;
    mapping(address account => uint256 indexDebt) public yieldIndexDebt;
    mapping(address account => uint256 remainder) public yieldIndexDebtRemainder;

    event Split(address indexed caller, address indexed receiver, uint256 assets, uint256 vaultShares);
    event Merged(address indexed caller, address indexed receiver, uint256 units, uint256 assetsOut);
    event YieldHarvested(uint256 grossAssets, uint256 feeAssets, uint256 netAssets, uint256 index);
    event YieldClaimed(address indexed account, address indexed receiver, uint256 assets);
    event MarketSettled(uint256 principalSupply, uint256 assets, uint256 rate);
    event PrincipalRedeemed(address indexed account, address indexed receiver, uint256 units, uint256 assets);
    event NewSplitsPauseSet(bool paused);
    event ExpiredYieldSwept(uint256 assets);
    event GuardianSet(address indexed guardian);

    constructor(
        IERC4626 yieldSource_,
        uint256 maturity_,
        address admin_,
        address feeRecipient_,
        uint16 yieldFeeBps_,
        string memory marketLabel_
    ) Ownable(admin_) {
        if (address(yieldSource_) == address(0) || admin_ == address(0) || feeRecipient_ == address(0)) {
            revert InvalidAddress();
        }
        if (maturity_ <= block.timestamp) revert MarketMatured();
        if (yieldFeeBps_ > MAX_YIELD_FEE_BPS) revert BadFee();

        yieldSource = yieldSource_;
        IERC20 asset_ = IERC20(yieldSource_.asset());
        asset = asset_;
        maturity = maturity_;
        feeRecipient = feeRecipient_;
        yieldFeeBps = yieldFeeBps_;
        guardian = admin_;

        uint8 decimals_ = IERC20Metadata(address(asset_)).decimals();
        principalToken = new RiccatiPrincipalToken(
            string.concat("Riccati Principal ", marketLabel_),
            string.concat("PT-", marketLabel_),
            decimals_,
            maturity_
        );
        yieldToken = new RiccatiYieldToken(
            string.concat("Riccati Yield ", marketLabel_),
            string.concat("YT-", marketLabel_),
            decimals_,
            maturity_
        );

        asset_.forceApprove(address(yieldSource_), type(uint256).max);
        emit GuardianSet(admin_);
    }

    /// @notice Deposit accounting assets and receive equal nominal units of PT and YT.
    function split(uint256 assets, address receiver) external nonReentrant returns (uint256 units) {
        if (block.timestamp >= maturity) revert MarketMatured();
        if (newSplitsPaused) revert NewSplitsPaused();
        if (assets == 0) revert ZeroAmount();
        if (receiver == address(0)) revert InvalidAddress();

        _harvest();
        if (totalPrincipal != 0 && _currentVaultAssets() < totalPrincipal) revert MarketUnderwater();
        _settleAccount(receiver);

        uint256 balanceBefore = asset.balanceOf(address(this));
        asset.safeTransferFrom(msg.sender, address(this), assets);
        if (asset.balanceOf(address(this)) - balanceBefore != assets) revert FeeOnTransferUnsupported();

        uint256 shares = yieldSource.deposit(assets, address(this));
        if (shares == 0) revert ZeroShares();

        uint256 principalAfter = totalPrincipal + assets;
        if (_currentVaultAssets() < principalAfter) revert MarketUnderwater();
        totalPrincipal = principalAfter;
        principalToken.mint(receiver, assets);
        yieldToken.mint(receiver, assets);
        _syncDebt(receiver);

        emit Split(msg.sender, receiver, assets, shares);
        return assets;
    }

    /// @notice Recombine equal PT and YT before maturity. Realized yield remains separately claimable.
    function merge(uint256 units, address receiver) external nonReentrant returns (uint256 assetsOut) {
        if (block.timestamp >= maturity) revert MarketMatured();
        if (units == 0) revert ZeroAmount();
        if (receiver == address(0)) revert InvalidAddress();

        _harvest();
        _settleAccount(msg.sender);

        uint256 principalBefore = totalPrincipal;
        uint256 vaultAssets = _currentVaultAssets();
        uint256 rate = principalBefore == 0
            ? 0
            : Math.min(RATE_SCALE, Math.mulDiv(vaultAssets, RATE_SCALE, principalBefore));
        assetsOut = Math.mulDiv(units, rate, RATE_SCALE);

        principalToken.burn(msg.sender, units);
        yieldToken.burn(msg.sender, units);
        totalPrincipal = principalBefore - units;
        _syncDebt(msg.sender);

        if (assetsOut != 0) yieldSource.withdraw(assetsOut, receiver, address(this));
        emit Merged(msg.sender, receiver, units, assetsOut);
    }

    /// @notice Realize positive yield above the principal high-watermark for current YT holders.
    function harvest() external nonReentrant returns (uint256 netAssets) {
        if (block.timestamp >= maturity) revert MarketMatured();
        return _harvest();
    }

    /// @notice Freeze a deterministic PT redemption rate and remove all assets from the yield source.
    function settleMaturity() public nonReentrant returns (uint256 rate) {
        return _settleMaturity();
    }

    function redeemPrincipal(uint256 units, address receiver)
        external
        nonReentrant
        returns (uint256 assetsOut)
    {
        if (block.timestamp < maturity) revert MarketNotMatured();
        if (units == 0) revert ZeroAmount();
        if (receiver == address(0)) revert InvalidAddress();
        if (!settled) _settleMaturity();

        principalToken.burn(msg.sender, units);
        totalPrincipal -= units;
        assetsOut = Math.mulDiv(units, settlementRate, RATE_SCALE);
        settlementReserve -= assetsOut;
        asset.safeTransfer(receiver, assetsOut);

        emit PrincipalRedeemed(msg.sender, receiver, units, assetsOut);
    }

    function claimYield(address receiver) external nonReentrant returns (uint256 assetsOut) {
        if (receiver == address(0)) revert InvalidAddress();
        if (block.timestamp < maturity) {
            _harvest();
        } else if (!settled) {
            _settleMaturity();
        }
        _settleAccount(msg.sender);

        uint256 owed = accruedYield[msg.sender];
        assetsOut = Math.min(owed, yieldReserve);
        if (assetsOut == 0) revert NothingToClaim();
        accruedYield[msg.sender] = owed - assetsOut;
        yieldReserve -= assetsOut;
        asset.safeTransfer(receiver, assetsOut);
        emit YieldClaimed(msg.sender, receiver, assetsOut);
    }

    function previewMerge(uint256 units) external view returns (uint256 assetsOut) {
        if (totalPrincipal == 0) return 0;
        uint256 rate = Math.min(RATE_SCALE, Math.mulDiv(_currentVaultAssets(), RATE_SCALE, totalPrincipal));
        return Math.mulDiv(units, rate, RATE_SCALE);
    }

    /// @notice Conservative accounting-asset value of one nominal PT unit, scaled by 1e18.
    function principalRate() external view returns (uint256) {
        if (settled) return settlementRate;
        if (totalPrincipal == 0) return 0;
        return Math.min(RATE_SCALE, Math.mulDiv(_currentVaultAssets(), RATE_SCALE, totalPrincipal));
    }

    function pendingYield(address account) external view returns (uint256) {
        (uint256 unsettled, uint256 remainder) = _pendingIndexDelta(account);
        return accruedYield[account] + unsettled + (accruedYieldRemainder[account] + remainder) / INDEX_SCALE;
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

    /// @dev Unclaimed yield becomes protocol safety capital after a fixed, public claim window.
    function sweepExpiredYield() external onlyOwner nonReentrant returns (uint256 amount) {
        if (!settled || block.timestamp < maturity + CLAIM_WINDOW) revert MarketNotMatured();
        amount = yieldReserve;
        yieldReserve = 0;
        if (amount != 0) asset.safeTransfer(feeRecipient, amount);
        emit ExpiredYieldSwept(amount);
    }

    function checkpointTransfer(address from, address to) external nonReentrant {
        if (msg.sender != address(yieldToken)) revert OnlyYieldToken();
        if (block.timestamp < maturity) {
            _harvest();
        } else if (!settled) {
            _settleMaturity();
        }
        _settleAccount(from);
        if (to != from) _settleAccount(to);
    }

    function finishTransfer(address from, address to) external {
        if (msg.sender != address(yieldToken)) revert OnlyYieldToken();
        _syncDebt(from);
        if (to != from) _syncDebt(to);
    }

    function _harvest() internal returns (uint256 netAssets) {
        if (settled || block.timestamp >= maturity) return 0;
        uint256 supply = yieldToken.totalSupply();
        if (supply == 0) {
            lastHarvest = block.timestamp;
            return 0;
        }

        uint256 vaultAssets = _currentVaultAssets();
        if (vaultAssets <= totalPrincipal) {
            lastHarvest = block.timestamp;
            return 0;
        }

        uint256 surplus = vaultAssets - totalPrincipal;
        uint256 sharesToRedeem = yieldSource.convertToShares(surplus);
        if (sharesToRedeem == 0) {
            lastHarvest = block.timestamp;
            return 0;
        }

        uint256 grossAssets = yieldSource.redeem(sharesToRedeem, address(this), address(this));
        uint256 feeAssets = Math.mulDiv(grossAssets, yieldFeeBps, BPS);
        netAssets = grossAssets - feeAssets;

        if (feeAssets != 0) asset.safeTransfer(feeRecipient, feeAssets);
        if (netAssets != 0) {
            yieldReserve += netAssets;
            accumulatedYieldPerToken += Math.mulDiv(netAssets, INDEX_SCALE, supply);
        }
        lastHarvest = block.timestamp;
        emit YieldHarvested(grossAssets, feeAssets, netAssets, accumulatedYieldPerToken);
    }

    function _settleMaturity() internal returns (uint256 rate) {
        if (block.timestamp < maturity) revert MarketNotMatured();
        if (settled) return settlementRate;

        uint256 shares = yieldSource.balanceOf(address(this));
        uint256 assetsOut = shares == 0 ? 0 : yieldSource.redeem(shares, address(this), address(this));
        uint256 principalSupply = principalToken.totalSupply();
        uint256 principalAssets = Math.min(assetsOut, principalSupply);
        uint256 finalYield = assetsOut - principalAssets;

        if (finalYield != 0) {
            uint256 feeAssets = Math.mulDiv(finalYield, yieldFeeBps, BPS);
            uint256 netAssets = finalYield - feeAssets;
            uint256 yieldSupply = yieldToken.totalSupply();

            if (feeAssets != 0) asset.safeTransfer(feeRecipient, feeAssets);
            if (netAssets != 0) {
                yieldReserve += netAssets;
                if (yieldSupply != 0) {
                    accumulatedYieldPerToken += Math.mulDiv(netAssets, INDEX_SCALE, yieldSupply);
                }
            }
            emit YieldHarvested(finalYield, feeAssets, netAssets, accumulatedYieldPerToken);
        }

        settled = true;
        rate = principalSupply == 0 ? 0 : Math.mulDiv(principalAssets, RATE_SCALE, principalSupply);
        settlementRate = rate;
        settlementReserve = principalAssets;
        lastHarvest = block.timestamp;
        emit MarketSettled(principalSupply, principalAssets, rate);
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
        uint256 balance = yieldToken.balanceOf(account);
        yieldIndexDebt[account] = Math.mulDiv(balance, accumulatedYieldPerToken, INDEX_SCALE);
        yieldIndexDebtRemainder[account] = mulmod(balance, accumulatedYieldPerToken, INDEX_SCALE);
    }

    function _pendingIndexDelta(address account) internal view returns (uint256 whole, uint256 remainder) {
        uint256 balance = yieldToken.balanceOf(account);
        uint256 accumulated = Math.mulDiv(balance, accumulatedYieldPerToken, INDEX_SCALE);
        uint256 accumulatedRemainder = mulmod(balance, accumulatedYieldPerToken, INDEX_SCALE);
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

    function _currentVaultAssets() internal view returns (uint256) {
        return yieldSource.previewRedeem(yieldSource.balanceOf(address(this)));
    }
}
