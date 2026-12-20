// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {VestriaToken} from "./VestriaToken.sol";
import {VestriaAllocationVault} from "./VestriaAllocationVault.sol";

/// @title Vestria Hub Deployer
/// @notice Deploys the canonical token and its allocation vault atomically in one transaction so
///         the genesis supply can never be left at an intermediate address.
/// @dev The deployer keeps no tokens after `deployHub`: it mints to itself, deploys the vault with
///      the operator wallet as owner, transfers the full supply to the vault and verifies the
///      allocation sum. The factory is single-purpose and owner-controlled to avoid look-alike
///      deployments through this instance.
contract VestriaHubDeployer is Ownable2Step {
    using SafeERC20 for IERC20;

    event HubDeployed(address indexed token, address indexed vault, address indexed owner);

    error ZeroAddress();
    error AllocationMismatch(uint256 allocated, uint256 required);
    error FundingMismatch(uint256 vaultBalance, uint256 required);

    constructor(address initialOwner) Ownable(initialOwner) {
        if (initialOwner == address(0)) revert ZeroAddress();
    }

    /// @notice Deploy the canonical Vestria token and its funded allocation vault.
    /// @param configs Allocation buckets; their sum must equal the full 1,000,000,000 VRIA supply.
    function deployHub(VestriaAllocationVault.BucketConfig[] calldata configs)
        external
        onlyOwner
        returns (VestriaToken token, VestriaAllocationVault vault)
    {
        token = new VestriaToken(address(this));
        vault = new VestriaAllocationVault(address(token), owner(), configs);

        uint256 required = token.MAX_SUPPLY();
        uint256 allocated = vault.totalAllocated();
        if (allocated != required) revert AllocationMismatch(allocated, required);

        IERC20(address(token)).safeTransfer(address(vault), required);

        uint256 funded = IERC20(address(token)).balanceOf(address(vault));
        if (funded != required) revert FundingMismatch(funded, required);

        emit HubDeployed(address(token), address(vault), owner());
    }
}
