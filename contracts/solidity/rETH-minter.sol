// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IERC20 {
    function balanceOf(address owner) external view returns (uint256);
    function transfer(address to, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

interface IRocketStorage {
    function getAddress(bytes32 key) external view returns (address);
}

interface IRocketDepositPool {
    function deposit() external payable;
}

/**
 * @title RETHMinter
 * @author Lidont Protocol
 * @notice Direct Rocket Pool minter that converts ETH to rETH and distributes LIDONT rewards
 * @dev Only accessible by the Withdrawler contract for processing withdrawals
 */
contract RETHMinter {
    IRocketStorage private immutable rocketStorage;
    IERC20 private immutable rocketEther;
    address public immutable withdrawler;
    bytes32 private constant ROCKET_ETHER_KEY = keccak256("contract.addressrocketTokenRETH");
    bytes32 private constant ROCKET_DEPOSIT_POOL_KEY = keccak256("contract.addressrocketDepositPool");

    event Output(address indexed user, uint256 indexed rETH, uint256 indexed lidont);

    constructor(address rocketStorageAddress, address withdrawlerAddress) {
        require(withdrawlerAddress != address(0), "withdrawler cannot be zero address");
        rocketStorage = IRocketStorage(rocketStorageAddress);
        rocketEther = IERC20(rocketStorage.getAddress(ROCKET_ETHER_KEY));
        withdrawler = withdrawlerAddress;
    }

    function receiveETH(address user, uint256 lidontAmount) external payable {
        require(msg.sender == withdrawler, "only withdrawler can call");
        uint256 rETHBefore = rocketEther.balanceOf(address(this));
        IRocketDepositPool(rocketStorage.getAddress(ROCKET_DEPOSIT_POOL_KEY)).deposit{value: msg.value}();
        uint256 rETHMinted = rocketEther.balanceOf(address(this)) - rETHBefore;
        require(IERC20(msg.sender).transferFrom(address(0), user, lidontAmount), "LIDONT transfer failed");
        require(rocketEther.transfer(user, rETHMinted), "rETH transfer failed");
        emit Output(user, rETHMinted, lidontAmount);
    }
}