# CommitmentIndex

A reputation oracle smart contract for the Stacks blockchain that tracks commitment behavior through time-locked positions. The system rewards long-term commitment and penalizes early exits using a time-lock weighted scoring mechanism.

## Overview

CommitmentIndex provides an on-chain reputation system that measures user commitment through locked positions. Users create positions with specified amounts and durations, earning reputation scores based on how long they maintain their commitments. The contract implements an early exit penalty system that redistributes value to a penalty pool, incentivizing users to honor their commitments.

## Features

- **Time-Locked Positions**: Create commitment positions with customizable amounts and lock durations
- **Reputation Scoring**: Time-weighted scoring system that rewards longer commitment periods
- **Early Exit Penalties**: 50% penalty for exiting positions before the lock period expires
- **Position Extension**: Extend existing position durations without creating new positions
- **Compound Participation**: Roll over completed positions into new ones with a 5% compound bonus
- **Penalty Pool**: Redistributes early exit penalties through admin-controlled distribution
- **Transparent Metrics**: Real-time tracking of user reputation, position status, and global statistics

## Technical Specifications

### Blockchain Platform
- **Network**: Stacks Blockchain
- **Language**: Clarity (Version 3)
- **Epoch**: Latest

### Key Parameters

| Parameter | Value | Description |
|-----------|-------|-------------|
| Minimum Lock Duration | 144 blocks | Approximately 1 day |
| Early Exit Penalty | 50% | Percentage of position amount |
| Base Score Multiplier | 10000 | Basis points (1x = 10000) |
| Time Bonus | 500 per month | 5% additional score per 30 days |
| Compound Bonus | 5% | Bonus applied when compounding positions |
| Block Estimation | ~4320 blocks/month | Approximately 30 days |

### Data Structures

#### Position Map
```clarity
{
    user: principal,
    position-id: uint
}
```

Stores:
- `amount`: Committed amount in position
- `lock-start`: Block height when position was created
- `lock-end`: Block height when lock period expires
- `duration`: Total lock duration in blocks
- `active`: Whether position is currently active
- `exit-block`: Block height when position was exited (0 if active)
- `early-exit`: Boolean indicating if position was exited early

#### Reputation Scores Map
```clarity
principal -> {
    total-score: uint,
    completed-positions: uint,
    early-exits: uint,
    total-commitment-time: uint,
    last-updated: uint
}
```

#### Global Variables
- `total-positions`: Total number of positions created
- `total-commitments`: Total amount committed across all positions
- `penalty-pool`: Accumulated penalties from early exits

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) - Clarity runtime and development tool
- Node.js (v14 or higher)
- Stacks CLI (optional, for deployment)

### Setup

1. Clone the repository:
```bash
git clone <repository-url>
cd CommitmentIndex
```

2. Navigate to the contract directory:
```bash
cd CommitmentIndex_contract
```

3. Install dependencies:
```bash
npm install
```

4. Verify the contract:
```bash
clarinet check
```

5. Run tests (if available):
```bash
clarinet test
```

## Usage Examples

### Creating a Position

Create a new commitment position with a specified amount and duration:

```clarity
;; Create a position with 1000 units locked for 30 days (~4320 blocks)
(contract-call? .CommitmentIndex create-position u1000 u4320)
;; Returns: (ok u1) - the position ID
```

### Checking Position Status

Query the current status of a position:

```clarity
;; Get position details
(contract-call? .CommitmentIndex get-position tx-sender u1)

;; Check if position can be exited
(contract-call? .CommitmentIndex can-exit-position tx-sender u1)

;; Get time-weighted score
(contract-call? .CommitmentIndex get-time-weighted-score tx-sender u1)
```

### Exiting a Position

Exit a position (applies penalty if exited early):

```clarity
;; Exit position with ID 1
(contract-call? .CommitmentIndex exit-position u1)
;; Returns: {exited: true, early-exit: bool, penalty: uint, time-held: uint}
```

### Extending a Position

Extend an active position's lock duration:

```clarity
;; Extend position 1 by 2160 blocks (~15 days)
(contract-call? .CommitmentIndex extend-position u1 u2160)
;; Returns: (ok new-lock-end-block)
```

### Compounding Positions

Roll over a completed position into a new one with a bonus:

```clarity
;; Compound position 1 into a new position with 60-day duration
(contract-call? .CommitmentIndex compound-position u1 u8640)
;; Returns: {old-position: u1, new-position: u2, bonus: uint}
```

### Checking Reputation

View a user's reputation score:

```clarity
;; Get reputation for a specific user
(contract-call? .CommitmentIndex get-reputation 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
```

### Viewing Global Statistics

Get contract-wide statistics:

```clarity
;; Get global stats
(contract-call? .CommitmentIndex get-stats)
;; Returns: {total-positions: uint, total-commitments: uint, penalty-pool: uint}
```

## Contract Functions Documentation

### Public Functions

#### `create-position`
**Signature**: `(amount uint) (duration uint) -> (response uint uint)`

Creates a new commitment position for the caller.

**Parameters**:
- `amount`: The amount to commit (must be > 0)
- `duration`: Lock duration in blocks (must be >= 144)

**Returns**: Position ID on success

**Errors**:
- `err-invalid-amount` (u105): Amount is zero
- `err-invalid-duration` (u103): Duration is less than minimum

---

#### `exit-position`
**Signature**: `(position-id uint) -> (response {exited: bool, early-exit: bool, penalty: uint, time-held: uint} uint)`

Exits an active position. Applies 50% penalty if exited before lock expiration.

**Parameters**:
- `position-id`: ID of the position to exit

**Returns**: Exit details including penalty amount and time held

**Errors**:
- `err-not-found` (u101): Position does not exist
- `err-position-locked` (u104): Position is not active

---

#### `extend-position`
**Signature**: `(position-id uint) (additional-duration uint) -> (response uint uint)`

Extends the lock duration of an active position.

**Parameters**:
- `position-id`: ID of the position to extend
- `additional-duration`: Additional blocks to add to lock duration

**Returns**: New lock-end block height

**Errors**:
- `err-not-found` (u101): Position does not exist
- `err-position-locked` (u104): Position is not active
- `err-invalid-duration` (u103): Additional duration is zero

---

#### `compound-position`
**Signature**: `(old-position-id uint) (new-duration uint) -> (response {old-position: uint, new-position: uint, bonus: uint} uint)`

Rolls over a completed position into a new position with a 5% bonus.

**Parameters**:
- `old-position-id`: ID of the completed position to compound
- `new-duration`: Duration for the new position in blocks

**Returns**: Details about old position, new position, and bonus amount

**Errors**:
- `err-not-found` (u101): Position does not exist
- `err-position-locked` (u104): Position is not complete or not active
- `err-invalid-duration` (u103): New duration is less than minimum

---

#### `distribute-penalty-pool`
**Signature**: `(recipient principal) (amount uint) -> (response bool uint)`

Owner-only function to distribute accumulated penalties from the penalty pool.

**Parameters**:
- `recipient`: Principal to receive the distribution
- `amount`: Amount to distribute

**Returns**: `true` on success

**Errors**:
- `err-owner-only` (u100): Caller is not the contract owner
- `err-invalid-amount` (u105): Amount exceeds available penalty pool

### Read-Only Functions

#### `get-position`
Returns position details for a specific user and position ID.

#### `get-reputation`
Returns reputation score details for a user.

#### `get-user-position-count`
Returns the total number of positions created by a user.

#### `get-penalty-pool`
Returns the current balance of the penalty pool.

#### `calculate-commitment-score`
Calculates the theoretical commitment score for a given amount and duration.

#### `get-time-weighted-score`
Returns time-elapsed, progress percentage, and completion status for a position.

#### `can-exit-position`
Checks if a position can be exited and whether it would incur a penalty.

#### `calculate-penalty`
Calculates the penalty amount for a given position amount.

#### `get-stats`
Returns global statistics including total positions, commitments, and penalty pool.

## Deployment Guide

### Local Deployment (Devnet)

1. Start Clarinet console:
```bash
clarinet console
```

2. Deploy the contract:
```clarity
(contract-call? .CommitmentIndex create-position u1000 u4320)
```

### Testnet Deployment

1. Configure your testnet settings in `settings/Testnet.toml`

2. Deploy using Clarinet:
```bash
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. Update `settings/Mainnet.toml` with your deployment configuration

2. Verify contract thoroughly:
```bash
clarinet check
clarinet test
```

3. Deploy to mainnet:
```bash
clarinet deployments apply --mainnet
```

**Warning**: Ensure all tests pass and conduct a security audit before mainnet deployment.

## Security Considerations

### Contract Owner Privileges

The contract owner has the following privileged functions:
- `distribute-penalty-pool`: Can distribute accumulated penalties

**Recommendation**: Use a multi-signature wallet or DAO for contract ownership to prevent single-point-of-failure.

### Key Security Features

1. **Input Validation**: All public functions validate inputs before execution
2. **Access Control**: Owner-only functions are protected with `is-eq` checks
3. **State Consistency**: Position state changes are atomic and properly sequenced
4. **No Reentrancy**: Contract follows check-effects pattern

### Potential Risks

1. **Owner Centralization**: Contract owner controls penalty pool distribution
2. **Permanent Locks**: No emergency exit mechanism for positions
3. **Score Manipulation**: Users could create multiple small positions instead of one large position
4. **No Token Integration**: Contract tracks amounts but doesn't handle actual token transfers

### Audit Recommendations

Before production use, consider:
- Professional security audit by Clarity experts
- Formal verification of scoring calculations
- Testing with edge cases (maximum values, zero values, etc.)
- Integration testing with actual token transfers
- Review of economic incentives and game theory implications

## Score Calculation

The reputation score is calculated using a time-weighted formula:

```
Base Score = (Amount * Time Held * Multiplier) / 10000
```

Where:
- **Time Multiplier** = Base Multiplier (10000) + (Months Held * 500)
- **Months** = Duration / 4320 blocks
- **Early Exit Adjustment**: Score is halved if position is exited early

### Example Calculations

**Scenario 1**: 1000 units locked for 30 days, held to completion
- Time held: 4320 blocks (1 month)
- Multiplier: 10000 + (1 * 500) = 10500
- Score: (1000 * 4320 * 10500) / 10000 = 4,536,000

**Scenario 2**: 1000 units locked for 60 days, exited early at 30 days
- Time held: 4320 blocks
- Multiplier: 10000 + (1 * 500) = 10500
- Base score: 4,536,000
- Early exit penalty: 4,536,000 / 2 = 2,268,000
- Penalty pool contribution: 50% of 1000 = 500 units

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | `err-owner-only` | Function can only be called by contract owner |
| u101 | `err-not-found` | Position does not exist |
| u102 | `err-already-exists` | Resource already exists |
| u103 | `err-invalid-duration` | Duration is invalid or below minimum |
| u104 | `err-position-locked` | Position is not in valid state for operation |
| u105 | `err-invalid-amount` | Amount is invalid or zero |
| u106 | `err-early-exit` | Position is being exited early |

## Integration Guide

### For dApp Developers

To integrate CommitmentIndex into your application:

1. **Check User Reputation**:
```javascript
const reputation = await contract.callReadOnly('get-reputation', [userPrincipal]);
```

2. **Monitor Position Status**:
```javascript
const position = await contract.callReadOnly('get-position', [userPrincipal, positionId]);
const canExit = await contract.callReadOnly('can-exit-position', [userPrincipal, positionId]);
```

3. **Calculate Expected Scores**:
```javascript
const expectedScore = await contract.callReadOnly('calculate-commitment-score', [amount, duration]);
```

### For Smart Contracts

Other contracts can query CommitmentIndex for reputation-based logic:

```clarity
;; Check if user meets reputation threshold
(define-read-only (meets-reputation-threshold (user principal))
    (match (contract-call? .CommitmentIndex get-reputation user)
        rep (>= (get total-score rep) u1000000)
        false
    )
)
```

## Roadmap

Potential future enhancements:
- Integration with actual token standards (SIP-010)
- Multi-asset support
- Reputation-based rewards distribution
- Delegation and voting power based on reputation
- Emergency withdrawal mechanisms with configurable penalties
- DAO-controlled parameter adjustments

## License

Please refer to the project license file for licensing information.

## Contributing

Contributions are welcome. Please submit pull requests or open issues for bugs and feature requests.

## Contact

For questions or support, please open an issue in the repository.

---

**Disclaimer**: This smart contract is provided as-is. Users should conduct their own security audits and understand the risks before deploying or interacting with the contract on mainnet.
