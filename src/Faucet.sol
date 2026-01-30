// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {SafeTransferLib} from "solmate/src/utils/SafeTransferLib.sol";
import {ERC20} from "solmate/src/tokens/ERC20.sol";

/// @title Faucet
/// @notice Dispenses Token0 and Token1 to users with a cooldown period
/// @dev Uses SafeTransferLib for safe token transfers
contract Faucet {
    using SafeTransferLib for ERC20;

    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    error CooldownNotElapsed(uint256 timeRemaining);
    error InsufficientBalance(address token, uint256 requested, uint256 available);
    error Unauthorized();
    error ZeroAddress();

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event Drip(address indexed recipient, uint256 amount0, uint256 amount1);
    event DripAmountsUpdated(uint256 newAmount0, uint256 newAmount1);
    event CooldownUpdated(uint256 newCooldown);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event TokensWithdrawn(address indexed token, address indexed to, uint256 amount);

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/

    /// @notice Token0 address (immutable)
    ERC20 public immutable token0;

    /// @notice Token1 address (immutable)
    ERC20 public immutable token1;

    /// @notice Contract owner
    address public owner;

    /// @notice Amount of token0 dispensed per drip
    uint256 public dripAmount0;

    /// @notice Amount of token1 dispensed per drip
    uint256 public dripAmount1;

    /// @notice Time between drips per address in seconds
    uint256 public cooldownPeriod;

    /// @notice Mapping of address to last drip timestamp
    mapping(address => uint256) public lastDrip;

    /*//////////////////////////////////////////////////////////////
                               MODIFIERS
    //////////////////////////////////////////////////////////////*/

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /// @notice Deploy the faucet with token addresses
    /// @param _token0 Address of token0
    /// @param _token1 Address of token1
    constructor(address _token0, address _token1) {
        if (_token0 == address(0) || _token1 == address(0)) revert ZeroAddress();

        token0 = ERC20(_token0);
        token1 = ERC20(_token1);
        owner = msg.sender;

        // Default values
        dripAmount0 = 100 ether;
        dripAmount1 = 100 ether;
        cooldownPeriod = 1 hours;
    }

    /*//////////////////////////////////////////////////////////////
                            CORE FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Drip tokens to the caller
    /// @dev Enforces cooldown period between drips
    function drip() external {
        // Check cooldown
        uint256 timeSinceLastDrip = block.timestamp - lastDrip[msg.sender];
        if (timeSinceLastDrip < cooldownPeriod) {
            revert CooldownNotElapsed(cooldownPeriod - timeSinceLastDrip);
        }

        // Check balances
        uint256 balance0 = token0.balanceOf(address(this));
        uint256 balance1 = token1.balanceOf(address(this));

        if (balance0 < dripAmount0) {
            revert InsufficientBalance(address(token0), dripAmount0, balance0);
        }
        if (balance1 < dripAmount1) {
            revert InsufficientBalance(address(token1), dripAmount1, balance1);
        }

        // Effects: Update state before interactions
        lastDrip[msg.sender] = block.timestamp;

        // Interactions: Transfer tokens
        token0.safeTransfer(msg.sender, dripAmount0);
        token1.safeTransfer(msg.sender, dripAmount1);

        emit Drip(msg.sender, dripAmount0, dripAmount1);
    }

    /*//////////////////////////////////////////////////////////////
                            VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Check if an address can drip
    /// @param user Address to check
    /// @return True if the user can drip
    function canDrip(address user) external view returns (bool) {
        return block.timestamp - lastDrip[user] >= cooldownPeriod;
    }

    /// @notice Get seconds until next drip is available
    /// @param user Address to check
    /// @return Seconds until next drip (0 if available now)
    function timeUntilNextDrip(address user) external view returns (uint256) {
        uint256 timeSinceLastDrip = block.timestamp - lastDrip[user];
        if (timeSinceLastDrip >= cooldownPeriod) {
            return 0;
        }
        return cooldownPeriod - timeSinceLastDrip;
    }

    /// @notice Get faucet token balances
    /// @return balance0 Token0 balance
    /// @return balance1 Token1 balance
    function getBalances() external view returns (uint256 balance0, uint256 balance1) {
        balance0 = token0.balanceOf(address(this));
        balance1 = token1.balanceOf(address(this));
    }

    /*//////////////////////////////////////////////////////////////
                            OWNER FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Set drip amounts
    /// @param _dripAmount0 New amount for token0
    /// @param _dripAmount1 New amount for token1
    function setDripAmounts(uint256 _dripAmount0, uint256 _dripAmount1) external onlyOwner {
        dripAmount0 = _dripAmount0;
        dripAmount1 = _dripAmount1;
        emit DripAmountsUpdated(_dripAmount0, _dripAmount1);
    }

    /// @notice Set cooldown period
    /// @param _cooldownPeriod New cooldown in seconds
    function setCooldownPeriod(uint256 _cooldownPeriod) external onlyOwner {
        cooldownPeriod = _cooldownPeriod;
        emit CooldownUpdated(_cooldownPeriod);
    }

    /// @notice Transfer ownership
    /// @param newOwner New owner address
    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        address previousOwner = owner;
        owner = newOwner;
        emit OwnershipTransferred(previousOwner, newOwner);
    }

    /// @notice Emergency withdraw tokens
    /// @param token Token address to withdraw
    /// @param amount Amount to withdraw
    function withdrawTokens(address token, uint256 amount) external onlyOwner {
        if (token == address(0)) revert ZeroAddress();
        ERC20(token).safeTransfer(msg.sender, amount);
        emit TokensWithdrawn(token, msg.sender, amount);
    }
}
