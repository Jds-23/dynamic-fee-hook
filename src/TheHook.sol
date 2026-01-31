// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {BaseHook} from "v4-periphery/src/utils/BaseHook.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {LPFeeLibrary} from "v4-core/libraries/LPFeeLibrary.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "v4-core/types/BeforeSwapDelta.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {StateLibrary} from "v4-core/libraries/StateLibrary.sol";
import {FullMath} from "v4-core/libraries/FullMath.sol";
import {SwapParams} from "v4-core/types/PoolOperation.sol";

/// @title TheHook - Asymmetric Dynamic Fee Hook
/// @notice Implements dynamic fees that penalize trades continuing the recent price direction
///         (pushing toward inefficiency) and discount trades reversing it (restoring efficiency)
contract TheHook is BaseHook {
    using LPFeeLibrary for uint24;
    using PoolIdLibrary for PoolKey;
    using StateLibrary for IPoolManager;

    error MustUseDynamicFee();

    // Fee configuration
    uint24 public constant BASE_FEE = 3000; // 0.3%
    uint256 public constant MULTIPLIER = 7500; // Fee adjustment coefficient
    uint24 public constant MULTIPLIER_DIVISOR = 1000000;

    // Per-pool state tracking
    mapping(PoolId => uint256) public poolToLastUpdatedBN;
    mapping(PoolId => uint160) public poolToPrvSqrtPriceX96;
    mapping(PoolId => uint24) public poolToCurrentFeeDelta;
    mapping(PoolId => int8) public poolToCurrentFeeDeltaSign;

    constructor(IPoolManager _poolManager) BaseHook(_poolManager) {}

    /// @notice Returns the hook permissions indicating which lifecycle hooks are enabled
    function getHookPermissions() public pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: true,
            afterInitialize: false,
            beforeAddLiquidity: false,
            beforeRemoveLiquidity: false,
            afterAddLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: false,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: false,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    /// @notice Called before pool initialization to validate configuration
    /// @param key The pool key containing pool configuration
    /// @return The function selector to indicate success
    function _beforeInitialize(address, PoolKey calldata key, uint160)
        internal
        pure
        override
        returns (bytes4)
    {
        // Require dynamic fee mode for this hook to function
        if (!key.fee.isDynamicFee()) revert MustUseDynamicFee();
        return this.beforeInitialize.selector;
    }

    /// @notice Updates the fee state based on price changes since last block
    /// @param poolId The ID of the pool to update
    function _setFee(PoolId poolId) internal {
        (uint160 currentSqrtPriceX96,,,) = poolManager.getSlot0(poolId);

        // Skip if price hasn't changed
        if (currentSqrtPriceX96 == poolToPrvSqrtPriceX96[poolId]) {
            return;
        }

        // Initialize on first swap (no fee adjustment)
        if (poolToPrvSqrtPriceX96[poolId] == 0) {
            poolToPrvSqrtPriceX96[poolId] = currentSqrtPriceX96;
            poolToCurrentFeeDelta[poolId] = 0;
            return;
        }

        uint160 sqrtPriceDelta = 0;

        // Calculate price delta and direction
        if (poolToPrvSqrtPriceX96[poolId] > currentSqrtPriceX96) {
            // Price decreased
            sqrtPriceDelta = poolToPrvSqrtPriceX96[poolId] - currentSqrtPriceX96;
            poolToCurrentFeeDeltaSign[poolId] = -1;
        } else {
            // Price increased
            sqrtPriceDelta = currentSqrtPriceX96 - poolToPrvSqrtPriceX96[poolId];
            poolToCurrentFeeDeltaSign[poolId] = 1;
        }

        // Calculate fee adjustment: delta = MULTIPLIER * priceDelta / DIVISOR
        uint256 feeToChange = FullMath.mulDiv(MULTIPLIER, sqrtPriceDelta, MULTIPLIER_DIVISOR);

        // Cap at BASE_FEE to prevent underflow
        if (feeToChange >= uint256(BASE_FEE)) {
            poolToCurrentFeeDelta[poolId] = BASE_FEE;
        } else {
            poolToCurrentFeeDelta[poolId] = uint24(feeToChange);
        }

        // Update stored price
        poolToPrvSqrtPriceX96[poolId] = currentSqrtPriceX96;
    }

    /// @notice Called before every swap to calculate the dynamic fee
    /// @param key The pool key
    /// @param params The swap parameters
    /// @return selector The function selector to indicate success
    /// @return delta No token delta modification
    /// @return fee The calculated dynamic fee with override flag
    function _beforeSwap(address, PoolKey calldata key, SwapParams calldata params, bytes calldata)
        internal
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        PoolId poolId = key.toId();

        // Update fee calculation once per block
        if (poolToLastUpdatedBN[poolId] < block.number) {
            poolToLastUpdatedBN[poolId] = block.number;
            _setFee(poolId);
        }

        // Calculate dynamic fee based on swap direction
        uint24 fee = BASE_FEE;

        // Asymmetric fee logic:
        // - Trades continuing the price direction pay MORE (penalty: pushes toward inefficiency)
        // - Trades reversing the price direction pay LESS (discount: restores efficiency)
        if (params.zeroForOne) {
            // Selling token0 for token1 (price decreases)
            if (poolToCurrentFeeDeltaSign[poolId] == -1) {
                // Price was decreasing, this trade continues → penalty
                fee = fee + poolToCurrentFeeDelta[poolId];
            } else {
                // Price was increasing, this trade reverses → discount
                fee = fee - poolToCurrentFeeDelta[poolId];
            }
        } else {
            // Selling token1 for token0 (price increases)
            if (poolToCurrentFeeDeltaSign[poolId] == 1) {
                // Price was increasing, this trade continues → penalty
                fee = fee + poolToCurrentFeeDelta[poolId];
            } else {
                // Price was decreasing, this trade reverses → discount
                fee = fee - poolToCurrentFeeDelta[poolId];
            }
        }

        // Apply override flag to tell PoolManager to use our fee
        uint24 feeWithFlag = fee | LPFeeLibrary.OVERRIDE_FEE_FLAG;

        return (this.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, feeWithFlag);
    }
}
