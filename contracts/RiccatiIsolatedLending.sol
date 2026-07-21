// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IERC20Metadata } from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { ERC20 } from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";
import { Ownable2Step } from "@openzeppelin/contracts/access/Ownable2Step.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { IRiccatiOracle } from "./interfaces/IRiccatiOracle.sol";

interface IRiccatiMaturitySeries {
    function asset() external view returns (address);
    function principalToken() external view returns (address);
    function maturity() external view returns (uint256);
    function redeemPrincipal(uint256 units, address receiver) external returns (uint256 assetsOut);
}

/// @notice Immutable, one-collateral/one-loan-asset lending market with isolated bad debt.
contract RiccatiIsolatedLending is ERC20, Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant WAD = 1e18;
    uint256 public constant BPS = 10_000;
    uint256 public constant YEAR = 365 days;
    uint256 public constant MAX_ORIGINATION_FEE_BPS = 20;
    uint256 public constant MAX_RESERVE_FACTOR_BPS = 2_000;
    uint256 public constant VIRTUAL_ASSETS = 1;
    uint256 public constant VIRTUAL_SHARES = 1e6;

    error BorrowCutoffReached();
    error BorrowPaused();
    error CapExceeded();
    error FeeOnTransferUnsupported();
    error HealthyPosition();
    error GuardianCannotUnpause();
    error InsufficientLiquidity();
    error InsolventMarket();
    error InvalidAddress();
    error InvalidConfiguration();
    error InvalidOracle();
    error NotAuthorized();
    error NotMatured();
    error PositionUnhealthy();
    error SupplyPaused();
    error ZeroAmount();

    IERC20 public immutable loanAsset;
    IERC20 public immutable collateralToken;
    IRiccatiOracle public immutable oracle;
    IRiccatiMaturitySeries public immutable maturitySeries;
    address public immutable feeRecipient;

    uint16 public immutable maxLtvBps;
    uint16 public immutable liquidationLtvBps;
    uint16 public immutable liquidationBonusBps;
    uint16 public immutable originationFeeBps;
    uint16 public immutable reserveFactorBps;
    uint64 public immutable oracleMaxDelay;
    uint64 public immutable borrowCutoff;
    uint64 public immutable maturity;

    uint64 public immutable baseRatePerYear;
    uint64 public immutable slopeOnePerYear;
    uint64 public immutable slopeTwoPerYear;
    uint64 public immutable kinkUtilization;
    uint8 private immutable _shareDecimals;

    address public guardian;
    bool public supplyPaused;
    bool public borrowPaused;
    uint256 public supplyCap;
    uint256 public borrowCap;
    uint256 public totalBorrowAssets;
    uint256 public totalBorrowShares;
    uint256 public lastAccrual;
    uint256 public cumulativeBadDebt;

    mapping(address account => uint256 shares) public borrowShares;
    mapping(address account => uint256 amount) public collateral;
    mapping(address account => mapping(address operator => bool approved)) public isOperator;

    event Supplied(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event Withdrawn(
        address indexed caller,
        address indexed owner,
        address indexed receiver,
        uint256 assets,
        uint256 shares
    );
    event CollateralSupplied(address indexed caller, address indexed borrower, uint256 amount);
    event CollateralWithdrawn(address indexed borrower, address indexed receiver, uint256 amount);
    event Borrowed(
        address indexed borrower, address indexed receiver, uint256 assets, uint256 fee, uint256 shares
    );
    event Repaid(address indexed payer, address indexed borrower, uint256 assets, uint256 shares);
    event Liquidated(
        address indexed liquidator, address indexed borrower, uint256 repaidAssets, uint256 seizedCollateral
    );
    event BadDebtRecognized(address indexed borrower, uint256 assets, uint256 shares);
    event InterestAccrued(uint256 interest, uint256 feeAssets, uint256 feeShares, uint256 borrowRate);
    event MaturedPositionSettled(
        address indexed borrower, uint256 collateralRedeemed, uint256 debtRepaid, uint256 surplus
    );
    event OperatorSet(address indexed account, address indexed operator, bool approved);
    event GuardianSet(address indexed guardian);
    event PauseSet(bool supplyPaused, bool borrowPaused);
    event CapsSet(uint256 supplyCap, uint256 borrowCap);

    constructor(
        IERC20 loanAsset_,
        IERC20 collateralToken_,
        IRiccatiOracle oracle_,
        IRiccatiMaturitySeries maturitySeries_,
        address admin_,
        address guardian_,
        address feeRecipient_,
        uint16 maxLtvBps_,
        uint16 liquidationLtvBps_,
        uint16 liquidationBonusBps_,
        uint16 originationFeeBps_,
        uint16 reserveFactorBps_,
        uint64 oracleMaxDelay_,
        uint64 borrowCutoff_,
        uint64 maturity_,
        uint64 baseRatePerYear_,
        uint64 slopeOnePerYear_,
        uint64 slopeTwoPerYear_,
        uint64 kinkUtilization_,
        uint256 supplyCap_,
        uint256 borrowCap_,
        string memory marketLabel_
    ) ERC20(string.concat("Riccati Lend ", marketLabel_), string.concat("a", marketLabel_)) Ownable(admin_) {
        if (
            address(loanAsset_) == address(0) || address(collateralToken_) == address(0)
                || address(oracle_) == address(0) || admin_ == address(0) || guardian_ == address(0)
                || feeRecipient_ == address(0)
        ) revert InvalidAddress();
        if (address(loanAsset_) == address(collateralToken_)) revert InvalidConfiguration();
        if (
            maxLtvBps_ == 0 || maxLtvBps_ >= liquidationLtvBps_ || liquidationLtvBps_ >= BPS
                || liquidationBonusBps_ > 2_000 || originationFeeBps_ > MAX_ORIGINATION_FEE_BPS
                || reserveFactorBps_ > MAX_RESERVE_FACTOR_BPS || oracleMaxDelay_ == 0 || kinkUtilization_ == 0
                || kinkUtilization_ >= WAD
                || uint256(liquidationLtvBps_) * (BPS + liquidationBonusBps_) >= BPS * BPS
        ) revert InvalidConfiguration();
        if (maturity_ != 0 && (borrowCutoff_ == 0 || borrowCutoff_ >= maturity_)) {
            revert InvalidConfiguration();
        }
        if (address(maturitySeries_) != address(0)) {
            if (
                maturitySeries_.asset() != address(loanAsset_)
                    || maturitySeries_.principalToken() != address(collateralToken_)
                    || maturitySeries_.maturity() != maturity_
            ) revert InvalidConfiguration();
        }

        loanAsset = loanAsset_;
        collateralToken = collateralToken_;
        oracle = oracle_;
        maturitySeries = maturitySeries_;
        feeRecipient = feeRecipient_;
        guardian = guardian_;
        maxLtvBps = maxLtvBps_;
        liquidationLtvBps = liquidationLtvBps_;
        liquidationBonusBps = liquidationBonusBps_;
        originationFeeBps = originationFeeBps_;
        reserveFactorBps = reserveFactorBps_;
        oracleMaxDelay = oracleMaxDelay_;
        borrowCutoff = borrowCutoff_;
        maturity = maturity_;
        baseRatePerYear = baseRatePerYear_;
        slopeOnePerYear = slopeOnePerYear_;
        slopeTwoPerYear = slopeTwoPerYear_;
        kinkUtilization = kinkUtilization_;
        supplyCap = supplyCap_;
        borrowCap = borrowCap_;
        lastAccrual = block.timestamp;
        uint8 loanDecimals = IERC20Metadata(address(loanAsset_)).decimals();
        if (loanDecimals > 12) revert InvalidConfiguration();
        _shareDecimals = loanDecimals + 6;
    }

    modifier onlyOwnerOrGuardian() {
        if (msg.sender != owner() && msg.sender != guardian) revert NotAuthorized();
        _;
    }

    function decimals() public view override returns (uint8) {
        return _shareDecimals;
    }

    function totalAssets() public view returns (uint256) {
        return loanAsset.balanceOf(address(this)) + totalBorrowAssets;
    }

    function availableLiquidity() public view returns (uint256) {
        return loanAsset.balanceOf(address(this));
    }

    function deposit(uint256 assets, address receiver) external nonReentrant returns (uint256 shares) {
        if (supplyPaused) revert SupplyPaused();
        if (assets == 0 || receiver == address(0)) revert ZeroAmount();
        accrueInterest();
        uint256 managedBefore = totalAssets();
        if (managedBefore + assets > supplyCap) revert CapExceeded();
        if (totalSupply() != 0 && managedBefore == 0) revert InsolventMarket();
        shares = _assetsToSupplyShares(assets, managedBefore, Math.Rounding.Floor);
        if (shares == 0) revert ZeroAmount();
        _pullExact(loanAsset, msg.sender, assets);
        _mint(receiver, shares);
        emit Supplied(msg.sender, receiver, assets, shares);
    }

    function withdraw(uint256 assets, address receiver, address account)
        external
        nonReentrant
        returns (uint256 shares)
    {
        if (assets == 0 || receiver == address(0)) revert ZeroAmount();
        accrueInterest();
        uint256 managed = totalAssets();
        shares = _assetsToSupplyShares(assets, managed, Math.Rounding.Ceil);
        if (msg.sender != account) _spendAllowance(account, msg.sender, shares);
        if (availableLiquidity() < assets) revert InsufficientLiquidity();
        _burn(account, shares);
        loanAsset.safeTransfer(receiver, assets);
        emit Withdrawn(msg.sender, account, receiver, assets, shares);
    }

    function redeem(uint256 shares, address receiver, address account)
        external
        nonReentrant
        returns (uint256 assets)
    {
        if (shares == 0 || receiver == address(0)) revert ZeroAmount();
        accrueInterest();
        assets = _supplySharesToAssets(shares, totalAssets(), Math.Rounding.Floor);
        if (msg.sender != account) _spendAllowance(account, msg.sender, shares);
        if (availableLiquidity() < assets) revert InsufficientLiquidity();
        _burn(account, shares);
        loanAsset.safeTransfer(receiver, assets);
        emit Withdrawn(msg.sender, account, receiver, assets, shares);
    }

    function supplyCollateral(uint256 amount, address borrower) external nonReentrant {
        if (amount == 0 || borrower == address(0)) revert ZeroAmount();
        _pullExact(collateralToken, msg.sender, amount);
        collateral[borrower] += amount;
        emit CollateralSupplied(msg.sender, borrower, amount);
    }

    function withdrawCollateral(uint256 amount, address receiver) external nonReentrant {
        if (amount == 0 || receiver == address(0)) revert ZeroAmount();
        accrueInterest();
        collateral[msg.sender] -= amount;
        if (!_isHealthy(msg.sender, maxLtvBps)) revert PositionUnhealthy();
        collateralToken.safeTransfer(receiver, amount);
        emit CollateralWithdrawn(msg.sender, receiver, amount);
    }

    function borrow(uint256 assets, address receiver, address borrower)
        external
        nonReentrant
        returns (uint256 debtShares)
    {
        if (borrowPaused) revert BorrowPaused();
        if (assets == 0 || receiver == address(0)) revert ZeroAmount();
        if (msg.sender != borrower && !isOperator[borrower][msg.sender]) revert NotAuthorized();
        if (borrowCutoff != 0 && block.timestamp >= borrowCutoff) revert BorrowCutoffReached();

        accrueInterest();
        uint256 fee = Math.mulDiv(assets, originationFeeBps, BPS, Math.Rounding.Ceil);
        uint256 debtAssets = assets + fee;
        if (totalBorrowAssets + debtAssets > borrowCap) revert CapExceeded();
        if (availableLiquidity() < debtAssets) revert InsufficientLiquidity();

        debtShares = _assetsToBorrowShares(debtAssets, Math.Rounding.Ceil);
        totalBorrowAssets += debtAssets;
        totalBorrowShares += debtShares;
        borrowShares[borrower] += debtShares;
        if (!_isHealthy(borrower, maxLtvBps)) revert PositionUnhealthy();

        loanAsset.safeTransfer(receiver, assets);
        if (fee != 0) loanAsset.safeTransfer(feeRecipient, fee);
        emit Borrowed(borrower, receiver, assets, fee, debtShares);
    }

    function repay(uint256 maxAssets, address borrower)
        external
        nonReentrant
        returns (uint256 assets, uint256 shares)
    {
        if (maxAssets == 0) revert ZeroAmount();
        accrueInterest();
        (assets, shares) = _previewRepay(maxAssets, borrower);
        if (shares == 0) revert ZeroAmount();
        _pullExact(loanAsset, msg.sender, assets);
        _reduceDebt(borrower, assets, shares);
        emit Repaid(msg.sender, borrower, assets, shares);
    }

    function liquidate(address borrower, uint256 maxRepayAssets, address collateralReceiver)
        external
        nonReentrant
        returns (uint256 repaidAssets, uint256 seizedCollateral)
    {
        if (maxRepayAssets == 0 || collateralReceiver == address(0)) revert ZeroAmount();
        accrueInterest();
        if (_isHealthy(borrower, liquidationLtvBps)) revert HealthyPosition();

        uint256 price = _price();
        uint256 borrowerDebt = debtAssetsOf(borrower);
        uint256 collateralValue = Math.mulDiv(collateral[borrower], price, WAD);
        uint256 repayCap = Math.mulDiv(collateralValue, BPS, BPS + liquidationBonusBps);
        uint256 requested = Math.min(maxRepayAssets, Math.min(borrowerDebt, repayCap));
        uint256 shares;
        (repaidAssets, shares) = _previewRepay(requested, borrower);
        if (shares == 0) revert ZeroAmount();

        uint256 seizedValue = Math.mulDiv(repaidAssets, BPS + liquidationBonusBps, BPS, Math.Rounding.Ceil);
        seizedCollateral =
            Math.min(collateral[borrower], Math.mulDiv(seizedValue, WAD, price, Math.Rounding.Ceil));

        _pullExact(loanAsset, msg.sender, repaidAssets);
        _reduceDebt(borrower, repaidAssets, shares);
        collateral[borrower] -= seizedCollateral;
        collateralToken.safeTransfer(collateralReceiver, seizedCollateral);
        emit Liquidated(msg.sender, borrower, repaidAssets, seizedCollateral);

        if (collateral[borrower] == 0 && borrowShares[borrower] != 0) _recognizeBadDebt(borrower);
    }

    /// @notice Redeem matured PT held as collateral, repay debt, and return any surplus to the borrower.
    function settleMaturedPosition(address borrower)
        external
        nonReentrant
        returns (uint256 repaid, uint256 surplus)
    {
        if (address(maturitySeries) == address(0) || block.timestamp < maturity) {
            revert NotMatured();
        }
        accrueInterest();

        uint256 collateralAmount = collateral[borrower];
        if (collateralAmount == 0) revert ZeroAmount();
        collateral[borrower] = 0;
        uint256 redeemed = maturitySeries.redeemPrincipal(collateralAmount, address(this));
        uint256 debt = debtAssetsOf(borrower);
        uint256 borrowerDebtShares = borrowShares[borrower];
        if (redeemed >= debt) {
            repaid = debt;
            if (borrowerDebtShares != 0) _reduceDebt(borrower, debt, borrowerDebtShares);
            surplus = redeemed - debt;
        } else {
            repaid = redeemed;
            borrowShares[borrower] = 0;
            totalBorrowShares -= borrowerDebtShares;
            totalBorrowAssets -= debt;
            uint256 badDebt = debt - redeemed;
            cumulativeBadDebt += badDebt;
            emit BadDebtRecognized(borrower, badDebt, borrowerDebtShares);
        }

        if (surplus != 0) loanAsset.safeTransfer(borrower, surplus);
        emit MaturedPositionSettled(borrower, collateralAmount, repaid, surplus);
    }

    function accrueInterest() public returns (uint256 interest) {
        uint256 accrualTimestamp = maturity == 0 ? block.timestamp : Math.min(block.timestamp, maturity);
        if (accrualTimestamp <= lastAccrual) return 0;
        uint256 elapsed = accrualTimestamp - lastAccrual;
        if (elapsed == 0) return 0;
        lastAccrual = accrualTimestamp;
        if (totalBorrowAssets == 0) return 0;

        uint256 rate = borrowRatePerYear();
        uint256 annualInterest = Math.mulDiv(totalBorrowAssets, rate, WAD);
        interest = Math.mulDiv(annualInterest, elapsed, YEAR);
        if (interest == 0) return 0;

        totalBorrowAssets += interest;
        uint256 feeAssets = Math.mulDiv(interest, reserveFactorBps, BPS);
        uint256 feeShares;
        uint256 supply = totalSupply();
        if (feeAssets != 0 && supply != 0) {
            uint256 assetsAfterFee = totalAssets() - feeAssets;
            feeShares = Math.mulDiv(
                feeAssets, supply + VIRTUAL_SHARES, assetsAfterFee + VIRTUAL_ASSETS, Math.Rounding.Floor
            );
            _mint(feeRecipient, feeShares);
        }
        emit InterestAccrued(interest, feeAssets, feeShares, rate);
    }

    function borrowRatePerYear() public view returns (uint256) {
        uint256 utilization = utilizationWad();
        if (utilization <= kinkUtilization) {
            return baseRatePerYear + Math.mulDiv(slopeOnePerYear, utilization, kinkUtilization);
        }
        return baseRatePerYear + slopeOnePerYear
            + Math.mulDiv(slopeTwoPerYear, utilization - kinkUtilization, WAD - kinkUtilization);
    }

    function utilizationWad() public view returns (uint256) {
        uint256 assets = totalAssets();
        return assets == 0 ? 0 : Math.min(WAD, Math.mulDiv(totalBorrowAssets, WAD, assets));
    }

    function debtAssetsOf(address borrower) public view returns (uint256) {
        uint256 shares = borrowShares[borrower];
        if (shares == 0 || totalBorrowShares == 0) return 0;
        if (shares == totalBorrowShares) return totalBorrowAssets;
        return Math.mulDiv(
            shares, totalBorrowAssets + VIRTUAL_ASSETS, totalBorrowShares + VIRTUAL_SHARES, Math.Rounding.Ceil
        );
    }

    function collateralValueOf(address borrower) public view returns (uint256) {
        return Math.mulDiv(collateral[borrower], _price(), WAD);
    }

    function healthFactor(address borrower) external view returns (uint256) {
        uint256 debt = debtAssetsOf(borrower);
        if (debt == 0) return type(uint256).max;
        uint256 liquidationValue = Math.mulDiv(collateralValueOf(borrower), liquidationLtvBps, BPS);
        return Math.mulDiv(liquidationValue, WAD, debt);
    }

    function borrowCapacityAt(address borrower, uint16 targetLtvBps) external view returns (uint256) {
        if (targetLtvBps > maxLtvBps) revert InvalidConfiguration();
        uint256 targetDebt = Math.mulDiv(collateralValueOf(borrower), targetLtvBps, BPS);
        uint256 debt = debtAssetsOf(borrower);
        return targetDebt > debt ? targetDebt - debt : 0;
    }

    function previewBorrowDebt(uint256 assets) external view returns (uint256) {
        return assets + Math.mulDiv(assets, originationFeeBps, BPS, Math.Rounding.Ceil);
    }

    function setOperator(address operator, bool approved) external {
        isOperator[msg.sender][operator] = approved;
        emit OperatorSet(msg.sender, operator, approved);
    }

    function setGuardian(address guardian_) external onlyOwner {
        if (guardian_ == address(0)) revert InvalidAddress();
        guardian = guardian_;
        emit GuardianSet(guardian_);
    }

    function setPaused(bool supplyPaused_, bool borrowPaused_) external onlyOwnerOrGuardian {
        if (msg.sender != owner() && ((supplyPaused && !supplyPaused_) || (borrowPaused && !borrowPaused_))) {
            revert GuardianCannotUnpause();
        }
        supplyPaused = supplyPaused_;
        borrowPaused = borrowPaused_;
        emit PauseSet(supplyPaused_, borrowPaused_);
    }

    function setCaps(uint256 supplyCap_, uint256 borrowCap_) external onlyOwner {
        supplyCap = supplyCap_;
        borrowCap = borrowCap_;
        emit CapsSet(supplyCap_, borrowCap_);
    }

    function reduceCaps(uint256 supplyCap_, uint256 borrowCap_) external onlyOwnerOrGuardian {
        if (supplyCap_ > supplyCap || borrowCap_ > borrowCap) revert CapExceeded();
        supplyCap = supplyCap_;
        borrowCap = borrowCap_;
        emit CapsSet(supplyCap_, borrowCap_);
    }

    function _previewRepay(uint256 maxAssets, address borrower)
        internal
        view
        returns (uint256 assets, uint256 shares)
    {
        uint256 borrowerShares = borrowShares[borrower];
        uint256 debt = debtAssetsOf(borrower);
        if (maxAssets >= debt) return (debt, borrowerShares);
        shares = Math.mulDiv(
            maxAssets,
            totalBorrowShares + VIRTUAL_SHARES,
            totalBorrowAssets + VIRTUAL_ASSETS,
            Math.Rounding.Floor
        );
        assets = Math.mulDiv(
            shares,
            totalBorrowAssets + VIRTUAL_ASSETS,
            totalBorrowShares + VIRTUAL_SHARES,
            Math.Rounding.Floor
        );
    }

    function _reduceDebt(address borrower, uint256 assets, uint256 shares) internal {
        borrowShares[borrower] -= shares;
        totalBorrowShares -= shares;
        totalBorrowAssets -= assets;
    }

    function _recognizeBadDebt(address borrower) internal {
        uint256 shares = borrowShares[borrower];
        uint256 assets = debtAssetsOf(borrower);
        borrowShares[borrower] = 0;
        totalBorrowShares -= shares;
        totalBorrowAssets -= assets;
        cumulativeBadDebt += assets;
        emit BadDebtRecognized(borrower, assets, shares);
    }

    function _assetsToBorrowShares(uint256 assets, Math.Rounding rounding) internal view returns (uint256) {
        return Math.mulDiv(
            assets, totalBorrowShares + VIRTUAL_SHARES, totalBorrowAssets + VIRTUAL_ASSETS, rounding
        );
    }

    function _assetsToSupplyShares(uint256 assets, uint256 managed, Math.Rounding rounding)
        internal
        view
        returns (uint256)
    {
        return Math.mulDiv(assets, totalSupply() + VIRTUAL_SHARES, managed + VIRTUAL_ASSETS, rounding);
    }

    function _supplySharesToAssets(uint256 shares, uint256 managed, Math.Rounding rounding)
        internal
        view
        returns (uint256)
    {
        return Math.mulDiv(shares, managed + VIRTUAL_ASSETS, totalSupply() + VIRTUAL_SHARES, rounding);
    }

    function _isHealthy(address borrower, uint16 ltvBps) internal view returns (bool) {
        uint256 debt = debtAssetsOf(borrower);
        if (debt == 0) return true;
        return debt <= Math.mulDiv(collateralValueOf(borrower), ltvBps, BPS);
    }

    function _pullExact(IERC20 token, address from, uint256 amount) internal {
        uint256 balanceBefore = token.balanceOf(address(this));
        token.safeTransferFrom(from, address(this), amount);
        if (token.balanceOf(address(this)) - balanceBefore != amount) revert FeeOnTransferUnsupported();
    }

    function _price() internal view returns (uint256 price) {
        uint256 updatedAt;
        (price, updatedAt) = oracle.latestPrice();
        if (price == 0 || updatedAt > block.timestamp || block.timestamp - updatedAt > oracleMaxDelay) {
            revert InvalidOracle();
        }
    }
}
