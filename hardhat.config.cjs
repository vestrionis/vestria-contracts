require("@nomicfoundation/hardhat-ethers");

const networks = {
  hardhat: { chainId: 31337 },
};

if (process.env.BSC_RPC_URL) {
  networks.bsc = { url: process.env.BSC_RPC_URL, chainId: 56, accounts: process.env.DEPLOYER_PRIVATE_KEY ? [process.env.DEPLOYER_PRIVATE_KEY] : "remote" };
}
if (process.env.BSC_TESTNET_RPC_URL) {
  networks.bscTestnet = { url: process.env.BSC_TESTNET_RPC_URL, chainId: 97, accounts: process.env.DEPLOYER_PRIVATE_KEY ? [process.env.DEPLOYER_PRIVATE_KEY] : "remote" };
}

module.exports = {
  solidity: {
    version: "0.8.24",
    settings: {
      evmVersion: "cancun",
      optimizer: { enabled: true, runs: 200 },
      metadata: { bytecodeHash: "ipfs" },
    },
  },
  paths: { sources: "./contracts" },
  networks,
};
