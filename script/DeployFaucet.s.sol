// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {Faucet} from "../src/Faucet.sol";
import {ERC20} from "solmate/src/tokens/ERC20.sol";
import {SafeTransferLib} from "solmate/src/utils/SafeTransferLib.sol";

/// @title DeployFaucet
/// @notice Deploys the Faucet contract for dispensing test tokens
/// @dev Run: forge script script/DeployFaucet.s.sol --rpc-url $RPC_URL --broadcast -vvvv
contract DeployFaucet is Script {
    using SafeTransferLib for ERC20;

    // Default funding amounts (10,000 tokens each)
    uint256 constant DEFAULT_FUNDING = 10_000 ether;

    function run() external returns (address faucetAddress) {
        // Load environment variables
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        address token0 = vm.envAddress("TOKEN0");
        address token1 = vm.envAddress("TOKEN1");

        // Optional funding amounts (default to 10,000 tokens)
        uint256 fundingAmount0 = vm.envOr("FAUCET_FUNDING_0", DEFAULT_FUNDING);
        uint256 fundingAmount1 = vm.envOr("FAUCET_FUNDING_1", DEFAULT_FUNDING);

        console.log("=== Faucet Deployment ===");
        console.log("Deployer:", deployer);
        console.log("Token0:", token0);
        console.log("Token1:", token1);

        vm.startBroadcast(deployerPrivateKey);

        // Deploy Faucet
        Faucet faucet = new Faucet(token0, token1);
        faucetAddress = address(faucet);
        console.log("");
        console.log("Faucet deployed at:", faucetAddress);

        // Check deployer balances and fund faucet if possible
        ERC20 t0 = ERC20(token0);
        ERC20 t1 = ERC20(token1);
        uint256 balance0 = t0.balanceOf(deployer);
        uint256 balance1 = t1.balanceOf(deployer);

        console.log("");
        console.log("=== Funding Faucet ===");
        console.log("Deployer Token0 balance:", balance0);
        console.log("Deployer Token1 balance:", balance1);
        console.log("Requested funding Token0:", fundingAmount0);
        console.log("Requested funding Token1:", fundingAmount1);

        // Fund with token0 if sufficient balance
        if (balance0 >= fundingAmount0) {
            t0.safeTransfer(faucetAddress, fundingAmount0);
            console.log("Funded faucet with Token0:", fundingAmount0);
        } else if (balance0 > 0) {
            t0.safeTransfer(faucetAddress, balance0);
            console.log("Funded faucet with available Token0:", balance0);
        } else {
            console.log("Warning: No Token0 balance to fund faucet");
        }

        // Fund with token1 if sufficient balance
        if (balance1 >= fundingAmount1) {
            t1.safeTransfer(faucetAddress, fundingAmount1);
            console.log("Funded faucet with Token1:", fundingAmount1);
        } else if (balance1 > 0) {
            t1.safeTransfer(faucetAddress, balance1);
            console.log("Funded faucet with available Token1:", balance1);
        } else {
            console.log("Warning: No Token1 balance to fund faucet");
        }

        vm.stopBroadcast();

        // Output final state
        console.log("");
        console.log("=== Faucet Configuration ===");
        console.log("Drip Amount Token0:", faucet.dripAmount0());
        console.log("Drip Amount Token1:", faucet.dripAmount1());
        console.log("Cooldown Period:", faucet.cooldownPeriod(), "seconds");

        (uint256 faucetBalance0, uint256 faucetBalance1) = faucet.getBalances();
        console.log("");
        console.log("=== Faucet Balances ===");
        console.log("Faucet Token0 balance:", faucetBalance0);
        console.log("Faucet Token1 balance:", faucetBalance1);

        console.log("");
        console.log("=== Add to .env ===");
        console.log("FAUCET=", faucetAddress);
    }
}
