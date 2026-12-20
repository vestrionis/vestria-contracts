// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {IVestriaClarityAnchor} from "./interfaces/IVestriaClarityAnchor.sol";

/// @title Vestria Clarity Anchor
/// @notice Append-only on-chain registry of monthly Proof-of-Clarity epochs. Each epoch can be
///         anchored exactly once by the authorised publisher and can never be modified afterwards.
/// @dev Epoch identifiers follow YYYYMM (for example 202612) and must increase strictly. The
///      publisher is an operational role configured by the owner wallet and can be rotated.
contract VestriaClarityAnchor is Ownable2Step, IVestriaClarityAnchor {
    struct Anchor {
        bytes32 reportRoot;
        bytes32 attestationRoot;
        bytes32 feedDigest;
        uint64 anchoredAt;
    }

    address public publisher;
    uint256 public latestEpoch;
    uint256 public anchorCount;

    mapping(uint256 => Anchor) private _anchors;

    event PublisherUpdated(address indexed previousPublisher, address indexed newPublisher);
    event EpochAnchored(
        uint256 indexed epoch,
        address indexed publisher,
        bytes32 reportRoot,
        bytes32 attestationRoot,
        bytes32 feedDigest,
        uint64 anchoredAt
    );

    error ZeroAddress();
    error CallerNotPublisher(address caller);
    error InvalidAnchor();
    error EpochNotIncreasing(uint256 epoch, uint256 latestEpoch);

    constructor(address initialOwner, address initialPublisher) Ownable(initialOwner) {
        if (initialOwner == address(0) || initialPublisher == address(0)) revert ZeroAddress();
        publisher = initialPublisher;
        emit PublisherUpdated(address(0), initialPublisher);
    }

    /// @notice Rotate the publisher. Only the owner wallet can call this.
    function setPublisher(address newPublisher) external onlyOwner {
        if (newPublisher == address(0)) revert ZeroAddress();
        address previousPublisher = publisher;
        publisher = newPublisher;
        emit PublisherUpdated(previousPublisher, newPublisher);
    }

    /// @notice Anchor a new monthly epoch. publisher-only, append-only, strictly increasing epochs.
    function anchorEpoch(uint256 epoch, bytes32 reportRoot, bytes32 attestationRoot, bytes32 feedDigest) external {
        if (msg.sender != publisher) revert CallerNotPublisher(msg.sender);
        if (epoch == 0 || reportRoot == bytes32(0) || attestationRoot == bytes32(0) || feedDigest == bytes32(0)) {
            revert InvalidAnchor();
        }
        // Strictly increasing epochs make every anchor unique; there is no update or delete path.
        if (epoch <= latestEpoch) revert EpochNotIncreasing(epoch, latestEpoch);

        uint64 anchoredAt = uint64(block.timestamp);
        _anchors[epoch] = Anchor({
            reportRoot: reportRoot,
            attestationRoot: attestationRoot,
            feedDigest: feedDigest,
            anchoredAt: anchoredAt
        });
        latestEpoch = epoch;
        anchorCount += 1;
        emit EpochAnchored(epoch, msg.sender, reportRoot, attestationRoot, feedDigest, anchoredAt);
    }

    /// @notice True if `epoch` has been anchored.
    function hasEpoch(uint256 epoch) external view override returns (bool) {
        return _anchors[epoch].anchoredAt != 0;
    }

    /// @notice Anchor data for `epoch`; zero values if the epoch has not been anchored.
    function anchorOf(uint256 epoch) external view returns (Anchor memory) {
        return _anchors[epoch];
    }
}
