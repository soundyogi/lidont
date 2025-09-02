# Output Pipes Upgrade Plan: OpenZeppelin Integration & New Variations

## Executive Summary

This document outlines a comprehensive plan to upgrade Lidont's output pipe system using OpenZeppelin's battle-tested contract library. The upgrade will transform existing pipes into ERC4626-compliant tokenized vaults and introduce new DeFi integration pipes, creating a modular and extensible ecosystem.

## Table of Contents

1. [Overview](#overview)
2. [Phase 1: Upgrade Existing Pipes](#phase-1-upgrade-existing-pipes)
3. [Phase 2: New Pipe Variations](#phase-2-new-pipe-variations)
4. [Phase 3: Common Infrastructure](#phase-3-common-infrastructure)
5. [Implementation Strategy](#implementation-strategy)
6. [Migration Plan](#migration-plan)
7. [Security Considerations](#security-considerations)
8. [Benefits](#benefits)

## Overview

### Current State
- **ETH-pipe.sol**: Custom staking implementation with bond value mechanism
- **rETH-pipe.sol**: Dual reward system (LIDONT + RPL) with Rocket Pool integration
- **Architecture**: Custom implementations without standardized interfaces

### Target State
- **Standardized Vaults**: All pipes implement ERC4626 tokenized vault standard
- **Battle-tested Security**: Leverage OpenZeppelin's audited contracts
- **Modular Design**: Easy to add new pipe variations
- **Enhanced Features**: Emergency pausing, access control, upgradability

## Phase 1: Upgrade Existing Pipes

### 1.1 ETH-pipe.sol → ERC4626 Tokenized Vault

#### Architecture Overview
```solidity
contract ETHPipeV2 is ERC4626, ReentrancyGuard, Pausable, AccessControl {
    // Inherits standardized vault mechanics from OpenZeppelin
}
```

#### Key Changes
1. **Vault Mechanics**
   - Replace custom staking with ERC4626's standardized functions
   - `stake()` → `deposit()` and `mint()`
   - `unstake()` → `withdraw()` and `redeem()`
   - Bond value mechanism → ERC4626's share price calculation

2. **ETH Handling**
   - Wrap ETH to WETH internally for ERC4626 compliance
   - Maintain `receiveETH()` interface for withdrawler compatibility
   - Handle ETH/WETH conversions transparently

3. **Reward Distribution**
   - Use `_beforeTokenTransfer` hook for updating rewards
   - Implement `totalAssets()` to include pending LIDONT rewards
   - Maintain compatibility with existing reward mechanism

4. **Security Enhancements**
   - OpenZeppelin's `ReentrancyGuard` instead of custom implementation
   - `Pausable` for emergency stops
   - `AccessControl` for admin functions

### 1.2 rETH-pipe.sol → Dual-Asset ERC4626 Vault

#### Architecture Overview
```solidity
contract RETHPipeV2 is ERC4626, ReentrancyGuard, Pausable, AccessControl {
    // Primary: ERC4626 for rETH shares
    // Secondary: Custom dual-reward tracking
}
```

#### Implementation Strategy
1. **Primary Vault (rETH)**
   - ERC4626 manages rETH as the underlying asset
   - Shares represent staked rETH positions
   - Standard deposit/withdraw for rETH

2. **Dual Reward System**
   - Overlay custom reward tracking for LIDONT + RPL
   - Separate accounting for each reward token
   - Maintain existing bond value calculations

3. **Rocket Pool Integration**
   - Keep existing swap router functionality
   - Use OpenZeppelin's `SafeERC20` for token operations
   - Implement slippage protection

## Phase 2: New Pipe Variations

### 2.1 UniswapV3-LP-pipe.sol

**Purpose**: Convert ETH to concentrated liquidity positions

**Key Features**:
- Creates LP positions in ETH/USDC or ETH/stETH pools
- Auto-compounds trading fees
- Issues ERC4626 shares representing LP value
- LIDONT rewards on top of LP fees

**OpenZeppelin Components**:
- `ERC4626`: Share tokenization
- `ERC721Holder`: NFT position management
- `Multicall`: Batch operations
- `Math`: Liquidity calculations

### 2.2 stETH-accumulator-pipe.sol

**Purpose**: Maximize stETH staking yields

**Key Features**:
- Converts ETH → stETH via Lido
- Accumulates rebasing rewards
- Issues non-rebasing wrapped shares
- Compounds LIDONT + stETH rewards

**OpenZeppelin Components**:
- `ERC4626`: Non-rebasing share token
- `PullPayment`: Reward distribution
- `Math`: Rebasing calculations

### 2.3 Curve-3pool-pipe.sol

**Purpose**: Stable liquidity provision

**Key Features**:
- ETH → DAI/USDC/USDT → Curve 3pool
- Manages rebalancing and slippage
- Triple rewards: Fees + CRV + LIDONT

**OpenZeppelin Components**:
- `ERC4626`: LP share wrapper
- `ERC20Snapshot`: Point-in-time balances
- `TimelockController`: Strategy updates

### 2.4 Balancer-weighted-pipe.sol

**Purpose**: Diversified portfolio exposure

**Key Features**:
- Creates weighted pools (80/20, 60/40)
- Automatic rebalancing
- BAL + LIDONT rewards

**OpenZeppelin Components**:
- `ERC4626`: Portfolio shares
- `Governor`: Weight governance
- `AccessControlEnumerable`: Role management

### 2.5 Compound-lending-pipe.sol

**Purpose**: Interest-bearing ETH lending

**Key Features**:
- ETH → WETH → cETH/aETH
- Compounds lending interest
- COMP/AAVE + LIDONT rewards

**OpenZeppelin Components**:
- `ERC4626`: Interest-bearing shares
- `ERC20Votes`: Governance participation
- `Initializable`: Upgradeable proxy

## Phase 3: Common Infrastructure

### 3.1 Base Contract Architecture

```solidity
// Base contract for all pipes
abstract contract BasePipe is ERC4626, ReentrancyGuard, Pausable, AccessControl {
    IWithdrawler public immutable withdrawler;
    IERC20 public immutable lidont;
    
    // Common receiveETH interface
    function receiveETH(address user, bytes calldata data) external payable;
    
    // LIDONT reward distribution
    function _distributeRewards() internal virtual;
    
    // Emergency functions
    function pause() external onlyRole(PAUSER_ROLE);
    function unpause() external onlyRole(ADMIN_ROLE);
}

// Extended base for multi-reward pipes
abstract contract MultiRewardPipe is BasePipe {
    struct RewardToken {
        IERC20 token;
        uint256 rewardPerShare;
        uint256 lastUpdateTime;
    }
    
    mapping(address => RewardToken) public rewardTokens;
    
    // Multi-token reward distribution
    function _updateRewards(address token) internal virtual;
    function claimRewards(address[] calldata tokens) external;
}
```

### 3.2 Factory Pattern

```solidity
contract PipeFactory is Ownable {
    using Clones for address;
    
    mapping(string => address) public implementations;
    
    // Deploy new pipe instance
    function deployPipe(
        string memory pipeType,
        bytes memory initData
    ) external returns (address) {
        address implementation = implementations[pipeType];
        require(implementation != address(0), "Unknown pipe type");
        
        address clone = implementation.clone();
        (bool success,) = clone.call(initData);
        require(success, "Initialization failed");
        
        return clone;
    }
}
```

### 3.3 Security Module

```solidity
contract PipeSecurity {
    using SafeERC20 for IERC20;
    using Address for address payable;
    
    // Rescue functions for stuck tokens
    function rescueTokens(IERC20 token, uint256 amount) external onlyOwner {
        token.safeTransfer(owner(), amount);
    }
    
    // Rescue stuck ETH
    function rescueETH(uint256 amount) external onlyOwner {
        payable(owner()).sendValue(amount);
    }
}
```

## Implementation Strategy

### Phase 1: Foundation (Week 1-2)
1. **Base Contracts**
   - [ ] Implement `BasePipe` abstract contract
   - [ ] Create `MultiRewardPipe` extension
   - [ ] Add comprehensive test suite

2. **Security Infrastructure**
   - [ ] Integrate OpenZeppelin contracts
   - [ ] Implement access control roles
   - [ ] Add emergency pause functionality

### Phase 2: Existing Pipe Migration (Week 3-4)
1. **ETH-pipe Migration**
   - [ ] Implement ERC4626 wrapper
   - [ ] Migrate bond value to share price
   - [ ] Create migration function

2. **rETH-pipe Migration**
   - [ ] Implement dual-reward ERC4626
   - [ ] Maintain Rocket Pool integration
   - [ ] Test backward compatibility

### Phase 3: New Pipes (Week 5-7)
1. **Simple Pipes First**
   - [ ] stETH-accumulator-pipe
   - [ ] Compound-lending-pipe

2. **Complex DeFi Integrations**
   - [ ] UniswapV3-LP-pipe
   - [ ] Curve-3pool-pipe
   - [ ] Balancer-weighted-pipe

### Phase 4: Testing & Deployment (Week 8)
1. **Comprehensive Testing**
   - [ ] Unit tests for each pipe
   - [ ] Integration tests with withdrawler
   - [ ] Mainnet fork testing

2. **Deployment Strategy**
   - [ ] Deploy factory contract
   - [ ] Deploy pipe implementations
   - [ ] Enable in withdrawler

## Migration Plan

### User Migration Process
1. **Announcement Period** (2 weeks)
   - Communicate upgrade benefits
   - Provide migration guides
   - Offer incentives for early migration

2. **Migration Window** (4 weeks)
   - Deploy new pipes alongside old ones
   - One-click migration function
   - Maintain old pipe functionality

3. **Deprecation** (After 6 weeks)
   - Disable new deposits to old pipes
   - Allow withdrawals only
   - Final migration deadline

### Technical Migration

```solidity
contract MigrationHelper {
    function migrateFromV1(address oldPipe, address newPipe) external {
        // 1. Calculate user's share in old pipe
        uint256 oldShares = IOldPipe(oldPipe).stakes(msg.sender).amount;
        uint256 pendingRewards = IOldPipe(oldPipe).pendingRewards(msg.sender);
        
        // 2. Withdraw from old pipe
        IOldPipe(oldPipe).unstake(oldShares);
        
        // 3. Deposit to new pipe
        uint256 assets = oldShares; // Adjust for any conversion
        IERC4626(newPipe).deposit(assets, msg.sender);
        
        // 4. Transfer pending rewards
        if (pendingRewards > 0) {
            // Handle reward migration
        }
    }
}
```

## Security Considerations

### Audit Requirements
1. **Code Review**
   - Internal review of all new contracts
   - Focus on integration points
   - Verify OpenZeppelin usage

2. **Testing Coverage**
   - 100% line coverage for critical functions
   - Fuzzing for mathematical operations
   - Invariant testing for vault mechanics

3. **External Audit**
   - Professional audit before mainnet
   - Focus on:
     - ERC4626 compliance
     - Reward calculation accuracy
     - Integration security

### Risk Mitigation
1. **Gradual Rollout**
   - Start with ETH-pipe (simplest)
   - Monitor for issues
   - Proceed with complex pipes

2. **Emergency Procedures**
   - Pause functionality on all pipes
   - Admin rescue functions
   - Clear incident response plan

3. **Monitoring**
   - Real-time alerts for anomalies
   - Daily health checks
   - User balance tracking

## Benefits

### For Users
1. **Standardization**: Familiar ERC4626 interface
2. **Composability**: Easy integration with DeFi
3. **Security**: Battle-tested OpenZeppelin code
4. **Flexibility**: Multiple yield strategies

### For Protocol
1. **Modularity**: Easy to add new pipes
2. **Maintainability**: Standardized codebase
3. **Security**: Reduced attack surface
4. **Growth**: Attractive to integrators

### For Developers
1. **Clear Standards**: ERC4626 documentation
2. **Reusable Code**: OpenZeppelin libraries
3. **Testing Tools**: Existing test suites
4. **Community**: Wide ecosystem support

## Conclusion

This upgrade transforms Lidont's output pipes into a modern, secure, and extensible DeFi primitive. By leveraging OpenZeppelin's proven contracts and the ERC4626 standard, we create a foundation for sustainable growth while maintaining the unique features that make Lidont valuable.

The modular design allows for rapid innovation in yield strategies while the standardized interface ensures broad compatibility with the DeFi ecosystem. This positions Lidont as a leader in ETH staking derivatives and yield optimization.

## Appendix A: Contract Interfaces

### BasePipe Interface
```solidity
interface IBasePipe is IERC4626 {
    function receiveETH(address user, bytes calldata data) external payable;
    function receiveReward(address token, address from, uint256 amount) external;
    function pause() external;
    function unpause() external;
}
```

### Withdrawler Compatibility
```solidity
interface IOutputPipe {
    function receiveETH(address who, bytes calldata data) external payable;
    function receiveReward(address token, address from, uint256 amount) external;
}
```

## Appendix B: Timeline

| Week | Phase | Deliverables |
|------|-------|--------------|
| 1-2  | Foundation | Base contracts, tests |
| 3-4  | Migration | ETH-pipe V2, rETH-pipe V2 |
| 5-6  | New Pipes | 3 new pipe implementations |
| 7    | Integration | Factory, migration helper |
| 8    | Testing | Audit prep, deployment |

## Appendix C: Gas Optimization Opportunities

1. **Batch Operations**: Use Multicall for multiple actions
2. **Storage Packing**: Optimize struct layouts
3. **Immutable Variables**: Use for fixed addresses
4. **Custom Errors**: Replace require strings
5. **Transient Storage**: Future upgrade to 0.8.28+