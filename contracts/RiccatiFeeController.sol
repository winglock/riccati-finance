// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { Ownable2Step } from "@openzeppelin/contracts/access/Ownable2Step.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";

interface IRiccatiRevenueShare {
    function loanAsset() external view returns (address);
    function redeem(uint256 shares, address receiver, address account) external returns (uint256 assets);
}

interface IRiccatiSafetyReserve {
    function asset() external view returns (address);
}

/// @notice Receives only realized protocol revenue and splits it across safety, operations and security.
contract RiccatiFeeController is Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant BPS = 10_000;

    error BadShares();
    error InvalidAddress();
    error InvalidSafetyReserve();

    address public immutable accountingAsset;
    address public safetyReserve;
    address public treasury;
    address public securityFund;
    uint16 public safetyShareBps;
    uint16 public treasuryShareBps;
    uint16 public securityShareBps;

    event RevenueDistributed(
        address indexed token,
        uint256 total,
        uint256 safetyAmount,
        uint256 treasuryAmount,
        uint256 securityAmount
    );
    event NonAccountingRevenueRouted(
        address indexed token, address indexed conversionTreasury, uint256 amount
    );
    event ConfigurationSet(
        address indexed safetyReserve,
        address indexed treasury,
        address indexed securityFund,
        uint16 safetyShareBps,
        uint16 treasuryShareBps,
        uint16 securityShareBps
    );

    constructor(address admin_, address safetyReserve_, address treasury_, address securityFund_)
        Ownable(admin_)
    {
        accountingAsset = _readSafetyAsset(safetyReserve_);
        _setConfiguration(safetyReserve_, treasury_, securityFund_, 5_000, 3_000, 2_000);
    }

    function setConfiguration(
        address safetyReserve_,
        address treasury_,
        address securityFund_,
        uint16 safetyShareBps_,
        uint16 treasuryShareBps_,
        uint16 securityShareBps_
    ) external onlyOwner {
        _setConfiguration(
            safetyReserve_, treasury_, securityFund_, safetyShareBps_, treasuryShareBps_, securityShareBps_
        );
    }

    function distribute(IERC20 token) external nonReentrant returns (uint256 total) {
        return _distribute(token);
    }

    /// @notice Converts interest-fee shares to cash when a lending market has enough liquidity.
    function realizeLendingShares(IRiccatiRevenueShare market, uint256 shares)
        external
        nonReentrant
        returns (uint256 assets)
    {
        assets = market.redeem(shares, address(this), address(this));
        _distribute(IERC20(market.loanAsset()));
    }

    function _distribute(IERC20 token) internal returns (uint256 total) {
        total = token.balanceOf(address(this));
        if (total == 0) return 0;

        // The safety module is an ERC-4626 vault for one accounting asset only. Foreign-token
        // revenue goes to the treasury for conversion, then returns here as accountingAsset so
        // the configured safety/treasury/security split is applied without stranding tokens.
        if (address(token) != accountingAsset) {
            token.safeTransfer(treasury, total);
            emit NonAccountingRevenueRouted(address(token), treasury, total);
            emit RevenueDistributed(address(token), total, 0, total, 0);
            return total;
        }

        uint256 safetyAmount = Math.mulDiv(total, safetyShareBps, BPS);
        uint256 treasuryAmount = Math.mulDiv(total, treasuryShareBps, BPS);
        uint256 securityAmount = total - safetyAmount - treasuryAmount;

        if (safetyAmount != 0) token.safeTransfer(safetyReserve, safetyAmount);
        if (treasuryAmount != 0) token.safeTransfer(treasury, treasuryAmount);
        if (securityAmount != 0) token.safeTransfer(securityFund, securityAmount);

        emit RevenueDistributed(address(token), total, safetyAmount, treasuryAmount, securityAmount);
    }

    function _setConfiguration(
        address safetyReserve_,
        address treasury_,
        address securityFund_,
        uint16 safetyShareBps_,
        uint16 treasuryShareBps_,
        uint16 securityShareBps_
    ) internal {
        if (safetyReserve_ == address(0) || treasury_ == address(0) || securityFund_ == address(0)) {
            revert InvalidAddress();
        }
        if (_readSafetyAsset(safetyReserve_) != accountingAsset) revert InvalidSafetyReserve();
        if (uint256(safetyShareBps_) + treasuryShareBps_ + securityShareBps_ != BPS) {
            revert BadShares();
        }

        safetyReserve = safetyReserve_;
        treasury = treasury_;
        securityFund = securityFund_;
        safetyShareBps = safetyShareBps_;
        treasuryShareBps = treasuryShareBps_;
        securityShareBps = securityShareBps_;
        emit ConfigurationSet(
            safetyReserve_, treasury_, securityFund_, safetyShareBps_, treasuryShareBps_, securityShareBps_
        );
    }

    function _readSafetyAsset(address reserve) internal view returns (address reserveAsset) {
        if (reserve == address(0) || reserve.code.length == 0) revert InvalidSafetyReserve();
        try IRiccatiSafetyReserve(reserve).asset() returns (address asset_) {
            if (asset_ == address(0)) revert InvalidSafetyReserve();
            reserveAsset = asset_;
        } catch {
            revert InvalidSafetyReserve();
        }
    }
}
