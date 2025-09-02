# Gas Optimization Opportunities for Lidont Solidity Contracts

## Overview
This document outlines gas optimization opportunities identified during the QA review. These optimizations are not critical for security but could significantly reduce transaction costs.

## 1. Storage Layout Optimization

### Current Issue
Storage variables are not optimally packed, leading to unnecessary SSTORE/SLOAD operations.

### Opportunity
Reorganize storage variables to pack them into 32-byte slots.

### Example: withdrawler.sol
```solidity
// Current (inefficient)
address public admin;
address public newMinter;
mapping(address => uint256) public outputIndex;
address[] public outputPipes;
uint256 public emissionPerBlock;

// Optimized (pack admin and newMinter in same slot)
address public admin;           // slot 0: 20 bytes
address public newMinter;       // slot 0: 20 bytes (12 bytes free)
uint256 public emissionPerBlock; // slot 1: 32 bytes
mapping(address => uint256) public outputIndex; // slot 2+
address[] public outputPipes;   // dynamic storage
```

**Estimated Savings**: ~2,100 gas per transaction involving both admin operations

## 2. Cache Array Length in Memory

### Current Issue
Multiple reads of array length from storage in loops.

### Opportunity
Cache the length in a local variable.

### Example: withdrawler.sol
```solidity
// Current (inefficient)
function _updatePendingRewards() internal {
    for (uint256 i = 0; i < outputPipes.length; i++) {
        _updatePendingRewardsFor(outputPipes[i]);
    }
}

// Optimized
function _updatePendingRewards() internal {
    uint256 length = outputPipes.length; // Cache length
    for (uint256 i = 0; i < length; i++) {
        _updatePendingRewardsFor(outputPipes[i]);
    }
}
```

**Estimated Savings**: ~100 gas per iteration after the first

## 3. Use Immutable for Constants

### Current Issue
Some values that never change are stored as regular state variables.

### Opportunity
Convert deployment-time constants to immutable variables.

### Example: ETH-pipe.sol
```solidity
// Could add more immutables for values set in constructor
// that never change, reducing SLOAD costs
```

**Estimated Savings**: ~2,000 gas per read operation

## 4. Optimize Struct Packing

### Current Issue
Structs not optimally packed for storage.

### Opportunity
Reorder struct members to minimize storage slots.

### Example: withdrawler.sol DepositData
```solidity
// Current
struct DepositData {
    uint256 stETH;      // slot 0
    uint256 requestId;  // slot 1
    uint256 ETH;        // slot 2
    address outputPipe; // slot 3 (only uses 20 bytes)
}

// Optimized
struct DepositData {
    uint256 stETH;      // slot 0
    uint256 requestId;  // slot 1
    uint256 ETH;        // slot 2
    address outputPipe; // slot 3: 20 bytes
    uint96 reserved;    // slot 3: 12 bytes (for future use)
}
```

## 5. Batch Operations

### Current Issue
Multiple individual operations that could be batched.

### Opportunity
Add batch functions for common operations.

### Example: Add batch claim function
```solidity
function batchClaim(bytes[] calldata data) external returns (uint256[] memory) {
    uint256[] memory amounts = new uint256[](data.length);
    for (uint256 i = 0; i < data.length; i++) {
        amounts[i] = claim(data[i]);
    }
    return amounts;
}
```

**Estimated Savings**: ~5,000 gas per additional operation in batch

## 6. Use Custom Errors Throughout

### Current Issue
Some contracts still use string error messages.

### Opportunity
Replace all require statements with custom errors.

### Example
```solidity
// Current
require(amount > 0, "amount");

// Optimized
if (amount == 0) revert InvalidAmount();
```

**Estimated Savings**: ~200-500 gas per revert

## 7. Optimize Reward Calculations

### Current Issue
Repeated calculations in reward distribution.

### Opportunity
Cache intermediate results and avoid redundant operations.

### Example: rETH-pipe.sol
```solidity
// Cache totalBonds calculation once per reward distribution
uint256 totalBonds = totalStake / decimals;
// Reuse this value instead of recalculating
```

**Estimated Savings**: ~300 gas per calculation

## 8. Storage vs Memory Trade-offs

### Current Issue
Some data read multiple times from storage.

### Opportunity
Load frequently accessed storage into memory at function start.

### Example
```solidity
function processDeposit(address user) external {
    DepositData memory deposit = deposits[user]; // Load once
    // Use deposit.field instead of deposits[user].field
}
```

**Estimated Savings**: ~800 gas per additional storage read avoided

## 9. Event Optimization

### Current Issue
Some events emit redundant data.

### Opportunity
Remove redundant indexed parameters when not needed for filtering.

### Example
```solidity
// If you don't need to filter by oldBondValue
event Receive(uint256 indexed amount, uint256 newBondValue);
```

**Estimated Savings**: ~375 gas per removed indexed parameter

## 10. Short-Circuit Evaluations

### Current Issue
Some conditions could benefit from short-circuit optimization.

### Opportunity
Order conditions from least to most expensive.

### Example
```solidity
// Check simple conditions first
if (amount == 0 || amount > MAX_AMOUNT || complexCheck()) {
    revert InvalidAmount();
}
```

## Total Estimated Savings

For a typical user transaction:
- Simple transaction: 2,000-5,000 gas
- Complex transaction with multiple operations: 5,000-15,000 gas
- Batch operations: 20,000+ gas saved

## Implementation Priority

1. **High Impact, Low Effort**: Custom errors, caching array lengths
2. **High Impact, Medium Effort**: Storage layout optimization, struct packing
3. **Medium Impact, Low Effort**: Short-circuit evaluations, event optimization
4. **Future Considerations**: Batch operations, advanced storage patterns

## Note
These optimizations should be implemented carefully with thorough testing to ensure no functionality is broken. Gas savings are estimates and actual savings may vary based on network conditions and usage patterns.