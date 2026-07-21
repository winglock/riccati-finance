// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IERC4626 } from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import { Ownable2Step } from "@openzeppelin/contracts/access/Ownable2Step.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { RiccatiTermMarket } from "./RiccatiTermMarket.sol";

contract RiccatiSeriesFactory is Ownable2Step {
    uint256 public constant MIN_TERM = 7 days;
    uint256 public constant MAX_TERM = 730 days;

    error InvalidAddress();
    error InvalidMaturity();
    error MarketExists();
    error SourceNotAllowed();

    address public feeRecipient;
    uint16 public defaultYieldFeeBps;
    mapping(address yieldSource => bool allowed) public isYieldSourceAllowed;
    mapping(bytes32 key => address market) public marketFor;
    address[] public allMarkets;

    event YieldSourceAllowed(address indexed yieldSource, bool allowed);
    event FeeConfigurationSet(address indexed feeRecipient, uint16 yieldFeeBps);
    event SeriesCreated(
        bytes32 indexed key,
        address indexed yieldSource,
        uint256 indexed maturity,
        address market,
        address principalToken,
        address yieldToken
    );

    constructor(address admin_, address feeRecipient_, uint16 defaultYieldFeeBps_) Ownable(admin_) {
        if (feeRecipient_ == address(0)) revert InvalidAddress();
        if (defaultYieldFeeBps_ > 500) revert RiccatiTermMarket.BadFee();
        feeRecipient = feeRecipient_;
        defaultYieldFeeBps = defaultYieldFeeBps_;
    }

    function setYieldSourceAllowed(address yieldSource, bool allowed) external onlyOwner {
        if (yieldSource == address(0)) revert InvalidAddress();
        isYieldSourceAllowed[yieldSource] = allowed;
        emit YieldSourceAllowed(yieldSource, allowed);
    }

    function setFeeConfiguration(address feeRecipient_, uint16 defaultYieldFeeBps_) external onlyOwner {
        if (feeRecipient_ == address(0)) revert InvalidAddress();
        if (defaultYieldFeeBps_ > 500) revert RiccatiTermMarket.BadFee();
        feeRecipient = feeRecipient_;
        defaultYieldFeeBps = defaultYieldFeeBps_;
        emit FeeConfigurationSet(feeRecipient_, defaultYieldFeeBps_);
    }

    function createSeries(IERC4626 yieldSource, uint256 maturity, string calldata marketLabel)
        external
        returns (RiccatiTermMarket market)
    {
        if (!isYieldSourceAllowed[address(yieldSource)]) revert SourceNotAllowed();
        if (maturity < block.timestamp + MIN_TERM || maturity > block.timestamp + MAX_TERM) {
            revert InvalidMaturity();
        }

        bytes32 key = keccak256(abi.encode(address(yieldSource), maturity));
        if (marketFor[key] != address(0)) revert MarketExists();

        market = new RiccatiTermMarket{ salt: key }(
            yieldSource, maturity, owner(), feeRecipient, defaultYieldFeeBps, marketLabel
        );
        marketFor[key] = address(market);
        allMarkets.push(address(market));
        emit SeriesCreated(
            key,
            address(yieldSource),
            maturity,
            address(market),
            address(market.principalToken()),
            address(market.yieldToken())
        );
    }

    function allMarketsLength() external view returns (uint256) {
        return allMarkets.length;
    }
}
