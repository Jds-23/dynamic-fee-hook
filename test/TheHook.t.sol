// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Deployers} from "@uniswap/v4-core/test/utils/Deployers.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {Currency, CurrencyLibrary} from "v4-core/types/Currency.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {LPFeeLibrary} from "v4-core/libraries/LPFeeLibrary.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {PoolSwapTest} from "v4-core/test/PoolSwapTest.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {StateLibrary} from "v4-core/libraries/StateLibrary.sol";
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {SwapParams, ModifyLiquidityParams} from "v4-core/types/PoolOperation.sol";

import {TheHook} from "../src/TheHook.sol";

contract TestTheHook is Test, Deployers {
    using CurrencyLibrary for Currency;
    using PoolIdLibrary for PoolKey;
    using StateLibrary for IPoolManager;

    TheHook hook;
    PoolKey standardPoolKey; // Comparison pool without hook

    uint24 public constant BASE_FEE = 3000;

    function setUp() public {
        // Step 1: Deploy Uniswap V4 core infrastructure
        deployFreshManagerAndRouters();

        // Step 2: Deploy and setup test tokens
        deployMintAndApprove2Currencies();

        // Step 3: Deploy hook at address with correct flags
        address hookAddress = address(uint160(Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_SWAP_FLAG));

        vm.txGasPrice(10 gwei);
        deployCodeTo("TheHook.sol", abi.encode(manager), hookAddress);
        hook = TheHook(hookAddress);

        // Step 4: Initialize pool with dynamic fees
        (key,) = initPool(
            currency0,
            currency1,
            hook,
            LPFeeLibrary.DYNAMIC_FEE_FLAG, // Dynamic fee mode
            SQRT_PRICE_1_1 // 1:1 initial price
        );

        // Step 5: Initialize comparison pool (no hook, fixed fee)
        (standardPoolKey,) = initPool(currency0, currency1, IHooks(address(0)), BASE_FEE, SQRT_PRICE_1_1);

        // Step 6: Add liquidity to both pools
        modifyLiquidityRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({tickLower: -60, tickUpper: 60, liquidityDelta: 100 ether, salt: bytes32(0)}),
            ZERO_BYTES
        );

        modifyLiquidityRouter.modifyLiquidity(
            standardPoolKey,
            ModifyLiquidityParams({tickLower: -60, tickUpper: 60, liquidityDelta: 100 ether, salt: bytes32(0)}),
            ZERO_BYTES
        );
    }

    function test_feeForFirstSwapShouldBeBaseFee() public {
        PoolSwapTest.TestSettings memory testSettings =
            PoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false});

        PoolId poolId = key.toId();

        int256 amountSpecified = -0.01 ether;

        // Perform swap on both pools
        BalanceDelta result = swapRouter.swap(
            key,
            SwapParams({
                zeroForOne: true,
                amountSpecified: amountSpecified,
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            testSettings,
            ZERO_BYTES
        );

        BalanceDelta standardResult = swapRouter.swap(
            standardPoolKey,
            SwapParams({
                zeroForOne: true,
                amountSpecified: amountSpecified,
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            testSettings,
            ZERO_BYTES
        );

        // First swap should have same fee as standard pool (base fee)
        assertEq(result.amount1(), standardResult.amount1(), "First swap should use base fee");

        // Fee delta should be zero
        uint24 feeDelta = hook.poolToCurrentFeeDelta(poolId);
        assertEq(feeDelta, 0, "Fee delta should be zero for first swap");
    }

    function test_feeForSwapInSecondBlockShouldBeDynamicFee() public {
        PoolSwapTest.TestSettings memory testSettings =
            PoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false});

        PoolId poolId = key.toId();

        // First swap establishes baseline
        swapRouter.swap(
            key,
            SwapParams({
                zeroForOne: true,
                amountSpecified: -0.01 ether,
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            testSettings,
            ZERO_BYTES
        );

        // Advance to next block
        vm.roll(block.number + 1);

        // Second swap should use dynamic fee
        swapRouter.swap(
            key,
            SwapParams({
                zeroForOne: true,
                amountSpecified: -0.01 ether,
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            testSettings,
            ZERO_BYTES
        );

        // Fee delta should now be non-zero
        uint24 feeDelta = hook.poolToCurrentFeeDelta(poolId);
        assertNotEq(feeDelta, 0, "Fee delta should be non-zero after price change");
    }

    function test_feeForSameDirectionShouldBeHigher() public {
        PoolSwapTest.TestSettings memory testSettings =
            PoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false});

        // First swap: zeroForOne (price decreases)
        swapRouter.swap(
            key,
            SwapParams({
                zeroForOne: true,
                amountSpecified: -0.01 ether,
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            testSettings,
            ZERO_BYTES
        );

        // Advance block
        vm.roll(block.number + 1);

        // Second swap: same direction (continues price decrease)
        BalanceDelta hookResult = swapRouter.swap(
            key,
            SwapParams({
                zeroForOne: true,
                amountSpecified: -0.01 ether,
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            testSettings,
            ZERO_BYTES
        );

        BalanceDelta standardResult = swapRouter.swap(
            standardPoolKey,
            SwapParams({
                zeroForOne: true,
                amountSpecified: -0.01 ether,
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            testSettings,
            ZERO_BYTES
        );

        // Hook pool should return less token1 (higher fee)
        assertLt(hookResult.amount1(), standardResult.amount1(), "Same direction swap should pay higher fee");
    }

    function test_feeForOppositeDirectionShouldBeLower() public {
        PoolSwapTest.TestSettings memory testSettings =
            PoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false});

        // First swap: zeroForOne (price decreases)
        swapRouter.swap(
            key,
            SwapParams({
                zeroForOne: true,
                amountSpecified: -0.01 ether,
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            testSettings,
            ZERO_BYTES
        );

        // Advance block
        vm.roll(block.number + 1);

        // Second swap: opposite direction (reverses price)
        BalanceDelta hookResult = swapRouter.swap(
            key,
            SwapParams({
                zeroForOne: false,
                amountSpecified: -1000,
                sqrtPriceLimitX96: TickMath.MAX_SQRT_PRICE - 1
            }),
            testSettings,
            ZERO_BYTES
        );

        BalanceDelta standardResult = swapRouter.swap(
            standardPoolKey,
            SwapParams({
                zeroForOne: false,
                amountSpecified: -1000,
                sqrtPriceLimitX96: TickMath.MAX_SQRT_PRICE - 1
            }),
            testSettings,
            ZERO_BYTES
        );

        // Hook pool should return more token0 (lower fee)
        assertGt(hookResult.amount0(), standardResult.amount0(), "Opposite direction swap should pay lower fee");
    }

    function test_hookPermissions() public view {
        Hooks.Permissions memory permissions = hook.getHookPermissions();

        assertTrue(permissions.beforeInitialize, "beforeInitialize should be enabled");
        assertTrue(permissions.beforeSwap, "beforeSwap should be enabled");

        assertFalse(permissions.afterInitialize, "afterInitialize should be disabled");
        assertFalse(permissions.beforeAddLiquidity, "beforeAddLiquidity should be disabled");
        assertFalse(permissions.afterAddLiquidity, "afterAddLiquidity should be disabled");
        assertFalse(permissions.beforeRemoveLiquidity, "beforeRemoveLiquidity should be disabled");
        assertFalse(permissions.afterRemoveLiquidity, "afterRemoveLiquidity should be disabled");
        assertFalse(permissions.afterSwap, "afterSwap should be disabled");
        assertFalse(permissions.beforeDonate, "beforeDonate should be disabled");
        assertFalse(permissions.afterDonate, "afterDonate should be disabled");
    }

    function test_mustUseDynamicFee() public {
        // Try to create a pool with static fee (should revert)
        address hookAddress2 = address(uint160(Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_SWAP_FLAG) + (1 << 20));

        deployCodeTo("TheHook.sol", abi.encode(manager), hookAddress2);
        TheHook hook2 = TheHook(hookAddress2);

        PoolKey memory staticFeeKey = PoolKey({
            currency0: currency0,
            currency1: currency1,
            fee: BASE_FEE, // Static fee instead of dynamic
            tickSpacing: 60,
            hooks: hook2
        });

        // The error is wrapped by PoolManager, so we just expect any revert
        vm.expectRevert();
        manager.initialize(staticFeeKey, SQRT_PRICE_1_1);
    }

    function test_feeStateTracking() public {
        PoolSwapTest.TestSettings memory testSettings =
            PoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false});

        PoolId poolId = key.toId();

        // Check initial state
        assertEq(hook.poolToLastUpdatedBN(poolId), 0, "Initial block number should be 0");
        assertEq(hook.poolToPrvSqrtPriceX96(poolId), 0, "Initial price should be 0");
        assertEq(hook.poolToCurrentFeeDelta(poolId), 0, "Initial fee delta should be 0");
        assertEq(hook.poolToCurrentFeeDeltaSign(poolId), 0, "Initial sign should be 0");

        // First swap
        swapRouter.swap(
            key,
            SwapParams({
                zeroForOne: true,
                amountSpecified: -0.01 ether,
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            testSettings,
            ZERO_BYTES
        );

        // After first swap
        assertEq(hook.poolToLastUpdatedBN(poolId), block.number, "Block number should be updated");
        assertNotEq(hook.poolToPrvSqrtPriceX96(poolId), 0, "Price should be stored");
        assertEq(hook.poolToCurrentFeeDelta(poolId), 0, "Fee delta should still be 0 after first swap");

        // Advance block and swap again
        vm.roll(block.number + 1);

        swapRouter.swap(
            key,
            SwapParams({
                zeroForOne: true,
                amountSpecified: -0.01 ether,
                sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1
            }),
            testSettings,
            ZERO_BYTES
        );

        // After second swap, fee delta should be non-zero and sign should be -1 (price decreased)
        assertNotEq(hook.poolToCurrentFeeDelta(poolId), 0, "Fee delta should be non-zero");
        assertEq(hook.poolToCurrentFeeDeltaSign(poolId), -1, "Sign should be -1 for price decrease");
    }
}
