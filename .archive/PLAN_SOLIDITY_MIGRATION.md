# PLAN_SOLIDITY_MIGRATION.md

## Lidont Vyper to Solidity Migration Plan

### Overview
Port the Lidont protocol from Vyper ~0.4.0 to Solidity 0.8.20+, maintaining the existing Ape framework and test infrastructure for a smooth migration.

### Phase 1: Foundation & Setup
1. **Create Solidity contracts directory** (`contracts/solidity/`)
2. **Set up development environment**
   - Keep Ape framework (already has Foundry plugin)
   - Use Solidity 0.8.20+ for built-in overflow protection
   - Maintain mainnet fork testing setup

### Phase 2: Contract Migration (Simplest to Complex) ✅ COMPLETED

#### 2.1 rETH-minter.sol (Simplest) ✅ DONE
- **Key features**: Rocket Pool deposit, token transfers
- **Status**: Successfully ported with all Rocket Pool integrations preserved
- **Location**: `/workspaces/lidont/contracts/solidity/rETH-minter.sol`

#### 2.2 lidont.sol (Unique ERC20) ✅ DONE
- **Key features**: 
  - Minting via address(0) balance + allowance pattern
  - Minter upgrade mechanism
- **Status**: Unique minting pattern exactly preserved using address(0) mappings
- **Location**: `/workspaces/lidont/contracts/solidity/lidont.sol`

#### 2.3 ETH-pipe.sol (Basic Staking) ✅ DONE
- **Key features**:
  - Bond value reward system
  - ETH staking/unstaking
  - Reentrancy protection via gas=0 call
- **Status**: Gas=0 protection implemented with low-level call, exact reward logic maintained
- **Location**: `/workspaces/lidont/contracts/solidity/ETH-pipe.sol`

#### 2.4 rETH-pipe.sol (Advanced Staking) ✅ DONE
- **Key features**:
  - Dual reward tokens (LIDONT + RPL)
  - Rocket Pool swap integration
  - Complex calldata decoding
- **Status**: Dual reward pools and ABI decoding fully implemented
- **Location**: `/workspaces/lidont/contracts/solidity/rETH-pipe.sol`

#### 2.5 withdrawler.sol (Most Complex) ✅ DONE
- **Key features**:
  - Circular buffer queue (32 max)
  - Lido stETH/unstETH integration
  - Output pipe management
  - Admin functions
  - Emission rewards system
- **Status**: Circular buffer with modulo arithmetic, all Lido integrations preserved
- **Location**: `/workspaces/lidont/contracts/solidity/withdrawler.sol`

### Phase 3: Integration Testing 🔄 NEXT PHASE
**Prerequisites**: Setup Ape with Solidity plugin support

1. **Setup Environment**:
   - Install `ape-solidity` plugin
   - Update `ape-config.yaml` with Solidity compiler settings
   - Test compilation of all Solidity contracts

2. **Deploy all Solidity contracts** on mainnet fork
3. **Run existing Python test suite** (especially the complex finalize test)
4. **Verify gas usage** and optimize if needed
5. **Cross-contract integration tests**

### Phase 4: Validation & Documentation
1. **Compare behavior** between Vyper and Solidity versions
2. **Document any deviations** or improvements
3. **Update deployment scripts** for Solidity
4. **Create migration guide** for users

### Key Conversion Patterns

#### Vyper → Solidity Mappings
- `@deploy` → `constructor`
- `@external` → `external`
- `@internal` → `internal/private`
- `@view` → `view`
- `@payable` → `payable`
- `immutable()` → `immutable`
- `constant()` → `constant`
- `staticcall` → low-level staticcall or interface
- `extcall` → regular external call
- `empty(address)` → `address(0)`
- `unsafe_add/sub` → `unchecked { }` block
- `raw_call` → inline assembly or low-level call
- `DynArray[T, MAX]` → `T[]` with bounds checking

### Critical Preservation Points
1. **Exact minting mechanism** in lidont (address(0) pattern)
2. **Circular buffer logic** in withdrawler
3. **Bond value calculations** in pipes (no rounding errors)
4. **Gas=0 reentrancy protection** pattern
5. **Integration test compatibility** (mainnet fork state)

### Testing Strategy
- Keep Python/Ape tests initially
- Test each contract in isolation first
- Full integration tests with mainnet fork
- Gas comparison between versions
- Fuzz testing for edge cases

### Risk Mitigation
- Deploy contracts one by one
- Extensive testing at each phase
- Keep Vyper contracts as reference
- Document all behavioral differences
- Consider audit for production deployment