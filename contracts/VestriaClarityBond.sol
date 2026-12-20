// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IVestriaClarityAnchor} from "./interfaces/IVestriaClarityAnchor.sol";

/// @title Vestria Clarity Bond
/// @notice Staking and attestation-bond contract for Proof-of-Clarity verifiers. Verifiers bond
///         VRIA, may request unbonding with a cooldown, and can be slashed by the operator only
///         from their bonded balance and only up to 50% per call. Rewards are paid exclusively
///         from a separately accounted reward reserve after the monthly epoch has been anchored.
/// @dev Bonded and unbonding tokens are strictly segregated from the reward reserve. The owner
///      can never withdraw bonded/unbonding tokens, but can slash bonds, distribute rewards,
///      withdraw unused rewards and update bounded parameters (see docs/SECURITY.md).
contract VestriaClarityBond is Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant BPS = 10_000;
    uint256 public constant MAX_SLASH_BPS = 5_000;
    uint256 public constant MIN_COOLDOWN = 1 days;
    uint256 public constant MAX_COOLDOWN = 30 days;

    struct Unbonding {
        uint256 amount;
        uint256 unlockAt;
    }

    IERC20 public immutable token;
    IVestriaClarityAnchor public immutable anchor;

    address public treasury;
    uint256 public minBond;
    uint256 public cooldown;

    uint256 public totalBonded;
    uint256 public totalUnbonding;
    uint256 public rewardReserve;

    uint256 public totalRewardsFunded;
    uint256 public totalRewardsDistributed;
    uint256 public totalSlashed;

    mapping(address => uint256) public bonded;
    mapping(address => Unbonding) public unbonding;
    mapping(uint256 => uint256) public epochRewardsPaid;

    event Bonded(address indexed verifier, uint256 amount, uint256 newBond);
    event UnbondRequested(address indexed verifier, uint256 amount, uint256 unlockAt);
    event UnbondWithdrawn(address indexed verifier, uint256 amount);
    event Slashed(address indexed verifier, uint256 amount, bytes32 indexed reasonHash, address indexed receiver);
    event RewardsFunded(address indexed funder, uint256 amount, uint256 newReserve);
    event RewardsSynced(address indexed caller, uint256 amount, uint256 newReserve);
    event RewardsWithdrawn(address indexed to, uint256 amount, uint256 newReserve);
    event RewardDistributed(uint256 indexed epoch, address indexed verifier, uint256 amount);
    event MinBondUpdated(uint256 previousMinBond, uint256 newMinBond);
    event CooldownUpdated(uint256 previousCooldown, uint256 newCooldown);
    event TreasuryUpdated(address indexed previousTreasury, address indexed newTreasury);

    error ZeroAddress();
    error ZeroAmount();
    error InvalidParameter();
    error InsufficientBond(uint256 currentBond, uint256 requested);
    error BelowMinBond(uint256 remainingBond, uint256 requiredMinBond);
    error UnbondingInProgress(address verifier, uint256 unlockAt);
    error NothingToWithdraw();
    error CooldownActive(uint256 unlockAt);
    error InvalidSlash();
    error SlashExceedsBond(uint256 currentBond, uint256 requested);
    error SlashAboveLimit(uint256 requested, uint256 maxSlash);
    error InvalidRewardBatch();
    error EpochNotAnchored(uint256 epoch);
    error NotActiveVerifier(address verifier);
    error InsufficientRewardReserve(uint256 available, uint256 requested);
    error TreasuryNotAllowed(address candidate);

    constructor(
        address token_,
        address anchor_,
        address initialOwner_,
        address treasury_,
        uint256 minBond_,
        uint256 cooldown_
    ) Ownable(initialOwner_) {
        if (token_ == address(0) || anchor_ == address(0) || initialOwner_ == address(0) || treasury_ == address(0)) {
            revert ZeroAddress();
        }
        if (treasury_ == address(this) || treasury_ == token_) revert TreasuryNotAllowed(treasury_);
        if (minBond_ == 0) revert InvalidParameter();
        if (cooldown_ < MIN_COOLDOWN || cooldown_ > MAX_COOLDOWN) revert InvalidParameter();

        token = IERC20(token_);
        anchor = IVestriaClarityAnchor(anchor_);
        treasury = treasury_;
        minBond = minBond_;
        cooldown = cooldown_;
        emit TreasuryUpdated(address(0), treasury_);
        emit MinBondUpdated(0, minBond_);
        emit CooldownUpdated(0, cooldown_);
    }

    // ---------------------------------------------------------------------------------------------
    // Verifier actions
    // ---------------------------------------------------------------------------------------------

    /// @notice Bond VRIA. The caller must have approved this contract for `amount`.
    function bond(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        bonded[msg.sender] += amount;
        totalBonded += amount;
        token.safeTransferFrom(msg.sender, address(this), amount);
        emit Bonded(msg.sender, amount, bonded[msg.sender]);
    }

    /// @notice Request to unbond `amount`. Only one active unbonding request per verifier is allowed.
    /// @dev The remaining bond must be zero or at least `minBond`. Unbonded tokens are withdrawable
    ///      after the cooldown and cannot be slashed while they are in the unbonding queue.
    function requestUnbond(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        Unbonding storage u = unbonding[msg.sender];
        if (u.amount != 0) revert UnbondingInProgress(msg.sender, u.unlockAt);

        uint256 current = bonded[msg.sender];
        if (amount > current) revert InsufficientBond(current, amount);
        uint256 remaining = current - amount;
        if (remaining != 0 && remaining < minBond) revert BelowMinBond(remaining, minBond);

        bonded[msg.sender] = remaining;
        totalBonded -= amount;
        totalUnbonding += amount;
        u.amount = amount;
        u.unlockAt = block.timestamp + cooldown;
        emit UnbondRequested(msg.sender, amount, u.unlockAt);
    }

    /// @notice Withdraw an unbonding request after its cooldown has elapsed.
    function withdrawUnbonded() external nonReentrant {
        Unbonding storage u = unbonding[msg.sender];
        if (u.amount == 0) revert NothingToWithdraw();
        if (block.timestamp < u.unlockAt) revert CooldownActive(u.unlockAt);

        uint256 amount = u.amount;
        delete unbonding[msg.sender];
        totalUnbonding -= amount;
        token.safeTransfer(msg.sender, amount);
        emit UnbondWithdrawn(msg.sender, amount);
    }

    /// @notice True if the account currently meets the minimum bond.
    function isActiveVerifier(address verifier) public view returns (bool) {
        return minBond != 0 && bonded[verifier] >= minBond;
    }

    // ---------------------------------------------------------------------------------------------
    // Operator actions
    // ---------------------------------------------------------------------------------------------

    /// @notice Slash part of a verifier's bonded balance. At most 50% of the current bond per call.
    /// @dev The slashed amount is transferred to the treasury. Unbonding tokens are not slashable.
    function slash(address verifier, uint256 amount, bytes32 reasonHash) external onlyOwner nonReentrant {
        if (verifier == address(0) || amount == 0 || reasonHash == bytes32(0)) revert InvalidSlash();
        uint256 current = bonded[verifier];
        if (amount > current) revert SlashExceedsBond(current, amount);
        uint256 maxSlash = (current * MAX_SLASH_BPS) / BPS;
        if (amount > maxSlash) revert SlashAboveLimit(amount, maxSlash);

        bonded[verifier] = current - amount;
        totalBonded -= amount;
        totalSlashed += amount;
        token.safeTransfer(treasury, amount);
        emit Slashed(verifier, amount, reasonHash, treasury);
    }

    /// @notice Fund the Clarity reward reserve with VRIA. Anyone may fund rewards.
    function fundRewards(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        rewardReserve += amount;
        totalRewardsFunded += amount;
        token.safeTransferFrom(msg.sender, address(this), amount);
        emit RewardsFunded(msg.sender, amount, rewardReserve);
    }

    /// @notice Account for VRIA that was transferred directly to this contract (for example by the
    ///         FeeRouter) as part of the reward reserve. Never touches bonded/unbonding accounting.
    function syncRewards() external returns (uint256 credited) {
        uint256 accounted = totalBonded + totalUnbonding + rewardReserve;
        uint256 balance = token.balanceOf(address(this));
        if (balance > accounted) {
            credited = balance - accounted;
            rewardReserve += credited;
            totalRewardsFunded += credited;
            emit RewardsSynced(msg.sender, credited, rewardReserve);
        }
    }

    /// @notice Withdraw unused reward-reserve tokens. Can never touch bonds or unbonding tokens.
    function withdrawUnusedRewards(address to, uint256 amount) external onlyOwner nonReentrant {
        if (to == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (amount > rewardReserve) revert InsufficientRewardReserve(rewardReserve, amount);
        rewardReserve -= amount;
        token.safeTransfer(to, amount);
        emit RewardsWithdrawn(to, amount, rewardReserve);
    }

    /// @notice Pay rewards for an anchored epoch to active verifiers from the reward reserve.
    /// @dev The owner decides the recipients and amounts; the pool can never be overdrawn and only
    ///      verifiers meeting `minBond` can receive epoch rewards.
    function distributeRewards(uint256 epoch, address[] calldata verifiers, uint256[] calldata amounts)
        external
        onlyOwner
        nonReentrant
    {
        if (verifiers.length == 0 || verifiers.length != amounts.length) revert InvalidRewardBatch();
        if (!anchor.hasEpoch(epoch)) revert EpochNotAnchored(epoch);

        uint256 total;
        for (uint256 i; i < verifiers.length; ++i) {
            if (verifiers[i] == address(0) || amounts[i] == 0) revert InvalidRewardBatch();
            if (!isActiveVerifier(verifiers[i])) revert NotActiveVerifier(verifiers[i]);
            total += amounts[i];
        }
        if (total > rewardReserve) revert InsufficientRewardReserve(rewardReserve, total);

        rewardReserve -= total;
        totalRewardsDistributed += total;
        epochRewardsPaid[epoch] += total;

        for (uint256 i; i < verifiers.length; ++i) {
            token.safeTransfer(verifiers[i], amounts[i]);
            emit RewardDistributed(epoch, verifiers[i], amounts[i]);
        }
    }

    /// @notice Update the minimum bond for active verifiers. Existing bonds are never pulled.
    function setMinBond(uint256 newMinBond) external onlyOwner {
        if (newMinBond == 0) revert InvalidParameter();
        uint256 previous = minBond;
        minBond = newMinBond;
        emit MinBondUpdated(previous, newMinBond);
    }

    /// @notice Update the unbonding cooldown within [1 day, 30 days]. Existing requests keep their
    ///         original unlock timestamp.
    function setCooldown(uint256 newCooldown) external onlyOwner {
        if (newCooldown < MIN_COOLDOWN || newCooldown > MAX_COOLDOWN) revert InvalidParameter();
        uint256 previous = cooldown;
        cooldown = newCooldown;
        emit CooldownUpdated(previous, newCooldown);
    }

    /// @notice Update the address that receives slashed tokens.
    function setTreasury(address newTreasury) external onlyOwner {
        if (newTreasury == address(0)) revert ZeroAddress();
        if (newTreasury == address(this) || newTreasury == address(token)) revert TreasuryNotAllowed(newTreasury);
        address previous = treasury;
        treasury = newTreasury;
        emit TreasuryUpdated(previous, newTreasury);
    }

    /// @notice Unaccounted token balance (excess over bonds, unbonding and reward reserve).
    function surplus() external view returns (uint256) {
        uint256 accounted = totalBonded + totalUnbonding + rewardReserve;
        uint256 balance = token.balanceOf(address(this));
        return balance > accounted ? balance - accounted : 0;
    }
}
