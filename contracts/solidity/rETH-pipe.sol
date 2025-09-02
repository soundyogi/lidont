// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IWithdrawler {
    function triggerEmission(address pipe) external;
}

interface IERC20 {
    function decimals() external view returns (uint8);
    function balanceOf(address owner) external view returns (uint256);
    function transfer(address to, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

interface IRocketStorage {
    function getAddress(bytes32 key) external view returns (address);
}

interface ISwapRouter {
    function swapTo(uint256 uniswap, uint256 balancer, uint256 minOut, uint256 idealOut) external payable;
}

/**
 * @title RETHPipe
 * @author Lidont Protocol
 * @notice Output pipe that converts ETH to rETH via Rocket Pool and provides dual rewards (LIDONT + RPL)
 * @dev Manages two separate reward pools for LIDONT and RPL tokens with independent bond values
 */
contract RETHPipe {
    IWithdrawler public immutable withdrawler;
    uint256 private constant MAX_DATA = 32 * 4;

    struct RewardPool {
        IERC20 token;
        uint256 precision;
        uint256 bondValue;
        uint256 temp;
        uint256 dust;
    }

    RewardPool public rewardPoolLidont;
    RewardPool public rewardPoolRocket;

    IERC20 public immutable rewardTokenLidont;
    IERC20 public immutable rewardTokenRocket;
    uint256 public immutable decimals;

    uint256 private constant INITIAL_BOND_VALUE = 100000000;
    uint256 public bondValueLidont;
    uint256 public bondValueRocket;

    uint256 public tempLidont;
    uint256 public dustLidont;
    uint256 public tempRocket;
    uint256 public dustRocket;

    struct StakedBond {
        uint256 amount;
        uint256 pendingLidont;
        uint256 pendingRocket;
        uint256 bondValueLidont;
        uint256 bondValueRocket;
    }

    mapping(address => StakedBond) public stakes;
    uint256 public totalStake;

    IRocketStorage private immutable rocketStorage;
    IERC20 private immutable rocketEther;
    bytes32 private constant ROCKET_ETHER_KEY = keccak256("contract.addressrocketTokenRETH");
    bytes32 private constant ROCKET_TOKEN_KEY = keccak256("contract.addressrocketTokenRPL");
    ISwapRouter public immutable rocketSwapRouter;

    event Receive(address indexed token, uint256 indexed amount, uint256 oldBondValue, uint256 newBondValue);
    event Stake(address indexed user, uint256 indexed amount);
    event Unstake(address indexed user, uint256 indexed amount, uint256 rewardLidont, uint256 rewardRocket);

    constructor(address rewardTokenAddress, address withdrawlerAddress, address rocketStorageAddress, address rocketSwapRouterAddress) {
        require(rewardTokenAddress != address(0), "rewardToken cannot be zero address");
        require(withdrawlerAddress != address(0), "withdrawler cannot be zero address");
        require(rocketStorageAddress != address(0), "rocketStorage cannot be zero address");
        require(rocketSwapRouterAddress != address(0), "rocketSwapRouter cannot be zero address");
        withdrawler = IWithdrawler(withdrawlerAddress);
        rewardTokenLidont = IERC20(rewardTokenAddress);
        rocketStorage = IRocketStorage(rocketStorageAddress);
        rewardTokenRocket = IERC20(rocketStorage.getAddress(ROCKET_TOKEN_KEY));
        decimals = uint256(rewardTokenLidont.decimals());
        require(uint256(rewardTokenRocket.decimals()) == decimals, "decimals");
        bondValueLidont = INITIAL_BOND_VALUE;
        bondValueRocket = INITIAL_BOND_VALUE;
        rocketEther = IERC20(rocketStorage.getAddress(ROCKET_ETHER_KEY));
        rocketSwapRouter = ISwapRouter(rocketSwapRouterAddress);
    }

    function receiveReward(address _token, address _from, uint256 _amount) external {
        if (_token == address(rewardTokenLidont)) {
            require(rewardTokenLidont.transferFrom(_from, address(this), _amount), "transferFrom lidont");

            uint256 totalBonds = totalStake / decimals;

            if (totalBonds == 0) {
                tempLidont += _amount;
                return;
            }

            uint256 amount = _amount;

            if (tempLidont > 0) {
                amount += tempLidont;
                tempLidont = 0;
            }

            uint256 toDistribute = dustLidont + amount;
            uint256 bondIncrease = toDistribute / totalBonds;
            uint256 distributedTotal = totalBonds * bondIncrease;
            uint256 oldBondValue = bondValueLidont;
            bondValueLidont += bondIncrease;
            dustLidont = toDistribute - distributedTotal;

            emit Receive(_token, _amount, oldBondValue, bondValueLidont);

        } else if (_token == address(rewardTokenRocket)) {
            require(rewardTokenRocket.transferFrom(_from, address(this), _amount), "transferFrom RPL");

            uint256 totalBonds = totalStake / decimals;

            if (totalBonds == 0) {
                tempRocket += _amount;
                return;
            }

            uint256 amount = _amount;

            if (tempRocket > 0) {
                amount += tempRocket;
                tempRocket = 0;
            }

            uint256 toDistribute = dustRocket + amount;
            uint256 bondIncrease = toDistribute / totalBonds;
            uint256 distributedTotal = totalBonds * bondIncrease;
            uint256 oldBondValue = bondValueRocket;
            bondValueRocket += bondIncrease;
            dustRocket = toDistribute - distributedTotal;

            emit Receive(_token, _amount, oldBondValue, bondValueRocket);

        } else {
            revert("token");
        }
    }

    function _stake(address user, uint256 amount) internal {
        require(amount > 0, "amount");
        totalStake += amount;
        uint256 rewardLidont = _rewardLidont(user, stakes[user].amount);
        uint256 rewardRocket = _rewardRocket(user, stakes[user].amount);
        if (rewardLidont > 0) {
            stakes[user].pendingLidont += rewardLidont;
        }
        if (rewardRocket > 0) {
            stakes[user].pendingRocket += rewardRocket;
        }
        stakes[user].amount += amount;
        stakes[user].bondValueLidont = bondValueLidont;
        stakes[user].bondValueRocket = bondValueRocket;
        emit Stake(user, amount);
    }

    function _unstake(address user, uint256 amount) internal {
        require(amount > 0, "amount");
        totalStake -= amount;
        stakes[user].amount -= amount;
        uint256 rewardLidont = _rewardLidont(user, amount) + stakes[user].pendingLidont;
        stakes[user].pendingLidont = 0;
        uint256 rewardRocket = _rewardRocket(user, amount) + stakes[user].pendingRocket;
        stakes[user].pendingRocket = 0;
        require(rocketEther.transfer(user, amount), "send");
        emit Unstake(user, amount, rewardLidont, rewardRocket);
        if (rewardLidont > 0) {
            require(rewardTokenLidont.transfer(user, rewardLidont), "transfer lidont");
        }
        if (rewardRocket > 0) {
            require(rewardTokenRocket.transfer(user, rewardRocket), "transfer RPL");
        }
    }

    function _rewardLidont(address user, uint256 stake) internal view returns (uint256) {
        return stake * (bondValueLidont - stakes[user].bondValueLidont);
    }

    function _rewardRocket(address user, uint256 stake) internal view returns (uint256) {
        return stake * (bondValueRocket - stakes[user].bondValueRocket);
    }

    function unstake(uint256 amount) external {
        withdrawler.triggerEmission(address(this));
        _unstake(msg.sender, amount);
    }

    function previewUnstake(address user, uint256 amount) external returns (uint256, uint256) {
        withdrawler.triggerEmission(address(this));
        return (_rewardLidont(user, amount), _rewardRocket(user, amount));
    }

    function receiveETH(address user, bytes calldata data) external payable {
        require(msg.sender == address(withdrawler), "auth");
        uint256 rETHBefore = rocketEther.balanceOf(address(this));
        (uint256 uniswapPortion, uint256 balancerPortion, uint256 minOut, uint256 idealOut) = 
            abi.decode(data, (uint256, uint256, uint256, uint256));
        rocketSwapRouter.swapTo{value: msg.value}(uniswapPortion, balancerPortion, minOut, idealOut);
        uint256 rETHMinted = rocketEther.balanceOf(address(this)) - rETHBefore;
        _stake(user, rETHMinted);
    }
}