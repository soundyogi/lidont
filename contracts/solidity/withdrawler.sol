// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IStETH {
    function balanceOf(address owner) external view returns (uint256);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
    function approve(address spender, uint256 value) external returns (bool);
}

interface IUnstETH {
    function requestWithdrawals(uint256[] calldata amounts, address owner) external returns (uint256[] memory);
    function getClaimableEther(uint256[] calldata requestIds, uint256[] calldata hints) external view returns (uint256[] memory);
    function claimWithdrawals(uint256[] calldata requestIds, uint256[] calldata hints) external;
}

interface ILidont {
    function mint(uint256 amount, address recipient) external;
}

interface IOutputPipe {
    function receiveETH(address who, bytes calldata data) external payable;
    function receiveReward(address token, address from, uint256 amount) external;
}

// Custom errors for gas efficiency
error Unauthorized();
error ZeroAddress();
error TooManyDepositors();
error InvalidPipe();
error DepositTooSmall();
error DepositTooLarge();
error InsufficientBalance();
error TransferFailed();
error PendingDeposit();
error NoDeposit();
error ClaimPending();
error NotFinalised();
error OnlyWithdrawalsAccepted();

/**
 * @title Withdrawler
 * @author Lidont Protocol
 * @notice Main orchestrator contract that manages stETH deposits, Lido withdrawals, and ETH distribution
 * @dev Implements a queue system for fair withdrawal processing and manages output pipes for different strategies
 */
contract Withdrawler {
    uint256 private constant MAX_REQUESTS = 32;
    uint256 private constant MAX_OUTPUT_PIPES = 32;
    uint256 private constant MAX_LIDO_DEPOSIT = 1000 * 10**18;
    uint256 private constant MIN_LIDO_DEPOSIT = 100;
    uint256 private constant MAX_PIPE_DATA = 32 * 16;

    IStETH private immutable stakedEther;
    IUnstETH private immutable unstETH;
    ILidont public lidont;

    struct DepositData {
        uint256 stETH;
        uint256 requestId;
        uint256 ETH;
        address outputPipe;
    }

    mapping(address => DepositData) public deposits;

    address[MAX_REQUESTS] public queue;
    uint256 public queueSize;
    uint256 public queueFront;
    uint256 public queueBack;

    address public admin;
    address public newMinter;
    mapping(address => uint256) public outputIndex;
    address[] public outputPipes;

    uint256 public emissionPerBlock;
    mapping(address => uint256) public lastRewardBlock;

    event ChangeAdmin(address indexed oldAdmin, address indexed newAdmin);
    event SetOutputValidity(address indexed output, bool indexed valid);
    event ChangeEmission(uint256 indexed oldEmissionPerBlock, uint256 indexed newEmissionPerBlock);
    event SetLastRewardBlock(address indexed pipe, uint256 indexed bnum);
    event Deposit(address indexed who, uint256 indexed amount);
    event WithdrawalRequest(uint256[] requestIds, address[] depositors, uint256[] amounts);
    event Claim(address indexed who, address indexed output, uint256 indexed amount);

    /**
     * @notice Initializes the Withdrawler contract
     * @param stETHAddress Address of the Lido stETH token contract
     * @param unstETHAddress Address of the Lido unstETH (withdrawal NFT) contract
     * @dev Sets the deployer as the initial admin
     */
    constructor(address stETHAddress, address unstETHAddress) {
        stakedEther = IStETH(stETHAddress);
        unstETH = IUnstETH(unstETHAddress);
        admin = msg.sender;
    }

    function _appendQueue(address a) internal {
        queue[queueBack] = a;
        queueBack = (queueBack + 1) % MAX_REQUESTS;
        queueSize++;
        if (queueSize >= MAX_REQUESTS) revert TooManyDepositors();
    }

    function _popQueue() internal returns (address) {
        address front = queue[queueFront];
        queueFront = (queueFront + 1) % MAX_REQUESTS;
        queueSize--;
        return front;
    }

    function changeAdmin(address _newAdmin) external {
        if (msg.sender != admin) revert Unauthorized();
        if (_newAdmin == address(0)) revert ZeroAddress();
        admin = _newAdmin;
        emit ChangeAdmin(msg.sender, _newAdmin);
    }

    function setLidont(address lidontAddress) external {
        if (msg.sender != admin) revert Unauthorized();
        if (lidontAddress == address(0)) revert ZeroAddress();
        lidont = ILidont(lidontAddress);
    }

    function setUpgrade(address upgradeAddress) external {
        if (msg.sender != admin) revert Unauthorized();
        if (upgradeAddress == address(0)) revert ZeroAddress();
        newMinter = upgradeAddress;
    }

    function _updatePendingRewardsFor(address output) internal {
        uint256 unclaimedBlocks = block.number - lastRewardBlock[output];
        lastRewardBlock[output] = block.number;
        emit SetLastRewardBlock(output, block.number);
        uint256 reward = unclaimedBlocks * emissionPerBlock;
        if (reward > 0) {
            lidont.mint(reward, output);
            IOutputPipe(output).receiveReward(address(lidont), address(0), reward);
        }
    }

    function _updatePendingRewards() internal {
        uint256 length = outputPipes.length;
        for (uint256 i = 0; i < length; i++) {
            _updatePendingRewardsFor(outputPipes[i]);
        }
    }

    function triggerEmission(address output) external {
        if (outputIndex[output] == 0) revert InvalidPipe();
        _updatePendingRewardsFor(output);
    }

    function toggleValidOutput(address output) external {
        if (msg.sender != admin) revert Unauthorized();
        if (output == address(0)) revert ZeroAddress();
        bool newValidity = outputIndex[output] == 0;
        
        if (!newValidity) {
            _updatePendingRewardsFor(output);
        }

        if (newValidity) {
            bool added = false;
            for (uint256 i = 0; i < outputPipes.length && i < MAX_OUTPUT_PIPES; i++) {
                if (outputPipes[i] == address(0)) {
                    outputPipes[i] = output;
                    outputIndex[output] = i + 1;
                    added = true;
                    break;
                }
            }
            if (!added && outputPipes.length < MAX_OUTPUT_PIPES) {
                outputPipes.push(output);
                outputIndex[output] = outputPipes.length;
            }
            lastRewardBlock[output] = block.number;
            emit SetLastRewardBlock(output, block.number);
        } else {
            for (uint256 i = 0; i < outputPipes.length; i++) {
                if (outputPipes[i] == output) {
                    outputPipes[i] = address(0);
                    outputIndex[output] = 0;
                    break;
                }
            }
        }
        
        emit SetOutputValidity(output, newValidity);
    }

    function changeEmissionRate(uint256 newEmissionPerBlock) external {
        if (msg.sender != admin) revert Unauthorized();
        _updatePendingRewards();
        emissionPerBlock = newEmissionPerBlock;
        emit ChangeEmission(emissionPerBlock, newEmissionPerBlock);
    }

    /**
     * @notice Deposits stETH for withdrawal through Lido
     * @param stETHAmount Amount of stETH to deposit (must be between MIN_LIDO_DEPOSIT and MAX_LIDO_DEPOSIT)
     * @param outputPipe Address of the output pipe to receive ETH after withdrawal
     * @dev User must have approved this contract to transfer their stETH
     */
    function deposit(uint256 stETHAmount, address outputPipe) external {
        if (outputIndex[outputPipe] == 0) revert InvalidPipe();
        if (stETHAmount < MIN_LIDO_DEPOSIT) revert DepositTooSmall();
        if (stETHAmount > MAX_LIDO_DEPOSIT) revert DepositTooLarge();
        if (stETHAmount > stakedEther.balanceOf(msg.sender)) revert InsufficientBalance();
        if (!stakedEther.transferFrom(msg.sender, address(this), stETHAmount)) revert TransferFailed();
        if (deposits[msg.sender].outputPipe != address(0) || deposits[msg.sender].stETH != 0) revert PendingDeposit();
        deposits[msg.sender].outputPipe = outputPipe;
        deposits[msg.sender].stETH = stETHAmount;
        _appendQueue(msg.sender);
        emit Deposit(msg.sender, stETHAmount);
    }

    function changeOutput(address outputPipe) external {
        if (deposits[msg.sender].outputPipe == address(0)) revert NoDeposit();
        if (outputIndex[outputPipe] == 0) revert InvalidPipe();
        deposits[msg.sender].outputPipe = outputPipe;
    }

    function initiateWithdrawal(address[] calldata depositors) external returns (uint256[] memory) {
        uint256[] memory requestAmounts = new uint256[](depositors.length);
        uint256 totalRequestAmount = 0;
        
        for (uint256 i = 0; i < depositors.length; i++) {
            address depositor = depositors[i];
            if (deposits[depositor].ETH != 0) revert ClaimPending();
            uint256 amount = deposits[depositor].stETH;
            if (amount == 0) revert NoDeposit();
            requestAmounts[i] = amount;
            totalRequestAmount += amount;
        }
        
        if (!stakedEther.approve(address(unstETH), totalRequestAmount)) revert TransferFailed();
        uint256[] memory requestIds = unstETH.requestWithdrawals(requestAmounts, address(this));
        
        for (uint256 i = 0; i < requestIds.length; i++) {
            address depositor = depositors[i];
            deposits[depositor].stETH = 0;
            deposits[depositor].requestId = requestIds[i];
        }
        
        emit WithdrawalRequest(requestIds, depositors, requestAmounts);
        return requestIds;
    }

    function finaliseWithdrawal(address[] calldata depositors, uint256[] calldata hints) external returns (uint256[] memory) {
        uint256[] memory requestIds = new uint256[](depositors.length);
        
        for (uint256 i = 0; i < depositors.length; i++) {
            requestIds[i] = deposits[depositors[i]].requestId;
        }
        
        uint256[] memory claimAmounts = unstETH.getClaimableEther(requestIds, hints);
        unstETH.claimWithdrawals(requestIds, hints);
        
        for (uint256 i = 0; i < claimAmounts.length; i++) {
            deposits[depositors[i]].ETH = claimAmounts[i];
        }
        
        return claimAmounts;
    }

    receive() external payable {
        if (msg.sender != address(unstETH)) revert OnlyWithdrawalsAccepted();
    }

    function claim(bytes calldata data) external returns (uint256) {
        address recipient = _popQueue();
        address output = deposits[recipient].outputPipe;
        if (output == address(0)) revert NoDeposit();
        uint256 amount = deposits[recipient].ETH;
        if (amount == 0) revert NotFinalised();
        IOutputPipe(output).receiveETH{value: amount}(recipient, data);
        deposits[recipient].ETH = 0;
        deposits[recipient].outputPipe = address(0);
        emit Claim(recipient, output, amount);
        return amount;
    }

    function outputPipesLength() external view returns (uint256) {
        return outputPipes.length;
    }
}