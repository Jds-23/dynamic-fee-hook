// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {AddressConstants} from "hookmate/constants/AddressConstants.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IERC20} from "forge-std/interfaces/IERC20.sol";

/// @title BaseScript
/// @notice Base configuration for deployment and interaction scripts
/// @dev Uses hookmate's AddressConstants for chain-specific addresses
abstract contract BaseScript is Script {
    // Sepolia chain ID
    uint256 constant SEPOLIA_CHAIN_ID = 11155111;

    // CREATE2 deployer (same on all chains)
    address constant CREATE2_DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;

    // 1:1 price (sqrtPriceX96)
    uint160 constant SQRT_PRICE_1_1 = 79228162514264337593543950336;

    // Deployed addresses (resolved per chain)
    IPoolManager public poolManager;
    address public positionManager;
    address public permit2;
    address public swapRouter;

    // Deployer
    address public deployer;
    uint256 public deployerPrivateKey;

    /// @notice Initialize addresses based on current chain
    function _initAddresses() internal {
        uint256 chainId = block.chainid;

        poolManager = IPoolManager(AddressConstants.getPoolManagerAddress(chainId));
        positionManager = AddressConstants.getPositionManagerAddress(chainId);
        permit2 = AddressConstants.getPermit2Address();
        swapRouter = AddressConstants.getV4SwapRouterAddress(chainId);

        console.log("Chain ID:", chainId);
        console.log("PoolManager:", address(poolManager));
        console.log("PositionManager:", positionManager);
        console.log("Permit2:", permit2);
        console.log("SwapRouter:", swapRouter);
    }

    /// @notice Setup deployer from environment
    function _setupDeployer() internal {
        deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        deployer = vm.addr(deployerPrivateKey);
        console.log("Deployer:", deployer);
    }

    /// @notice Order tokens by address (token0 < token1)
    /// @param tokenA First token address
    /// @param tokenB Second token address
    /// @return currency0 The lower address as Currency
    /// @return currency1 The higher address as Currency
    function _orderCurrencies(address tokenA, address tokenB)
        internal
        pure
        returns (Currency currency0, Currency currency1)
    {
        if (tokenA < tokenB) {
            currency0 = Currency.wrap(tokenA);
            currency1 = Currency.wrap(tokenB);
        } else {
            currency0 = Currency.wrap(tokenB);
            currency1 = Currency.wrap(tokenA);
        }
    }

    /// @notice Get token balance
    function _getBalance(address token, address account) internal view returns (uint256) {
        return IERC20(token).balanceOf(account);
    }

    /// @notice Log token balances for an account
    function _logBalances(address token0, address token1, address account) internal view {
        console.log("--- Balances for", account, "---");
        console.log("Token0:", _getBalance(token0, account));
        console.log("Token1:", _getBalance(token1, account));
    }

    /// @notice Approve token spending
    function _approveToken(address token, address spender, uint256 amount) internal {
        IERC20(token).approve(spender, amount);
    }

    /// @notice Approve tokens for all protocol contracts
    function _approveAllProtocol(address token0, address token1, uint256 amount) internal {
        // Approve PoolManager
        _approveToken(token0, address(poolManager), amount);
        _approveToken(token1, address(poolManager), amount);

        // Approve PositionManager
        _approveToken(token0, positionManager, amount);
        _approveToken(token1, positionManager, amount);

        // Approve Permit2
        _approveToken(token0, permit2, amount);
        _approveToken(token1, permit2, amount);

        // Approve SwapRouter
        _approveToken(token0, swapRouter, amount);
        _approveToken(token1, swapRouter, amount);

        console.log("Approved tokens for all protocol contracts");
    }
}
