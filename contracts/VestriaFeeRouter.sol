// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title Vestria Fee Router
/// @notice Processes voluntary VRIA payments for Flow Credits and Clarity Stamps and splits each
///         payment trustlessly between a permanent burn sink, the treasury and the Clarity reward
///         pool. No funds are retained by the router and no function can move user tokens without
///         an ERC-20 allowance.
/// @dev Default split: 40% burn sink, 40% treasury, 20% Clarity rewards. The operator can adjust
///      the split within a hard 50% burn cap; the split always has to sum to 10,000 bps.
contract VestriaFeeRouter is Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant MAX_BPS = 10_000;
    uint256 public constant MAX_BURN_BPS = 5_000;

    /// @notice Permanently inaccessible address used as the burn sink.
    address public constant BURN_SINK = 0x000000000000000000000000000000000000dEaD;

    IERC20 public immutable token;
    address public treasury;
    address public rewardsPool;

    uint16 public burnBps;
    uint16 public treasuryBps;
    uint16 public rewardsBps;

    uint256 public totalProcessed;
    mapping(bytes32 => uint256) public totalByProduct;

    event PaymentProcessed(
        address indexed payer,
        bytes32 indexed productId,
        uint256 amount,
        uint256 burnAmount,
        uint256 treasuryAmount,
        uint256 rewardsAmount
    );
    event SplitUpdated(uint16 burnBps, uint16 treasuryBps, uint16 rewardsBps);
    event RecipientsUpdated(address indexed treasury, address indexed rewardsPool);

    error ZeroAddress();
    error ZeroAmount();
    error InvalidRecipient(address recipient);
    error InvalidSplit();
    error BurnSplitTooHigh(uint256 burnBps, uint256 maxBurnBps);

    constructor(address token_, address initialOwner_, address treasury_, address rewardsPool_) Ownable(initialOwner_) {
        if (token_ == address(0) || initialOwner_ == address(0) || treasury_ == address(0) || rewardsPool_ == address(0)) {
            revert ZeroAddress();
        }
        if (treasury_ == address(this)) revert InvalidRecipient(treasury_);
        if (rewardsPool_ == address(this)) revert InvalidRecipient(rewardsPool_);
        token = IERC20(token_);
        treasury = treasury_;
        rewardsPool = rewardsPool_;
        burnBps = 4_000;
        treasuryBps = 4_000;
        rewardsBps = 2_000;
        emit SplitUpdated(burnBps, treasuryBps, rewardsBps);
        emit RecipientsUpdated(treasury_, rewardsPool_);
    }

    /// @notice Split `amount` into burn, treasury and rewards parts. Dust stays in rewards.
    function quote(uint256 amount) public view returns (uint256 burnAmount, uint256 treasuryAmount, uint256 rewardsAmount) {
        burnAmount = (amount * burnBps) / MAX_BPS;
        treasuryAmount = (amount * treasuryBps) / MAX_BPS;
        rewardsAmount = amount - burnAmount - treasuryAmount;
    }

    /// @notice Pay for a product (Flow Credits, Clarity Stamp, etc.) in VRIA.
    /// @dev The caller must have approved this contract for at least `amount`.
    function pay(bytes32 productId, uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();

        (uint256 burnAmount, uint256 treasuryAmount, uint256 rewardsAmount) = quote(amount);

        totalProcessed += amount;
        totalByProduct[productId] += amount;
        token.safeTransferFrom(msg.sender, address(this), amount);

        if (burnAmount != 0) token.safeTransfer(BURN_SINK, burnAmount);
        if (treasuryAmount != 0) token.safeTransfer(treasury, treasuryAmount);
        if (rewardsAmount != 0) token.safeTransfer(rewardsPool, rewardsAmount);

        emit PaymentProcessed(msg.sender, productId, amount, burnAmount, treasuryAmount, rewardsAmount);
    }

    /// @notice Update the fee split. Must sum to 10,000 bps and burn cannot exceed 50%.
    function setSplit(uint16 burnBps_, uint16 treasuryBps_, uint16 rewardsBps_) external onlyOwner {
        if (uint256(burnBps_) + uint256(treasuryBps_) + uint256(rewardsBps_) != MAX_BPS) revert InvalidSplit();
        if (burnBps_ > MAX_BURN_BPS) revert BurnSplitTooHigh(burnBps_, MAX_BURN_BPS);
        burnBps = burnBps_;
        treasuryBps = treasuryBps_;
        rewardsBps = rewardsBps_;
        emit SplitUpdated(burnBps_, treasuryBps_, rewardsBps_);
    }

    /// @notice Update treasury and Clarity reward pool addresses.
    function setRecipients(address treasury_, address rewardsPool_) external onlyOwner {
        if (treasury_ == address(0) || rewardsPool_ == address(0)) revert ZeroAddress();
        if (treasury_ == address(this)) revert InvalidRecipient(treasury_);
        if (rewardsPool_ == address(this)) revert InvalidRecipient(rewardsPool_);
        treasury = treasury_;
        rewardsPool = rewardsPool_;
        emit RecipientsUpdated(treasury_, rewardsPool_);
    }
}
