// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IMinter {
    function newMinter() external view returns (address);
}

/**
 * @title Lidont
 * @author Lidont Protocol
 * @notice ERC20 reward token with a unique minting mechanism via address(0) allowance
 * @dev Implements a novel minting pattern where tokens are minted to address(0) and then transferred via allowance
 */
contract Lidont {
    string public constant name = "Lidont: Move Stake into the Vampire";
    string public constant symbol = "LIDONT";
    uint8 public constant decimals = 18;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    IMinter public minter;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Mint(uint256 indexed amount, address indexed recipient);

    /**
     * @notice Initializes the Lidont token contract
     * @param _minter Address of the initial minter contract (typically the Withdrawler)
     * @dev The minter address cannot be zero
     */
    constructor(address _minter) {
        require(_minter != address(0), "minter cannot be zero address");
        minter = IMinter(_minter);
    }

    /**
     * @notice Updates the minter contract if a new one is available
     * @dev Calls newMinter() on the current minter to check for upgrades
     */
    function setMinter() external {
        address m = minter.newMinter();
        if (m != address(0)) {
            minter = IMinter(m);
        }
    }

    function _transfer(address _from, address _to, uint256 _amount) internal returns (bool) {
        uint256 balanceFrom = balanceOf[_from];
        if (balanceFrom < _amount) {
            return false;
        }
        unchecked {
            balanceOf[_from] = balanceFrom - _amount;
        }
        balanceOf[_to] = balanceOf[_to] + _amount;
        emit Transfer(_from, _to, _amount);
        return true;
    }

    function transfer(address _to, uint256 _value) external returns (bool) {
        return _transfer(msg.sender, _to, _value);
    }

    function _approve(address _owner, address _spender, uint256 _value) internal returns (bool) {
        allowance[_owner][_spender] = _value;
        emit Approval(_owner, _spender, _value);
        return true;
    }

    function approve(address _spender, uint256 _value) external returns (bool) {
        return _approve(msg.sender, _spender, _value);
    }

    function transferFrom(address _from, address _to, uint256 _value) external returns (bool) {
        // Prevent unauthorized minting via address(0) transferFrom
        if (_from == address(0)) {
            require(msg.sender == address(minter), "only minter can transfer from address(0)");
        }
        
        uint256 allowanceFrom = allowance[_from][msg.sender];
        if (allowanceFrom < _value) {
            return false;
        }
        bool transferred = _transfer(_from, _to, _value);
        if (transferred) {
            unchecked {
                allowance[_from][msg.sender] = allowanceFrom - _value;
            }
        }
        return transferred;
    }

    /**
     * @notice Mints new LIDONT tokens using the unique address(0) allowance mechanism
     * @param amount The amount of tokens to mint
     * @param recipient The address that will receive allowance to transfer the minted tokens
     * @dev Only the minter contract can call this function. Tokens are minted to address(0) with allowance to recipient
     */
    function mint(uint256 amount, address recipient) external {
        require(msg.sender == address(minter), "auth");
        totalSupply += amount;
        balanceOf[address(0)] += amount;
        allowance[address(0)][recipient] += amount;
        emit Mint(amount, recipient);
    }
}