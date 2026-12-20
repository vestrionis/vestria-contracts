// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice Minimal interface used by the Clarity Bond to verify that a monthly epoch was anchored.
interface IVestriaClarityAnchor {
    function hasEpoch(uint256 epoch) external view returns (bool);
}
