// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {console} from "forge-std/Script.sol";
import {BaseScript} from "./base/BaseScript.sol";
import {HookMiner} from "v4-periphery/src/utils/HookMiner.sol";
import {TheHook} from "src/TheHook.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {LPFeeLibrary} from "v4-core/libraries/LPFeeLibrary.sol";
import {Currency} from "v4-core/types/Currency.sol";

/// @title DeployHookSepolia
/// @notice Deploys TheHook to Sepolia testnet with CREATE2 address mining
/// @dev Run: forge script script/DeployHookSepolia.s.sol --rpc-url $SEPOLIA_RPC_URL --broadcast
contract DeployHookSepolia is BaseScript {
    using PoolIdLibrary for PoolKey;

    function run() external returns (address hookAddress, PoolId poolId) {
        // Initialize addresses from hookmate constants
        _initAddresses();
        _setupDeployer();

        // Get token addresses from environment (or use provided ones)
        address token0Address = vm.envOr("TOKEN0", address(0));
        address token1Address = vm.envOr("TOKEN1", address(0));

        require(token0Address != address(0), "TOKEN0 not set in environment");
        require(token1Address != address(0), "TOKEN1 not set in environment");

        console.log("Token0:", token0Address);
        console.log("Token1:", token1Address);

        vm.startBroadcast(deployerPrivateKey);

        // Step 1: Define hook flags (beforeInitialize + beforeSwap)
        uint160 flags = uint160(Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_SWAP_FLAG);

        // Step 2: Mine for valid hook address using CREATE2
        console.log("Mining for valid hook address...");
        (address minedHookAddress, bytes32 salt) = HookMiner.find(
            CREATE2_DEPLOYER,
            flags,
            type(TheHook).creationCode,
            abi.encode(address(poolManager))
        );

        console.log("Found hook address:", minedHookAddress);
        console.log("Using salt:", uint256(salt));

        // Step 3: Deploy hook with mined salt
        TheHook hook = new TheHook{salt: salt}(poolManager);
        hookAddress = address(hook);

        require(hookAddress == minedHookAddress, "Hook address mismatch - mining failed");
        console.log("Hook deployed successfully at:", hookAddress);

        // Step 4: Order tokens correctly
        (Currency currency0, Currency currency1) = _orderCurrencies(token0Address, token1Address);

        // Step 5: Create pool key with dynamic fees
        PoolKey memory key = PoolKey({
            currency0: currency0,
            currency1: currency1,
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG, // Enable dynamic fees
            tickSpacing: 120,
            hooks: IHooks(hookAddress)
        });

        // Step 6: Initialize pool
        console.log("Initializing pool...");
        poolManager.initialize(key, SQRT_PRICE_1_1);
        poolId = key.toId();

        console.log("");
        console.log("=== Deployment Summary ===");
        console.log("Hook Address:", hookAddress);
        console.log("Pool ID:", uint256(PoolId.unwrap(poolId)));
        console.log("Currency0:", Currency.unwrap(currency0));
        console.log("Currency1:", Currency.unwrap(currency1));
        console.log("Fee: Dynamic (DYNAMIC_FEE_FLAG)");
        console.log("Tick Spacing: 120");
        console.log("");

        vm.stopBroadcast();
    }
}
