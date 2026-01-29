// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {HookMiner} from "v4-periphery/src/utils/HookMiner.sol";
import {TheHook} from "src/TheHook.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {LPFeeLibrary} from "v4-core/libraries/LPFeeLibrary.sol";

contract DeployHook is Script {
    using PoolIdLibrary for PoolKey;

    // Configuration
    address constant CREATE2_DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;
    uint160 constant SQRT_PRICE_1_1 = 79228162514264337593543950336;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address poolManagerAddress = vm.envAddress("POOL_MANAGER");
        address token0Address = vm.envAddress("TOKEN0");
        address token1Address = vm.envAddress("TOKEN1");

        vm.startBroadcast(deployerPrivateKey);

        IPoolManager manager = IPoolManager(poolManagerAddress);

        // Step 1: Define hook flags
        uint160 flags = uint160(Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_SWAP_FLAG);

        // Step 2: Mine for valid hook address
        bytes memory creationCode = type(TheHook).creationCode;
        bytes memory constructorArgs = abi.encode(poolManagerAddress);

        (address hookAddress, bytes32 salt) = HookMiner.find(
            CREATE2_DEPLOYER,
            flags,
            creationCode,
            constructorArgs
        );

        console.log("Found hook address:", hookAddress);
        console.log("Using salt:", uint256(salt));

        // Step 3: Deploy hook through CREATE2 deployer contract
        bytes memory bytecode = abi.encodePacked(creationCode, constructorArgs);
        bytes memory payload = abi.encodePacked(salt, bytecode);

        (bool success,) = CREATE2_DEPLOYER.call(payload);
        require(success, "CREATE2 deployment failed");

        // Verify deployment
        require(hookAddress.code.length > 0, "Hook deployment failed - no code at address");
        console.log("Hook deployed at:", hookAddress);

        TheHook hook = TheHook(hookAddress);

        // Step 4: Order tokens (token0 must be < token1)
        Currency currency0;
        Currency currency1;
        if (token0Address < token1Address) {
            currency0 = Currency.wrap(token0Address);
            currency1 = Currency.wrap(token1Address);
        } else {
            currency0 = Currency.wrap(token1Address);
            currency1 = Currency.wrap(token0Address);
        }

        // Step 5: Create pool key
        PoolKey memory key = PoolKey({
            currency0: currency0,
            currency1: currency1,
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG, // Dynamic fees
            tickSpacing: 120,
            hooks: IHooks(hook)
        });

        // Step 6: Initialize pool
        manager.initialize(key, SQRT_PRICE_1_1);

        console.log("Pool initialized!");
        console.log("Pool ID:", uint256(PoolId.unwrap(key.toId())));

        vm.stopBroadcast();
    }
}
