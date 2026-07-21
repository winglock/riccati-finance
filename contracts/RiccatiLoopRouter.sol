// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";
import { Ownable2Step } from "@openzeppelin/contracts/access/Ownable2Step.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { RiccatiTermMarket } from "./RiccatiTermMarket.sol";

interface IRiccatiLoopLending {
    function loanAsset() external view returns (address);
    function collateralToken() external view returns (address);
    function maturity() external view returns (uint64);
    function maxLtvBps() external view returns (uint16);
    function originationFeeBps() external view returns (uint16);
    function isOperator(address account, address operator) external view returns (bool);
    function supplyCollateral(uint256 amount, address borrower) external;
    function borrow(uint256 assets, address receiver, address borrower) external returns (uint256 debtShares);
    function repay(uint256 maxAssets, address borrower) external returns (uint256 assets, uint256 shares);
    function borrowCapacityAt(address borrower, uint16 targetLtvBps) external view returns (uint256);
    function previewBorrowDebt(uint256 assets) external view returns (uint256);
}

/// @notice Atomic PT-collateral loop. YT is always delivered to the user and is never collateralized.
contract RiccatiLoopRouter is Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant BPS = 10_000;
    uint256 public constant MAX_STEPS = 8;
    uint256 public constant MAX_LOOP_FEE_BPS = 20;

    error DeadlineExpired();
    error FeeOnTransferUnsupported();
    error IncompatibleMarkets();
    error GuardianCannotUnpause();
    error InvalidAddress();
    error InvalidConfiguration();
    error MarketNotAllowed();
    error OperatorApprovalMissing();
    error NotAuthorized();
    error Paused();
    error Slippage();
    error ZeroAmount();

    address public feeRecipient;
    address public guardian;
    uint16 public loopFeeBps;
    bool public paused;
    mapping(address market => bool allowed) public isTermMarketAllowed;
    mapping(address market => bool allowed) public isLendingMarketAllowed;

    event LoopOpened(
        address indexed user,
        address indexed termMarket,
        address indexed lendingMarket,
        uint256 initialAssets,
        uint256 ytUnits,
        uint256 addedDebtAssets,
        uint256 loopFees,
        uint256 steps,
        uint16 targetLtvBps
    );
    event RepaidWithAsset(
        address indexed user, address indexed lendingMarket, uint256 assets, uint256 shares
    );
    event MarketAllowed(address indexed market, bool termMarket, bool allowed);
    event FeeConfigurationSet(address indexed recipient, uint16 loopFeeBps);
    event PauseSet(bool paused);
    event GuardianSet(address indexed guardian);

    constructor(address admin_, address feeRecipient_, uint16 loopFeeBps_) Ownable(admin_) {
        guardian = admin_;
        _setFeeConfiguration(feeRecipient_, loopFeeBps_);
        emit GuardianSet(admin_);
    }

    function openLoop(
        RiccatiTermMarket termMarket,
        IRiccatiLoopLending lendingMarket,
        uint256 initialAssets,
        uint8 requestedSteps,
        uint16 targetLtvBps,
        uint256 minimumYT,
        uint256 maximumAddedDebtAssets,
        uint256 deadline
    ) external nonReentrant returns (uint256 totalYT, uint256 addedDebtAssets) {
        if (paused) revert Paused();
        if (block.timestamp > deadline) revert DeadlineExpired();
        if (initialAssets == 0 || requestedSteps == 0 || requestedSteps > MAX_STEPS) revert ZeroAmount();
        if (!isTermMarketAllowed[address(termMarket)] || !isLendingMarketAllowed[address(lendingMarket)]) {
            revert MarketNotAllowed();
        }
        if (
            address(termMarket.asset()) != lendingMarket.loanAsset()
                || address(termMarket.principalToken()) != lendingMarket.collateralToken()
                || termMarket.maturity() != lendingMarket.maturity()
                || targetLtvBps > lendingMarket.maxLtvBps()
        ) revert IncompatibleMarkets();
        if (!lendingMarket.isOperator(msg.sender, address(this))) revert OperatorApprovalMissing();

        IERC20 asset = termMarket.asset();
        IERC20 pt = IERC20(address(termMarket.principalToken()));
        IERC20 yt = IERC20(address(termMarket.yieldToken()));
        uint256 startingAssetBalance = asset.balanceOf(address(this));
        asset.safeTransferFrom(msg.sender, address(this), initialAssets);
        if (asset.balanceOf(address(this)) - startingAssetBalance != initialAssets) {
            revert FeeOnTransferUnsupported();
        }
        uint256 currentAssets = initialAssets;
        uint256 loopFees;
        uint256 executedSteps;
        for (uint256 i; i < requestedSteps; ++i) {
            if (currentAssets == 0) break;
            asset.forceApprove(address(termMarket), currentAssets);
            uint256 units = termMarket.split(currentAssets, address(this));
            asset.forceApprove(address(termMarket), 0);
            totalYT += units;
            pt.forceApprove(address(lendingMarket), units);
            lendingMarket.supplyCollateral(units, msg.sender);
            pt.forceApprove(address(lendingMarket), 0);
            executedSteps = i + 1;

            if (i + 1 == requestedSteps) break;
            uint256 remainingDebtCapacity = lendingMarket.borrowCapacityAt(msg.sender, targetLtvBps);
            if (remainingDebtCapacity == 0) break;
            uint256 borrowAssets =
                Math.mulDiv(remainingDebtCapacity, BPS, BPS + lendingMarket.originationFeeBps());
            while (
                borrowAssets != 0 && lendingMarket.previewBorrowDebt(borrowAssets) > remainingDebtCapacity
            ) {
                unchecked {
                    --borrowAssets;
                }
            }
            if (borrowAssets == 0) break;

            lendingMarket.borrow(borrowAssets, address(this), msg.sender);
            addedDebtAssets += lendingMarket.previewBorrowDebt(borrowAssets);
            uint256 fee = Math.mulDiv(borrowAssets, loopFeeBps, BPS);
            if (fee != 0) {
                asset.safeTransfer(feeRecipient, fee);
                loopFees += fee;
            }
            currentAssets = borrowAssets - fee;
        }

        if (totalYT < minimumYT || addedDebtAssets > maximumAddedDebtAssets) revert Slippage();
        yt.safeTransfer(msg.sender, totalYT);
        uint256 endingAssetBalance = asset.balanceOf(address(this));
        uint256 refund =
            endingAssetBalance > startingAssetBalance ? endingAssetBalance - startingAssetBalance : 0;
        if (refund != 0) asset.safeTransfer(msg.sender, refund);

        emit LoopOpened(
            msg.sender,
            address(termMarket),
            address(lendingMarket),
            initialAssets,
            totalYT,
            addedDebtAssets,
            loopFees,
            executedSteps,
            targetLtvBps
        );
    }

    function repayWithAsset(IRiccatiLoopLending lendingMarket, uint256 maxAssets)
        external
        nonReentrant
        returns (uint256 assets, uint256 shares)
    {
        if (!isLendingMarketAllowed[address(lendingMarket)]) revert MarketNotAllowed();
        if (maxAssets == 0) revert ZeroAmount();
        IERC20 token = IERC20(lendingMarket.loanAsset());
        uint256 startingBalance = token.balanceOf(address(this));
        token.safeTransferFrom(msg.sender, address(this), maxAssets);
        if (token.balanceOf(address(this)) - startingBalance != maxAssets) {
            revert FeeOnTransferUnsupported();
        }
        token.forceApprove(address(lendingMarket), maxAssets);
        (assets, shares) = lendingMarket.repay(maxAssets, msg.sender);
        token.forceApprove(address(lendingMarket), 0);
        uint256 endingBalance = token.balanceOf(address(this));
        uint256 refund = endingBalance > startingBalance ? endingBalance - startingBalance : 0;
        if (refund != 0) token.safeTransfer(msg.sender, refund);
        emit RepaidWithAsset(msg.sender, address(lendingMarket), assets, shares);
    }

    function setMarketAllowed(address market, bool termMarket, bool allowed) external onlyOwner {
        if (market == address(0)) revert InvalidAddress();
        if (termMarket) isTermMarketAllowed[market] = allowed;
        else isLendingMarketAllowed[market] = allowed;
        emit MarketAllowed(market, termMarket, allowed);
    }

    function setFeeConfiguration(address feeRecipient_, uint16 loopFeeBps_) external onlyOwner {
        _setFeeConfiguration(feeRecipient_, loopFeeBps_);
    }

    function setPaused(bool paused_) external {
        if (msg.sender != owner()) {
            if (msg.sender != guardian) revert NotAuthorized();
            if (!paused_) revert GuardianCannotUnpause();
        }
        paused = paused_;
        emit PauseSet(paused_);
    }

    function setGuardian(address guardian_) external onlyOwner {
        if (guardian_ == address(0)) revert InvalidAddress();
        guardian = guardian_;
        emit GuardianSet(guardian_);
    }

    function _setFeeConfiguration(address feeRecipient_, uint16 loopFeeBps_) internal {
        if (feeRecipient_ == address(0)) revert InvalidAddress();
        if (loopFeeBps_ > MAX_LOOP_FEE_BPS) revert InvalidConfiguration();
        feeRecipient = feeRecipient_;
        loopFeeBps = loopFeeBps_;
        emit FeeConfigurationSet(feeRecipient_, loopFeeBps_);
    }
}
