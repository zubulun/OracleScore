# OracleScore

A decentralized oracle reputation system built on the Stacks blockchain using Clarity smart contracts. OracleScore measures and tracks oracle feed accuracy, uptime reliability, and dispute resolution history through cryptographic proof verification and penalty escrow mechanisms.

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)
- [License](#license)

## Overview

OracleScore provides a comprehensive reputation framework for data oracles operating on the Stacks blockchain. The system enables transparent scoring of oracle providers based on three key metrics:

1. **Feed Accuracy** (40% weight) - Measures the correctness of data feeds submitted by oracles
2. **Uptime Score** (30% weight) - Tracks oracle availability and response times
3. **Dispute Resolution** (30% weight) - Evaluates oracle behavior in dispute scenarios

Oracles must maintain a minimum escrow balance to submit feeds, ensuring accountability through financial stake. Poor performance or lost disputes result in automatic escrow penalties.

## Features

### Oracle Registration and Management
- Self-service oracle registration with automatic profile creation
- Escrow deposit and withdrawal system with minimum balance requirements (1 STX)
- Automatic suspension for oracles falling below reputation threshold (score < 30)
- Administrative reinstatement capabilities for suspended oracles

### Feed Submission with Cryptographic Proofs
- Data feed submission with SHA-256 hash verification
- Proof hash attachment for feed authenticity verification
- Per-oracle feed counter and tracking
- Verification workflow through authorized verifiers

### Reputation Scoring System
- Weighted composite scoring algorithm
- Real-time score recalculation on feed verification and dispute resolution
- Individual component scores (accuracy, uptime, dispute) accessible via read-only functions
- Automatic status updates based on reputation thresholds

### Dispute Resolution Mechanism
- File disputes against oracle feeds with reason and evidence hashes
- Cooldown period between disputes (~24 hours / 144 blocks)
- Multi-verifier voting system on disputes
- Penalty transfer from oracle escrow to successful dispute reporters

### Uptime Monitoring
- Block-height based uptime record tracking
- Response time logging
- Verifier-recorded uptime checks

### Access Control
- Contract owner administration
- Authorized verifier system for feed verification and uptime recording
- Role-based function restrictions

## Technical Specifications

| Specification | Value |
|---------------|-------|
| Blockchain | Stacks |
| Language | Clarity |
| Version | 1.0.0 |
| Minimum Escrow | 1,000,000 microSTX (1 STX) |
| Suspension Threshold | Score below 30 |
| Dispute Cooldown | 144 blocks (~24 hours) |
| Max Disputes Before Review | 5 |

### Scoring Weights

| Metric | Weight |
|--------|--------|
| Accuracy | 40% |
| Uptime | 30% |
| Dispute Resolution | 30% |

### Status Codes

| Status | Code | Description |
|--------|------|-------------|
| Active | 1 | Oracle is operational and can submit feeds |
| Suspended | 2 | Oracle suspended due to low reputation |
| Removed | 3 | Oracle permanently removed from system |

### Dispute Status Codes

| Status | Code |
|--------|------|
| Pending | 1 |
| Resolved (Favor Oracle) | 2 |
| Resolved (Favor Reporter) | 3 |

### Error Codes

| Error | Code | Description |
|-------|------|-------------|
| ERR-NOT-AUTHORIZED | u100 | Caller lacks permission |
| ERR-ORACLE-NOT-FOUND | u101 | Oracle address not registered |
| ERR-ORACLE-ALREADY-EXISTS | u102 | Oracle already registered |
| ERR-INVALID-PROOF | u103 | Cryptographic proof invalid |
| ERR-INSUFFICIENT-ESCROW | u104 | Escrow below minimum |
| ERR-DISPUTE-NOT-FOUND | u105 | Dispute ID not found |
| ERR-DISPUTE-ALREADY-RESOLVED | u106 | Dispute already resolved |
| ERR-INVALID-SCORE | u107 | Invalid score value |
| ERR-FEED-NOT-FOUND | u108 | Feed ID not found |
| ERR-ORACLE-SUSPENDED | u109 | Oracle currently suspended |
| ERR-INVALID-AMOUNT | u110 | Invalid amount specified |
| ERR-COOLDOWN-ACTIVE | u111 | Dispute cooldown in effect |
| ERR-ALREADY-VOTED | u112 | Verifier already voted |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v1.0.0 or higher)
- [Node.js](https://nodejs.org/) (v16 or higher)
- [Stacks Wallet](https://www.hiro.so/wallet) for deployment

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-org/OracleScore.git
cd OracleScore
```

2. Install dependencies:
```bash
cd OracleScore_contract
npm install
```

3. Verify the Clarinet configuration:
```bash
clarinet check
```

4. Run tests:
```bash
npm test
```

Or using Clarinet directly:
```bash
clarinet test
```

## Usage Examples

### Register as an Oracle

```clarity
;; Any principal can register as an oracle
(contract-call? .OracleScore register-oracle)
```

### Deposit Escrow

```clarity
;; Deposit 10 STX (10,000,000 microSTX) as escrow
(contract-call? .OracleScore deposit-escrow u10000000)
```

### Submit a Data Feed

```clarity
;; Submit feed with data hash and proof hash
(contract-call? .OracleScore submit-feed
    0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef
    0xabcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890)
```

### File a Dispute

```clarity
;; File dispute against an oracle's feed
(contract-call? .OracleScore file-dispute
    'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7  ;; oracle address
    u1                                            ;; feed ID
    0x...                                         ;; reason hash
    0x...)                                        ;; evidence hash
```

### Query Oracle Reputation

```clarity
;; Get full oracle profile
(contract-call? .OracleScore get-oracle 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)

;; Get reputation score only
(contract-call? .OracleScore get-reputation-score 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)

;; Get detailed score breakdown
(contract-call? .OracleScore get-oracle-scores 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
```

### Verify Cryptographic Proof

```clarity
;; Verify that data-hash + proof-hash produces expected-hash
(contract-call? .OracleScore verify-proof
    0x...   ;; data-hash
    0x...   ;; proof-hash
    0x...)  ;; expected-hash (SHA-256 of concatenated hashes)
```

## Contract Functions

### Public Functions

#### Oracle Management

| Function | Parameters | Description |
|----------|------------|-------------|
| `register-oracle` | None | Register caller as a new oracle with default scores of 100 |
| `deposit-escrow` | `amount: uint` | Deposit STX into oracle's escrow balance |
| `withdraw-escrow` | `amount: uint` | Withdraw STX from escrow (must remain above minimum or fully withdraw) |

#### Feed Operations

| Function | Parameters | Description |
|----------|------------|-------------|
| `submit-feed` | `data-hash: (buff 32)`, `proof-hash: (buff 32)` | Submit a new data feed with cryptographic proof |
| `verify-feed-accuracy` | `oracle-address: principal`, `feed-id: uint`, `is-accurate: bool`, `verification-proof: (buff 32)` | Verify feed accuracy (verifiers only) |

#### Uptime Management

| Function | Parameters | Description |
|----------|------------|-------------|
| `record-uptime-check` | `oracle-address: principal`, `responded: bool`, `response-time: uint` | Record an uptime check result (verifiers only) |

#### Dispute System

| Function | Parameters | Description |
|----------|------------|-------------|
| `file-dispute` | `oracle-address: principal`, `feed-id: uint`, `reason-hash: (buff 32)`, `evidence-hash: (buff 32)` | File a dispute against an oracle's feed |
| `vote-on-dispute` | `dispute-id: uint`, `favor-oracle: bool` | Vote on a pending dispute (verifiers only) |
| `resolve-dispute` | `dispute-id: uint`, `favor-oracle: bool`, `penalty-amount: uint` | Resolve a dispute with optional penalty (owner only) |

#### Administration

| Function | Parameters | Description |
|----------|------------|-------------|
| `add-verifier` | `verifier-address: principal` | Add an authorized verifier (owner only) |
| `remove-verifier` | `verifier-address: principal` | Remove an authorized verifier (owner only) |
| `reinstate-oracle` | `oracle-address: principal` | Reinstate a suspended oracle (owner only) |

### Read-Only Functions

| Function | Parameters | Returns |
|----------|------------|---------|
| `get-oracle` | `oracle-address: principal` | Full oracle profile or none |
| `get-reputation-score` | `oracle-address: principal` | Reputation score (0-100) |
| `get-escrow-balance` | `oracle-address: principal` | Current escrow balance |
| `get-feed` | `oracle-address: principal`, `feed-id: uint` | Feed details |
| `get-dispute` | `dispute-id: uint` | Dispute details |
| `get-dispute-votes` | `dispute-id: uint` | Vote tally for dispute |
| `is-authorized-verifier` | `address: principal` | Boolean verifier status |
| `get-oracle-status` | `oracle-address: principal` | Oracle status code |
| `get-oracle-scores` | `oracle-address: principal` | Detailed score breakdown |
| `get-total-oracles` | None | Total registered oracles |
| `get-total-disputes` | None | Total disputes filed |
| `get-total-feeds` | None | Total feeds submitted |
| `get-oracle-feed-count` | `oracle-address: principal` | Oracle's feed count |
| `verify-proof` | `data-hash`, `proof-hash`, `expected-hash` | Proof verification result |
| `has-sufficient-escrow` | `oracle-address: principal` | Boolean escrow check |
| `get-uptime-record` | `oracle-address: principal`, `height: uint` | Uptime record at block |

## Deployment Guide

### Local Development (Clarinet Devnet)

1. Start the Clarinet console:
```bash
cd OracleScore_contract
clarinet console
```

2. Deploy and interact with the contract in the REPL.

### Testnet Deployment

1. Configure your deployment settings in `settings/Testnet.toml`

2. Deploy using Clarinet:
```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

3. Verify deployment on [Stacks Explorer](https://explorer.stacks.co/?chain=testnet)

### Mainnet Deployment

1. Configure mainnet settings in `settings/Mainnet.toml`

2. Ensure your deployer wallet has sufficient STX for transaction fees

3. Deploy:
```bash
clarinet deployments generate --mainnet
clarinet deployments apply --mainnet
```

4. Verify on [Stacks Explorer](https://explorer.stacks.co/)

### Post-Deployment Setup

1. Add initial verifiers:
```clarity
(contract-call? .OracleScore add-verifier 'SP...)
```

2. Consider transferring ownership if using a multi-sig governance model

## Security Notes

### Access Control
- The contract owner has significant privileges including dispute resolution, verifier management, and oracle reinstatement
- Verifiers can affect oracle scores through feed verification and uptime recording
- Consider implementing a multi-sig or DAO for owner functions in production

### Escrow Mechanism
- Minimum escrow (1 STX) required to submit feeds prevents spam
- Escrow can be slashed through dispute resolution
- Withdrawal is permitted only if balance remains above minimum or fully withdrawn

### Dispute System
- 144-block cooldown prevents dispute spam between the same reporter-oracle pair
- Vote tallying is tracked but final resolution requires owner action
- Penalty transfers occur atomically with dispute resolution

### Cryptographic Verification
- Proof verification uses SHA-256 hash concatenation
- Feed data stored as hashes (32 bytes) rather than raw data
- External verification of actual data must be performed off-chain

### Potential Considerations
- No time-based dispute resolution; disputes remain pending until owner action
- Verifier collusion could manipulate scores
- No slashing mechanism for malicious verifiers
- Oracle suspension is automatic but reinstatement requires owner intervention

### Recommendations for Production
1. Implement governance mechanism for owner functions
2. Add time-limited dispute resolution with default outcomes
3. Consider verifier staking/slashing mechanism
4. Implement emergency pause functionality
5. Add events/prints for off-chain indexing
6. Conduct formal security audit before mainnet deployment

## License

This project is licensed under the MIT License. See the LICENSE file for details.

---

Built on the [Stacks](https://www.stacks.co/) blockchain using [Clarity](https://clarity-lang.org/) smart contracts.
