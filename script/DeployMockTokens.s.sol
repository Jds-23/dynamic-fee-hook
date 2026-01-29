// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";

/// @title DeployMockTokens
/// @notice Deploys mock ERC20 tokens for testing on local or testnet
/// @dev Run: forge script script/DeployMockTokens.s.sol --rpc-url $RPC_URL --broadcast
contract DeployMockTokens is Script {
    // Initial mint amount per token
    uint256 constant INITIAL_SUPPLY = 1_000_000 ether;

    function run() external returns (address token0, address token1) {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("Deployer:", deployer);
        console.log("Initial supply per token:", INITIAL_SUPPLY);

        vm.startBroadcast(deployerPrivateKey);

        // Deploy Mock USDC
        MockERC20 mockUSDC = new MockERC20("Mock USDC", "mUSDC", 18);
        mockUSDC.mint(deployer, INITIAL_SUPPLY);
        console.log("Mock USDC deployed at:", address(mockUSDC));

        // Deploy Mock USDT
        MockERC20 mockUSDT = new MockERC20("Mock USDT", "mUSDT", 18);
        mockUSDT.mint(deployer, INITIAL_SUPPLY);
        console.log("Mock USDT deployed at:", address(mockUSDT));

        vm.stopBroadcast();

        // Sort tokens by address (required for Uniswap V4)
        if (address(mockUSDC) < address(mockUSDT)) {
            token0 = address(mockUSDC);
            token1 = address(mockUSDT);
        } else {
            token0 = address(mockUSDT);
            token1 = address(mockUSDC);
        }

        console.log("");
        console.log("=== Token Addresses (sorted) ===");
        console.log("TOKEN0:", token0);
        console.log("TOKEN1:", token1);
        console.log("");
        console.log("Add these to your .env file:");
        console.log("TOKEN0=", token0);
        console.log("TOKEN1=", token1);
    }
}
