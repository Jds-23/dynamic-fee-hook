// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {Currency} from "v4-core/types/Currency.sol";

/// @title Deployers
/// @notice Deployment utilities for local (anvil) and testnet deployments
/// @dev Complements the v4-core Deployers for testnet-specific needs
contract Deployers is Test {
    // Default token supply for mock tokens
    uint256 constant DEFAULT_MINT_AMOUNT = 1_000_000 ether;

    /// @notice Deploy a mock ERC20 token
    /// @param name Token name
    /// @param symbol Token symbol
    /// @param decimals Token decimals
    /// @param mintTo Address to mint initial supply to
    /// @param mintAmount Amount to mint
    /// @return token The deployed token
    function deployMockToken(
        string memory name,
        string memory symbol,
        uint8 decimals,
        address mintTo,
        uint256 mintAmount
    ) public returns (MockERC20 token) {
        token = new MockERC20(name, symbol, decimals);
        token.mint(mintTo, mintAmount);
    }

    /// @notice Deploy two mock tokens with default settings
    /// @param mintTo Address to mint initial supply to
    /// @return token0 The lower address token (for Uniswap ordering)
    /// @return token1 The higher address token
    function deployMockTokenPair(address mintTo)
        public
        returns (MockERC20 token0, MockERC20 token1)
    {
        MockERC20 tokenA = deployMockToken("Mock USDC", "mUSDC", 18, mintTo, DEFAULT_MINT_AMOUNT);
        MockERC20 tokenB = deployMockToken("Mock USDT", "mUSDT", 18, mintTo, DEFAULT_MINT_AMOUNT);

        // Sort by address (required for Uniswap V4 pools)
        if (address(tokenA) < address(tokenB)) {
            token0 = tokenA;
            token1 = tokenB;
        } else {
            token0 = tokenB;
            token1 = tokenA;
        }
    }

    /// @notice Deploy mock tokens and return as currencies
    /// @param mintTo Address to mint initial supply to
    /// @return currency0 The lower address currency
    /// @return currency1 The higher address currency
    function deployMockCurrencyPair(address mintTo)
        public
        returns (Currency currency0, Currency currency1)
    {
        (MockERC20 token0, MockERC20 token1) = deployMockTokenPair(mintTo);
        currency0 = Currency.wrap(address(token0));
        currency1 = Currency.wrap(address(token1));
    }

    /// @notice Get currency from token address with proper ordering
    /// @param tokenA First token address
    /// @param tokenB Second token address
    /// @return currency0 The lower address currency
    /// @return currency1 The higher address currency
    function orderCurrencies(address tokenA, address tokenB)
        public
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
}
