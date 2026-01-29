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

        // Get token addresses from environment
        address token0Address = vm.envOr("TOKEN0", address(0));
        address token1Address = vm.envOr("TOKEN1", address(0));

        require(token0Address != address(0), "TOKEN0 not set in environment");
        require(token1Address != address(0), "TOKEN1 not set in environment");

        console.log("Token0:", token0Address);
        console.log("Token1:", token1Address);

        vm.startBroadcast(deployerPrivateKey);

        // Deploy hook through CREATE2
        hookAddress = _deployHookViaCREATE2();

        // Initialize pool
        poolId = _initializePool(hookAddress, token0Address, token1Address);

        vm.stopBroadcast();

        // Log summary
        console.log("");
        console.log("=== Deployment Summary ===");
        console.log("Hook Address:", hookAddress);
        console.log("Pool ID:", uint256(PoolId.unwrap(poolId)));
    }

    /// @notice Deploy hook via CREATE2 deployer
    function _deployHookViaCREATE2() internal returns (address hookAddress) {
        console.log("Mining for valid hook address...");

        uint160 flags = uint160(Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_SWAP_FLAG);
        bytes memory creationCode = type(TheHook).creationCode;
        bytes memory constructorArgs = abi.encode(address(poolManager));

        (hookAddress,) = HookMiner.find(CREATE2_DEPLOYER, flags, creationCode, constructorArgs);
        console.log("Found hook address:", hookAddress);

        // Check if already deployed
        if (hookAddress.code.length > 0) {
            console.log("Hook already deployed at:", hookAddress);
            return hookAddress;
        }

        // Deploy through CREATE2 deployer
        bytes32 salt;
        (hookAddress, salt) = HookMiner.find(CREATE2_DEPLOYER, flags, creationCode, constructorArgs);

        bytes memory bytecode = abi.encodePacked(creationCode, constructorArgs);
        (bool success,) = CREATE2_DEPLOYER.call(abi.encodePacked(salt, bytecode));
        require(success, "CREATE2 deployment failed");
        require(hookAddress.code.length > 0, "Hook deployment failed");

        console.log("Hook deployed at:", hookAddress);
    }

    /// @notice Initialize pool with the hook
    function _initializePool(address hookAddress, address token0Address, address token1Address)
        internal
        returns (PoolId poolId)
    {
        // Order tokens
        (Currency currency0, Currency currency1) = _orderCurrencies(token0Address, token1Address);

        // Create pool key
        PoolKey memory key = PoolKey({
            currency0: currency0,
            currency1: currency1,
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG,
            tickSpacing: 120,
            hooks: IHooks(hookAddress)
        });

        // Initialize pool
        console.log("Initializing pool...");
        poolManager.initialize(key, SQRT_PRICE_1_1);
        poolId = key.toId();
        console.log("Pool initialized!");
    }
}
