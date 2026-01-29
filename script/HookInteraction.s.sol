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
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {StateLibrary} from "v4-core/libraries/StateLibrary.sol";
import {IERC20} from "forge-std/interfaces/IERC20.sol";
import {IPositionManager} from "v4-periphery/src/interfaces/IPositionManager.sol";
import {Actions} from "v4-periphery/src/libraries/Actions.sol";
import {IUniswapV4Router04} from "hookmate/interfaces/router/IUniswapV4Router04.sol";
import {IAllowanceTransfer} from "permit2/src/interfaces/IAllowanceTransfer.sol";

/// @title HookInteraction
/// @notice Full interaction script for TheHook: deploy, initialize, add liquidity, and swap
/// @dev Run: forge script script/HookInteraction.s.sol --rpc-url $SEPOLIA_RPC_URL --broadcast -vvvv
contract HookInteraction is BaseScript {
    using PoolIdLibrary for PoolKey;

    // Tick spacing for the pool
    int24 constant TICK_SPACING = 120;

    // Liquidity parameters
    int24 constant TICK_LOWER = -600;
    int24 constant TICK_UPPER = 600;
    uint128 constant LIQUIDITY_AMOUNT = 1000 ether;

    // Swap amounts
    uint256 constant SWAP_AMOUNT = 0.01 ether;

    // Contract instances
    TheHook public hook;
    PoolKey public poolKey;
    PoolId public poolId;
    address public token0;
    address public token1;

    function run() external {
        // Initialize addresses from hookmate constants
        _initAddresses();
        _setupDeployer();

        // Get token addresses from environment
        token0 = vm.envOr("TOKEN0", address(0));
        token1 = vm.envOr("TOKEN1", address(0));

        require(token0 != address(0), "TOKEN0 not set in environment");
        require(token1 != address(0), "TOKEN1 not set in environment");

        // Ensure proper ordering
        if (token0 > token1) {
            (token0, token1) = (token1, token0);
        }

        console.log("Token0:", token0);
        console.log("Token1:", token1);

        vm.startBroadcast(deployerPrivateKey);

        // Step 1: Deploy hook (or use existing)
        address hookAddress = vm.envOr("HOOK_ADDRESS", address(0));
        if (hookAddress == address(0)) {
            hookAddress = _deployHookViaCREATE2();
        } else {
            console.log("Using existing hook:", hookAddress);
        }
        hook = TheHook(hookAddress);

        // Step 2: Setup pool key
        _setupPoolKey(hookAddress);

        // Step 3: Check if pool exists, initialize if not
        (uint160 sqrtPriceX96,,,) = StateLibrary.getSlot0(poolManager, poolId);
        if (sqrtPriceX96 == 0) {
            _initializePool();
        } else {
            console.log("Pool already initialized at sqrtPriceX96:", sqrtPriceX96);
        }

        // Step 4: Approve tokens
        _approveTokens();

        // Step 5: Add liquidity
        _addLiquidity();

        // Step 6: Log initial balances
        _logBalances(token0, token1, deployer);

        // Step 7: Perform swaps to demonstrate dynamic fee behavior
        _performSwaps();

        // Step 8: Log final balances
        console.log("");
        console.log("=== Final Balances ===");
        _logBalances(token0, token1, deployer);

        vm.stopBroadcast();
    }

    /// @notice Deploy hook via CREATE2 deployer
    function _deployHookViaCREATE2() internal returns (address hookAddress) {
        console.log("Deploying new hook...");

        uint160 flags = uint160(Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_SWAP_FLAG);
        bytes memory creationCode = type(TheHook).creationCode;
        bytes memory constructorArgs = abi.encode(address(poolManager));

        (hookAddress,) = HookMiner.find(CREATE2_DEPLOYER, flags, creationCode, constructorArgs);
        console.log("Mined hook address:", hookAddress);

        // Check if already deployed
        if (hookAddress.code.length > 0) {
            console.log("Hook already deployed at:", hookAddress);
            return hookAddress;
        }

        // Deploy through CREATE2 deployer
        bytes32 salt;
        (hookAddress, salt) = HookMiner.find(CREATE2_DEPLOYER, flags, creationCode, constructorArgs);
        console.log("Salt:", uint256(salt));

        bytes memory bytecode = abi.encodePacked(creationCode, constructorArgs);
        (bool success,) = CREATE2_DEPLOYER.call(abi.encodePacked(salt, bytecode));
        require(success, "CREATE2 deployment failed");
        require(hookAddress.code.length > 0, "Hook deployment failed");

        console.log("Hook deployed at:", hookAddress);
    }

    /// @notice Setup the pool key
    function _setupPoolKey(address hookAddress) internal {
        poolKey = PoolKey({
            currency0: Currency.wrap(token0),
            currency1: Currency.wrap(token1),
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG,
            tickSpacing: TICK_SPACING,
            hooks: IHooks(hookAddress)
        });
        poolId = poolKey.toId();

        console.log("Pool ID:", uint256(PoolId.unwrap(poolId)));
    }

    /// @notice Initialize the pool
    function _initializePool() internal {
        console.log("Initializing pool at 1:1 price...");
        poolManager.initialize(poolKey, SQRT_PRICE_1_1);
        console.log("Pool initialized!");
    }

    /// @notice Approve tokens for all protocol contracts
    function _approveTokens() internal {
        uint256 maxApproval = type(uint256).max;

        // Approve PoolManager
        IERC20(token0).approve(address(poolManager), maxApproval);
        IERC20(token1).approve(address(poolManager), maxApproval);

        // Approve PositionManager
        IERC20(token0).approve(positionManager, maxApproval);
        IERC20(token1).approve(positionManager, maxApproval);

        // Approve SwapRouter
        IERC20(token0).approve(swapRouter, maxApproval);
        IERC20(token1).approve(swapRouter, maxApproval);

        // Approve Permit2
        IERC20(token0).approve(permit2, maxApproval);
        IERC20(token1).approve(permit2, maxApproval);

        // Also approve Permit2 to PositionManager and SwapRouter
        IAllowanceTransfer(permit2).approve(token0, positionManager, type(uint160).max, type(uint48).max);
        IAllowanceTransfer(permit2).approve(token1, positionManager, type(uint160).max, type(uint48).max);
        IAllowanceTransfer(permit2).approve(token0, swapRouter, type(uint160).max, type(uint48).max);
        IAllowanceTransfer(permit2).approve(token1, swapRouter, type(uint160).max, type(uint48).max);

        console.log("Tokens approved for all protocol contracts");
    }

    /// @notice Add liquidity to the pool via PositionManager
    function _addLiquidity() internal {
        console.log("Adding liquidity...");

        IPositionManager pm = IPositionManager(positionManager);

        // Encode MINT_POSITION action
        bytes memory actions = abi.encodePacked(
            uint8(Actions.MINT_POSITION),
            uint8(Actions.SETTLE_PAIR)
        );

        // Parameters for MINT_POSITION
        bytes[] memory params = new bytes[](2);
        params[0] = abi.encode(
            poolKey,
            TICK_LOWER,
            TICK_UPPER,
            LIQUIDITY_AMOUNT,
            type(uint128).max, // amount0Max
            type(uint128).max, // amount1Max
            deployer,          // recipient
            bytes("")          // hookData
        );
        params[1] = abi.encode(poolKey.currency0, poolKey.currency1);

        // Combine into unlockData
        bytes memory unlockData = abi.encode(actions, params);

        // Call modifyLiquidities
        pm.modifyLiquidities(unlockData, block.timestamp + 60);

        console.log("Liquidity added!");
        console.log("Tick Lower:", TICK_LOWER);
        console.log("Tick Upper:", TICK_UPPER);
    }

    /// @notice Perform swaps to demonstrate dynamic fee behavior
    function _performSwaps() internal {
        console.log("");
        console.log("=== Performing Swaps ===");

        // Swap 1: zeroForOne (establishes baseline)
        console.log("");
        console.log("Swap 1: Selling token0 for token1 (first swap, base fee expected)");
        _swap(true, SWAP_AMOUNT);
        _logFeeState();

        // Swap 2: Same direction
        console.log("");
        console.log("Swap 2: Same direction (should have HIGHER fee - following trend)");
        _swap(true, SWAP_AMOUNT);
        _logFeeState();

        // Swap 3: Opposite direction
        console.log("");
        console.log("Swap 3: Opposite direction (should have LOWER fee - against trend)");
        _swap(false, SWAP_AMOUNT);
        _logFeeState();
    }

    /// @notice Execute a swap
    function _swap(bool zeroForOne, uint256 amount) internal {
        IUniswapV4Router04 router = IUniswapV4Router04(payable(swapRouter));

        BalanceDelta delta = router.swapExactTokensForTokens(
            amount,
            0, // amountOutMin - accept any for testing
            zeroForOne,
            poolKey,
            bytes(""), // hookData
            deployer,
            block.timestamp + 60
        );

        console.log("Swap executed:");
        console.log("  Amount0 delta:", uint256(int256(delta.amount0())));
        console.log("  Amount1 delta:", uint256(int256(delta.amount1())));
    }

    /// @notice Log the current fee state from the hook
    function _logFeeState() internal view {
        uint24 feeDelta = hook.poolToCurrentFeeDelta(poolId);
        int8 feeSign = hook.poolToCurrentFeeDeltaSign(poolId);
        uint256 lastBlock = hook.poolToLastUpdatedBN(poolId);

        console.log("Fee State:");
        console.log("  Fee Delta:", feeDelta);
        console.log("  Fee Sign:", feeSign == 1 ? "positive (price up)" : feeSign == -1 ? "negative (price down)" : "zero");
        console.log("  Last Updated Block:", lastBlock);
    }
}
