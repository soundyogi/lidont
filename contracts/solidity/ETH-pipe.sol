// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IWithdrawler {
    function triggerEmission(address pipe) external;
}

interface IRewardToken {
    function decimals() external view returns (uint8);
    function transfer(address to, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

/**
 * @title ETHPipe
 * @author Lidont Protocol
 * @notice Output pipe for staking ETH and earning LIDONT rewards
 * @dev Implements a bond value mechanism for fair reward distribution with reentrancy protection
 */
contract ETHPipe {
    IRewardToken public immutable rewardToken;
    IWithdrawler public immutable withdrawler;
    uint256 public immutable decimals;

    uint256 private constant INITIAL_BOND_VALUE = 100000000;
    uint256 public bondValue;

    uint256 public temp;
    uint256 public dust;
    
    // Reentrancy guard
    // TODO: Consider upgrading to transient storage (Solidity 0.8.28+) for gas optimization
    // Example: bool transient locked;
    uint256 private constant NOT_ENTERED = 1;
    uint256 private constant ENTERED = 2;
    uint256 private reentrancyStatus = NOT_ENTERED;

    struct StakedBond {
        uint256 amount;
        uint256 pending;
        uint256 bondValue;
    }

    mapping(address => StakedBond) public stakes;
    uint256 public totalStake;
    
    modifier nonReentrant() {
        require(reentrancyStatus != ENTERED, "ReentrancyGuard: reentrant call");
        reentrancyStatus = ENTERED;
        _;
        reentrancyStatus = NOT_ENTERED;
    }

    event Receive(uint256 indexed amount, uint256 indexed oldBondValue, uint256 indexed newBondValue);
    event Stake(address indexed user, uint256 indexed amount);
    event Unstake(address indexed user, uint256 indexed amount, uint256 indexed reward);

    /**
     * @notice Initializes the ETH pipe contract
     * @param rewardTokenAddress Address of the LIDONT reward token
     * @param withdrawlerAddress Address of the Withdrawler contract
     * @dev Sets initial bond value and validates addresses
     */
    constructor(address rewardTokenAddress, address withdrawlerAddress) {
        require(rewardTokenAddress != address(0), "rewardToken cannot be zero address");
        require(withdrawlerAddress != address(0), "withdrawler cannot be zero address");
        withdrawler = IWithdrawler(withdrawlerAddress);
        rewardToken = IRewardToken(rewardTokenAddress);
        decimals = uint256(rewardToken.decimals());
        bondValue = INITIAL_BOND_VALUE;
    }

    function receiveReward(address _token, address _from, uint256 _amount) external {
        require(_token == address(rewardToken), "token");
        require(rewardToken.transferFrom(_from, address(this), _amount), "transferFrom");

        uint256 totalBonds = totalStake / decimals;

        if (totalBonds == 0) {
            temp += _amount;
            return;
        }

        uint256 amount = _amount;

        if (temp > 0) {
            amount += temp;
            temp = 0;
        }

        uint256 toDistribute = dust + amount;
        uint256 bondIncrease = toDistribute / totalBonds;
        uint256 distributedTotal = totalBonds * bondIncrease;
        uint256 oldBondValue = bondValue;
        bondValue += bondIncrease;
        dust = toDistribute - distributedTotal;

        emit Receive(_amount, oldBondValue, bondValue);
    }

    function _stake(address user, uint256 amount) internal {
        require(amount > 0, "amount");
        totalStake += amount;
        uint256 reward = _reward(user, stakes[user].amount);
        if (reward > 0) {
            stakes[user].pending += reward;
        }
        stakes[user].amount += amount;
        stakes[user].bondValue = bondValue;
        emit Stake(user, amount);
    }

    function _unstake(address user, uint256 amount) internal {
        require(amount > 0, "amount");
        totalStake -= amount;
        stakes[user].amount -= amount;
        uint256 reward = _reward(user, amount) + stakes[user].pending;
        stakes[user].pending = 0;
        
        // Transfer ETH using checks-effects-interactions pattern
        (bool success,) = user.call{value: amount}("");
        require(success, "ETH transfer failed");
        
        emit Unstake(user, amount, reward);
        if (reward > 0) {
            require(rewardToken.transfer(user, reward), "transfer");
        }
    }

    function _reward(address user, uint256 stake) internal view returns (uint256) {
        return stake * (bondValue - stakes[user].bondValue);
    }

    /**
     * @notice Unstakes ETH and claims accumulated LIDONT rewards
     * @param amount Amount of ETH to unstake
     * @dev Protected against reentrancy attacks. Triggers emission update before unstaking
     */
    function unstake(uint256 amount) external nonReentrant {
        withdrawler.triggerEmission(address(this));
        _unstake(msg.sender, amount);
    }

    function previewUnstake(address user, uint256 amount) external returns (uint256) {
        withdrawler.triggerEmission(address(this));
        return _reward(user, amount) + stakes[user].pending;
    }

    /**
     * @notice Receives ETH from Withdrawler and stakes it for the user
     * @param user Address of the user who will receive the staked position
     * @dev Only callable by the Withdrawler contract
     */
    function receiveETH(address user, bytes1) external payable {
        require(msg.sender == address(withdrawler), "auth");
        _stake(user, msg.value);
    }
}