// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title Vestria Allocation Vault
/// @notice Holds the complete genesis supply and releases tokens only according to immutable
///         category schedules. The operator wallet decides who receives vested tokens and when,
///         but cannot accelerate a schedule, change an allocation, or withdraw arbitrary tokens.
/// @dev No multisig and no timelock are used by design. The vesting schedule is enforced in code
///      and therefore limits the impact of a compromised owner key to already-vested amounts.
contract VestriaAllocationVault is Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    struct BucketConfig {
        bytes32 id;
        string name;
        uint256 allocation;
        uint256 initialUnlock;
        uint256 cliffDuration;
        uint256 vestingDuration;
    }

    struct Bucket {
        string name;
        uint256 allocation;
        uint256 initialUnlock;
        uint256 cliffDuration;
        uint256 vestingDuration;
        uint256 released;
    }

    IERC20 public immutable token;
    uint256 public immutable start;
    uint256 public immutable totalAllocated;

    bytes32[] private _bucketIds;
    mapping(bytes32 => Bucket) private _buckets;
    mapping(bytes32 => bool) private _known;

    uint256 public totalReleased;

    event AllocationReleased(
        bytes32 indexed bucketId,
        address indexed beneficiary,
        uint256 amount,
        uint256 bucketReleasedTotal
    );

    error ZeroAddress();
    error EmptyAllocation();
    error InvalidBucket(bytes32 id);
    error DuplicateBucket(bytes32 id);
    error InvalidSchedule(bytes32 id);
    error UnknownBucket(bytes32 id);
    error InvalidRelease(uint256 requested, uint256 available);
    error AllocationSumOverflow();

    constructor(address token_, address initialOwner_, BucketConfig[] memory configs_) Ownable(initialOwner_) {
        if (token_ == address(0) || initialOwner_ == address(0)) revert ZeroAddress();
        token = IERC20(token_);
        start = block.timestamp;
        if (configs_.length == 0) revert EmptyAllocation();

        uint256 sum;
        for (uint256 i; i < configs_.length; ++i) {
            BucketConfig memory c = configs_[i];
            if (c.id == bytes32(0) || c.allocation == 0) revert InvalidBucket(c.id);
            if (_known[c.id]) revert DuplicateBucket(c.id);
            if (
                c.initialUnlock > c.allocation || c.vestingDuration < c.cliffDuration
                    || (c.allocation > c.initialUnlock && c.vestingDuration == c.cliffDuration)
            ) revert InvalidSchedule(c.id);

            unchecked {
                if (sum + c.allocation < sum) revert AllocationSumOverflow();
            }
            sum += c.allocation;

            _known[c.id] = true;
            _bucketIds.push(c.id);
            _buckets[c.id] = Bucket({
                name: c.name,
                allocation: c.allocation,
                initialUnlock: c.initialUnlock,
                cliffDuration: c.cliffDuration,
                vestingDuration: c.vestingDuration,
                released: 0
            });
        }
        totalAllocated = sum;
    }

    /// @notice Number of allocation categories.
    function bucketCount() external view returns (uint256) {
        return _bucketIds.length;
    }

    /// @notice All allocation category IDs in constructor order.
    function bucketIds() external view returns (bytes32[] memory) {
        return _bucketIds;
    }

    /// @notice True if `id` is a configured category.
    function exists(bytes32 id) external view returns (bool) {
        return _known[id];
    }

    /// @notice Full bucket state including the amount already released.
    function bucket(bytes32 id) external view returns (Bucket memory) {
        if (!_known[id]) revert UnknownBucket(id);
        return _buckets[id];
    }

    /// @notice Timestamp at which the linear part of a category begins.
    function cliffEnd(bytes32 id) external view returns (uint256) {
        if (!_known[id]) revert UnknownBucket(id);
        return start + _buckets[id].cliffDuration;
    }

    /// @notice Timestamp at which a category is fully vested.
    function vestingEnd(bytes32 id) external view returns (uint256) {
        if (!_known[id]) revert UnknownBucket(id);
        return start + _buckets[id].vestingDuration;
    }

    /// @notice Total amount vested for a category at the current timestamp.
    function vested(bytes32 id) external view returns (uint256) {
        return vestedAt(id, block.timestamp);
    }

    /// @notice Total amount vested for a category at an arbitrary timestamp.
    function vestedAt(bytes32 id, uint256 timestamp) public view returns (uint256) {
        if (!_known[id]) revert UnknownBucket(id);
        Bucket storage b = _buckets[id];
        if (timestamp <= start) return b.initialUnlock;
        uint256 cliffEnd_ = start + b.cliffDuration;
        if (timestamp < cliffEnd_) return b.initialUnlock;
        uint256 vestingEnd_ = start + b.vestingDuration;
        if (timestamp >= vestingEnd_) return b.allocation;
        return b.initialUnlock
            + ((b.allocation - b.initialUnlock) * (timestamp - cliffEnd_)) / (vestingEnd_ - cliffEnd_);
    }

    /// @notice Amount currently releasable for a category.
    function releasable(bytes32 id) public view returns (uint256) {
        if (!_known[id]) revert UnknownBucket(id);
        uint256 vested_ = vestedAt(id, block.timestamp);
        uint256 released_ = _buckets[id].released;
        return vested_ > released_ ? vested_ - released_ : 0;
    }

    /// @notice Release vested tokens of one category to a beneficiary. Owner-only.
    /// @dev Beneficiary is chosen by the operator; the schedule cannot be bypassed.
    function release(bytes32 id, address beneficiary, uint256 amount) external onlyOwner nonReentrant {
        if (beneficiary == address(0)) revert ZeroAddress();
        if (!_known[id]) revert UnknownBucket(id);
        if (amount == 0) revert InvalidRelease(amount, 0);

        Bucket storage b = _buckets[id];
        uint256 available = vestedAt(id, block.timestamp) - b.released;
        if (amount > available) revert InvalidRelease(amount, available);

        b.released += amount;
        totalReleased += amount;
        token.safeTransfer(beneficiary, amount);
        emit AllocationReleased(id, beneficiary, amount, b.released);
    }
}
