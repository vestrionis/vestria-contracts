# Vestria (VRIA) Smart Contracts

## Available in Bitget Wallet

Vestrionis is listed in the **Bitget Wallet DApp Store** (listing ID 39048). Open the live dApp with your own wallet via the quick-open page: https://vestrionis.io/wallets.html

This is an organic DApp Store listing, not a partnership, sponsorship or endorsement by Bitget Wallet.

Vestria (VRIA) is the utility token for **Proof of Clarity** on **BNB Smart Chain (BSC)**. This repository contains the Solidity source code of the six Vestria launch contracts deployed on BNB Smart Chain mainnet.

**Vestrionis platform:** https://vestrionis.io/ — on-chain capital platform with Reserve, Vector and Stake strategies, the live Vestria Liquidity Vault and public automated security reviews: https://vestrionis.io/audits.html

## Technology Stack

- **Blockchain**: BNB Smart Chain (BSC), EVM-compatible, Chain ID 56
- **Smart Contracts**: Solidity 0.8.24, OpenZeppelin Contracts 5.x
- **Development**: Hardhat, ethers v6
- **Verification**: Source Code Verified (Exact Match) on BscScan and exact match on Sourcify

## Supported Networks

- **BNB Smart Chain Mainnet** (Chain ID: 56)

## Contract Addresses

| Contract | BNB Smart Chain Mainnet (Chain ID 56) |
|----------|----------------------------------------|
| VestriaToken (VRIA) | `0x2AbE412185365e04BA3998C894Fc616Ee58E8b89` |
| VestriaAllocationVault | `0xC638c7C96b1126DA8bE51D2Aec4747c79CBD7Aa8` |
| VestriaHubDeployer | `0x576B3f8007AfD32BfD9a11557F11DA13D05c700e` |
| VestriaClarityAnchor | `0x68cB945aD2B39eD585dc49A61ff5dAb8b4092A7F` |
| VestriaClarityBond | `0x0d4202EF01A913C29Ad3C2A513580245a29992de` |
| VestriaFeeRouter | `0xE11a15B3cB705ddE484b0aee63ff8bA97Be860B8` |

- Deployment record: `deployments/bnb-mainnet.json`
- Primary market: PancakeSwap V3 VRIA/USDC (0.25% fee) pool `0xb4A73eaA187AEd27BeA4ac399b268618C3cB32C7`

## Features

- **Fixed supply**: 1,000,000,000 VRIA (18 decimals), minted once at deployment; no mint function.
- **Owner-less token contract**: ownership is renounced; no owner, no mint, no pause switch, no blacklist and no upgrade path.
- **BEP-20 / ERC-20 with EIP-2612 permit**.
- **Allocation Vault**: holds 980,000,000 VRIA with on-chain allocation rules.
- **Clarity Anchor, Clarity Bond, Fee Router and Hub Deployer**: the on-chain infrastructure for Proof of Clarity and the six-band VRIA demand ladder.
- **Static demand ladder**: 19,000,000 VRIA allocated across six bands (L1 2M, L2 3M, L3 3.5M, L4 4M, L5 3.5M, L6 3M).

## Repository Structure

```
contracts/
  VestriaToken.sol
  VestriaAllocationVault.sol
  VestriaClarityAnchor.sol
  VestriaClarityBond.sol
  VestriaFeeRouter.sol
  VestriaHubDeployer.sol
  interfaces/
    IVestriaClarityAnchor.sol
deployments/
  bnb-mainnet.json
hardhat.config.cjs
package.json
.env.example
```

## Quick Start

```bash
npm install
npx hardhat compile
```

Configure `BSC_RPC_URL` in `.env` (see `.env.example`) to use the BNB Smart Chain mainnet network.

## Links

- Website: https://vestrionis.io/
- Whitepaper: https://vestrionis.io/vestria-whitepaper.pdf
- About: https://vestrionis.io/about.html
- Token explorer: https://bscscan.com/token/0x2AbE412185365e04BA3998C894Fc616Ee58E8b89
- Press kit: https://vestrionis.io/press/
- dApp: https://vestrionis.io/wallets.html (open in your wallet)
