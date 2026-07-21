// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { EIP712 } from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import { SignatureChecker } from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";
import { Ownable2Step } from "@openzeppelin/contracts/access/Ownable2Step.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { Math } from "@openzeppelin/contracts/utils/math/Math.sol";

/// @notice Capital-free signed-order settlement for PT, YT and supported accounting assets.
contract RiccatiRFQSettlement is EIP712, Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    struct Order {
        address maker;
        address taker;
        address sellToken;
        address buyToken;
        uint256 sellAmount;
        uint256 buyAmount;
        uint16 maxFeeBps;
        uint256 expiry;
        uint256 nonce;
    }

    bytes32 public constant ORDER_TYPEHASH = keccak256(
        "Order(address maker,address taker,address sellToken,address buyToken,uint256 sellAmount,uint256 buyAmount,uint16 maxFeeBps,uint256 expiry,uint256 nonce)"
    );
    uint256 public constant BPS = 10_000;
    uint256 public constant MAX_FEE_BPS = 100;

    error BadFee();
    error DeadlineExpired();
    error FeeOnTransferUnsupported();
    error GuardianCannotUnpause();
    error InvalidAddress();
    error InvalidOrder();
    error InvalidSignature();
    error NotAuthorized();
    error OrderUnavailable();
    error Paused();

    address public feeRecipient;
    address public guardian;
    uint16 public feeBps;
    bool public paused;
    mapping(bytes32 digest => bool unavailable) public isUnavailable;
    mapping(address maker => mapping(uint256 nonce => bool used)) public isNonceUsed;

    event OrderFilled(
        bytes32 indexed digest,
        address indexed maker,
        address indexed taker,
        address sellToken,
        address buyToken,
        uint256 sellAmount,
        uint256 buyAmount,
        uint256 fee
    );
    event OrderCancelled(bytes32 indexed digest, address indexed maker);
    event FeeConfigurationSet(address indexed recipient, uint16 feeBps);
    event PauseSet(bool paused);
    event GuardianSet(address indexed guardian);

    constructor(address admin_, address feeRecipient_, uint16 feeBps_)
        EIP712("Riccati RFQ", "1")
        Ownable(admin_)
    {
        guardian = admin_;
        _setFeeConfiguration(feeRecipient_, feeBps_);
        emit GuardianSet(admin_);
    }

    function fill(Order calldata order, bytes calldata signature)
        external
        nonReentrant
        returns (bytes32 digest)
    {
        if (paused) revert Paused();
        if (block.timestamp > order.expiry) revert DeadlineExpired();
        if (
            order.maker == address(0) || order.sellToken == address(0) || order.buyToken == address(0)
                || order.sellToken == order.buyToken || order.sellAmount == 0 || order.buyAmount == 0
                || order.maxFeeBps > MAX_FEE_BPS || feeBps > order.maxFeeBps
                || (order.taker != address(0) && order.taker != msg.sender)
        ) revert InvalidOrder();

        digest = hashOrder(order);
        if (isUnavailable[digest] || isNonceUsed[order.maker][order.nonce]) revert OrderUnavailable();
        if (!SignatureChecker.isValidSignatureNow(order.maker, digest, signature)) revert InvalidSignature();
        isUnavailable[digest] = true;
        isNonceUsed[order.maker][order.nonce] = true;

        uint256 fee = Math.mulDiv(order.buyAmount, feeBps, BPS);
        _transferFromExact(IERC20(order.buyToken), msg.sender, order.maker, order.buyAmount - fee);
        if (fee != 0) _transferFromExact(IERC20(order.buyToken), msg.sender, feeRecipient, fee);
        _transferFromExact(IERC20(order.sellToken), order.maker, msg.sender, order.sellAmount);

        emit OrderFilled(
            digest,
            order.maker,
            msg.sender,
            order.sellToken,
            order.buyToken,
            order.sellAmount,
            order.buyAmount,
            fee
        );
    }

    function cancel(Order calldata order) external returns (bytes32 digest) {
        if (msg.sender != order.maker) revert InvalidOrder();
        digest = hashOrder(order);
        if (isUnavailable[digest] || isNonceUsed[order.maker][order.nonce]) revert OrderUnavailable();
        isUnavailable[digest] = true;
        isNonceUsed[order.maker][order.nonce] = true;
        emit OrderCancelled(digest, msg.sender);
    }

    function hashOrder(Order calldata order) public view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(
                ORDER_TYPEHASH,
                order.maker,
                order.taker,
                order.sellToken,
                order.buyToken,
                order.sellAmount,
                order.buyAmount,
                order.maxFeeBps,
                order.expiry,
                order.nonce
            )
        );
        return _hashTypedDataV4(structHash);
    }

    function setFeeConfiguration(address feeRecipient_, uint16 feeBps_) external onlyOwner {
        _setFeeConfiguration(feeRecipient_, feeBps_);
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

    function _setFeeConfiguration(address feeRecipient_, uint16 feeBps_) internal {
        if (feeRecipient_ == address(0)) revert InvalidAddress();
        if (feeBps_ > MAX_FEE_BPS) revert BadFee();
        feeRecipient = feeRecipient_;
        feeBps = feeBps_;
        emit FeeConfigurationSet(feeRecipient_, feeBps_);
    }

    function _transferFromExact(IERC20 token, address from, address to, uint256 amount) internal {
        if (amount == 0 || from == to) return;
        uint256 balanceBefore = token.balanceOf(to);
        token.safeTransferFrom(from, to, amount);
        if (token.balanceOf(to) - balanceBefore != amount) revert FeeOnTransferUnsupported();
    }
}
