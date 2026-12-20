// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";

/// @title Vestria (VRIA) — canonical hub token
/// @notice Fixed-supply ERC-20 on Ethereum mainnet with EIP-2612 permit.
/// @dev There is deliberately no owner, no mint function after construction, no burn function,
///      no pause, no blacklist and no upgrade path. The complete supply is minted once in the
///      constructor. Cross-chain movement uses the canonical token as a lock-and-mint hub.
contract VestriaToken is ERC20, ERC20Permit {
    /// @notice Maximum and total supply: 1,000,000,000 VRIA with 18 decimals.
    uint256 public constant MAX_SUPPLY = 1_000_000_000e18;

    /// @notice Address that receives the genesis supply (in the official flow, the HubDeployer).
    address public immutable genesisReceiver;

    event GenesisAllocation(address indexed receiver, uint256 amount);

    error InvalidGenesisReceiver();

    constructor(address genesisReceiver_) ERC20("Vestria", "VRIA") ERC20Permit("Vestria") {
        if (genesisReceiver_ == address(0)) revert InvalidGenesisReceiver();
        genesisReceiver = genesisReceiver_;
        _mint(genesisReceiver_, MAX_SUPPLY);
        emit GenesisAllocation(genesisReceiver_, MAX_SUPPLY);
    }
}
