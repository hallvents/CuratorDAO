# CuratorDAO

A community-governed curation protocol built on the Stacks blockchain. CuratorDAO enables token holders to drive artist selection, cultural programming, and creative-event lineups through on-chain, weighted voting. Every featured artist, approved event, and cultural program slot is the result of a transparent governance process — from community nomination through to formal proposal and execution.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Governance Token](#governance-token)
- [Governance Parameters](#governance-parameters)
- [Contract Architecture](#contract-architecture)
- [Contract Functions](#contract-functions)
  - [Initialization](#initialization)
  - [Token Operations](#token-operations)
  - [Nominations](#nominations)
  - [Proposals](#proposals)
  - [Voting](#voting)
  - [Proposal Finalization and Execution](#proposal-finalization-and-execution)
  - [Admin and Emergency](#admin-and-emergency)
  - [Read-Only Functions](#read-only-functions)
- [Error Reference](#error-reference)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Overview

CuratorDAO replaces centralized booking and programming committees with a decentralized, stake-weighted governance process. Members holding Curation Weight Tokens (CWT) nominate subjects, endorse community picks, and vote on formal proposals. Passed proposals are executed directly on-chain, producing an immutable record of every approved artist, event, and program.

---

## Features

- **Fungible Governance Token** — Curation Weight Token (CWT) with a fixed supply of 1,000,000 tokens (6-decimal precision). Token balance directly determines voting weight.
- **Nomination Pipeline** — Any member can nominate an artist, event, or cultural program. Nominations accumulate community endorsements before being promoted to a formal proposal.
- **Weighted Proposal Voting** — Three vote options (Yes, No, Abstain). Vote power is proportional to the voter's CWT balance at the time of the vote.
- **Configurable Governance Parameters** — Voting period, quorum threshold, approval threshold, and proposal deposit are all adjustable via on-chain parameter proposals.
- **Proposal Deposit** — Proposers lock a configurable CWT deposit when submitting a proposal. The deposit is refunded on passage and forfeited to the treasury on failure, discouraging spam.
- **On-Chain Outcome Registry** — Executed proposals write their results directly into indexed maps for featured artists, approved events, and approved programs, providing a queryable curation ledger.
- **Removal Proposals** — The DAO can vote to deactivate any previously approved artist, event, or program.
- **Reputation System** — Participation (nominating, endorsing, proposing, voting) accrues on-chain reputation points per member.
- **Treasury Management** — Failed proposal deposits accumulate in a contract-held treasury that the contract owner can distribute to fund cultural initiatives or artist grants.
- **Weight Delegation** — Members can transfer CWT to another member to boost that member's curation influence.

---

## Governance Token

| Property | Value |
|---|---|
| Name | Curation Weight Token |
| Symbol | CWT |
| Decimals | 6 |
| Initial Supply | 1,000,000 CWT (stored as `u1000000000000`) |
| Supply Cap | Fixed at deployment |

The entire initial supply is minted to the contract owner during `initialize`. Distribution to the broader community is performed via `transfer-tokens` or `distribute-treasury`.

---

## Governance Parameters

| Parameter | Default | Description |
|---|---|---|
| `voting-period` | `1440` blocks (~10 days) | Number of blocks a proposal remains open for voting |
| `quorum-bps` | `1000` (10%) | Minimum share of total supply that must vote Yes or No for a result to be valid |
| `approval-bps` | `5001` (>50%) | Minimum share of (Yes + No) votes that must be Yes for a proposal to pass |
| `proposal-deposit` | `100 CWT` | CWT locked by the proposer when creating a proposal |

All parameters can be updated by a passed `PROPOSAL-TYPE-PARAMETER` governance proposal within the following bounds:

| Parameter | Minimum | Maximum |
|---|---|---|
| `voting-period` | `144` blocks (~1 day) | `14400` blocks (~100 days) |
| `quorum-bps` | `100` (1%) | `5000` (50%) |
| `approval-bps` | `5001` (>50%) | `10000` (100%) |
| `proposal-deposit` | `1` (any positive value) | Unbounded |

---

## Contract Architecture

```
CuratorDAO
├── Fungible Token: curation-weight-token (CWT)
├── Maps
│   ├── members              — Member registry with reputation and stats
│   ├── proposals            — Governance proposals
│   ├── votes                — Per-voter, per-proposal vote records
│   ├── nominations          — Pre-proposal nomination pipeline
│   ├── nomination-endorsements — Endorsement deduplication
│   ├── featured-artists     — DAO-approved artist registry
│   ├── approved-events      — DAO-approved event registry
│   └── approved-programs    — DAO-approved cultural program registry
└── Data Vars
    ├── Governance parameters (voting-period, quorum-bps, approval-bps, proposal-deposit)
    ├── Counters (proposal-counter, nomination-counter)
    ├── treasury-balance
    ├── total-supply
    └── dao-initialized
```

### Proposal Types

| Constant | Value | Description |
|---|---|---|
| `PROPOSAL-TYPE-ARTIST` | `u1` | Feature or add an artist |
| `PROPOSAL-TYPE-EVENT` | `u2` | Schedule a creative event |
| `PROPOSAL-TYPE-PROGRAM` | `u3` | Approve a cultural programming slot |
| `PROPOSAL-TYPE-REMOVAL` | `u4` | Remove an artist or cancel an event/program |
| `PROPOSAL-TYPE-PARAMETER` | `u5` | Update a DAO governance parameter |

### Proposal Statuses

| Constant | Value | Description |
|---|---|---|
| `STATUS-ACTIVE` | `u1` | Voting is open |
| `STATUS-PASSED` | `u2` | Voting closed, quorum and approval thresholds met |
| `STATUS-FAILED` | `u3` | Voting closed, thresholds not met |
| `STATUS-EXECUTED` | `u4` | Outcome has been applied on-chain |
| `STATUS-CANCELLED` | `u5` | Cancelled by contract owner before voting ended |

---

## Contract Functions

### Initialization

#### `initialize`

Mints the full CWT supply to the contract owner and registers the owner as the first member. Must be called exactly once before any other operation.

```
(initialize) -> (response bool uint)
```

| Requirement | Detail |
|---|---|
| Caller | `CONTRACT-OWNER` only |
| Effect | Mints `INITIAL-SUPPLY` CWT to owner, sets `dao-initialized` to `true` |

---

### Token Operations

#### `transfer-tokens`

Transfers CWT from the caller to a recipient. Auto-registers the recipient as a member if they are not already one.

```
(transfer-tokens (amount uint) (recipient principal)) -> (response bool uint)
```

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Number of CWT micro-units to transfer (must be > 0) |
| `recipient` | `principal` | Destination address |

| Requirement | Detail |
|---|---|
| Caller | Must be a registered member |
| `amount` | Must be greater than zero |

---

#### `delegate-weight`

Transfers CWT to a delegate, permanently increasing their voting weight. Also awards the delegate 5 reputation points. This is a non-reversible transfer, not a proxy delegation.

```
(delegate-weight (amount uint) (delegate principal)) -> (response bool uint)
```

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | CWT micro-units to delegate |
| `delegate` | `principal` | Address receiving the weight boost |

| Requirement | Detail |
|---|---|
| Caller | Must be a registered member |
| `delegate` | Must not be the caller |

---

### Nominations

#### `nominate`

Submits a new nomination for an artist, event, or program into the pre-proposal pipeline. Awards the nominator 2 reputation points.

```
(nominate
  (subject-name (string-ascii 128))
  (subject-type uint)
  (description  (string-ascii 512))
  (metadata-uri (string-ascii 256))
) -> (response uint uint)
```

| Parameter | Type | Description |
|---|---|---|
| `subject-name` | `string-ascii 128` | Name or identifier of the artist, event, or program |
| `subject-type` | `uint` | `u1` = artist, `u2` = event, `u3` = program |
| `description` | `string-ascii 512` | Short description of the nomination |
| `metadata-uri` | `string-ascii 256` | URI to full details (e.g., IPFS or Arweave link) |

Returns the new `nomination-id` on success.

---

#### `endorse-nomination`

Signals community support for an existing nomination. Each member can endorse a given nomination only once. Awards the endorser 1 reputation point. Endorsements cannot be added after a nomination has been promoted to a proposal.

```
(endorse-nomination (nomination-id uint)) -> (response bool uint)
```

| Parameter | Type | Description |
|---|---|---|
| `nomination-id` | `uint` | ID of the nomination to endorse |

---

### Proposals

#### `create-proposal`

Creates a new governance proposal. The caller must have a CWT balance greater than or equal to the current `proposal-deposit`. The deposit is locked in the contract treasury. Awards the proposer 10 reputation points.

```
(create-proposal
  (proposal-type  uint)
  (title          (string-ascii 128))
  (description    (string-ascii 512))
  (metadata-uri   (string-ascii 256))
  (target-subject (string-ascii 128))
) -> (response uint uint)
```

| Parameter | Type | Description |
|---|---|---|
| `proposal-type` | `uint` | One of the five `PROPOSAL-TYPE-*` constants |
| `title` | `string-ascii 128` | Human-readable proposal title |
| `description` | `string-ascii 512` | Summary of what the proposal would do |
| `metadata-uri` | `string-ascii 256` | URI to extended proposal documentation |
| `target-subject` | `string-ascii 128` | The name of the artist, event, or program being acted upon |

Returns the new `proposal-id` on success.

---

#### `promote-nomination`

Elevates an existing nomination into a formal governance proposal. Automatically maps nomination subject type to the corresponding proposal type. Awards the promoter 15 reputation points. The nomination is marked as promoted and can no longer receive endorsements.

```
(promote-nomination
  (nomination-id uint)
  (title         (string-ascii 128))
  (metadata-uri  (string-ascii 256))
) -> (response uint uint)
```

| Parameter | Type | Description |
|---|---|---|
| `nomination-id` | `uint` | ID of the nomination to promote |
| `title` | `string-ascii 128` | Title for the resulting proposal |
| `metadata-uri` | `string-ascii 256` | URI for proposal-level documentation |

---

### Voting

#### `cast-vote`

Casts a weighted vote on an active proposal. Voting weight equals the caller's current CWT balance. Each member can vote only once per proposal. Awards 3 reputation points.

```
(cast-vote (proposal-id uint) (vote-option uint)) -> (response bool uint)
```

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to vote on |
| `vote-option` | `uint` | `u1` = Yes, `u2` = No, `u3` = Abstain |

| Requirement | Detail |
|---|---|
| Proposal status | Must be `STATUS-ACTIVE` |
| Block height | Must be <= `end-block` of the proposal |
| Caller CWT balance | Must be > 0 |
| Prior vote | Caller must not have already voted on this proposal |

Note: Abstain votes are counted toward total participation but excluded from the quorum and approval calculations.

---

### Proposal Finalization and Execution

#### `finalize-proposal`

Finalizes a proposal after its voting period has ended. Evaluates quorum and approval thresholds and sets the proposal status to `STATUS-PASSED` or `STATUS-FAILED`. If the proposal passed, the deposit is refunded to the proposer and they receive 20 reputation points.

```
(finalize-proposal (proposal-id uint)) -> (response bool uint)
```

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to finalize |

| Requirement | Detail |
|---|---|
| Proposal status | Must be `STATUS-ACTIVE` |
| Block height | Must be > `end-block` of the proposal |
| Quorum | `(yes-votes + no-votes)` must be >= `quorum-bps` percent of `total-supply` |

Returns `true` if the proposal passed, `false` if it failed.

---

#### `execute-proposal`

Applies the outcome of a passed non-parameter proposal on-chain. For artist, event, and program proposals, the subject is written to its respective registry map. For removal proposals, matching entries across all three registries are deactivated. Awards the proposer 5 additional reputation points.

```
(execute-proposal (proposal-id uint)) -> (response bool uint)
```

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to execute |

| Requirement | Detail |
|---|---|
| Proposal status | Must be `STATUS-PASSED` |
| `executed-at` | Must be `u0` (not already executed) |
| Proposal type | Must not be `PROPOSAL-TYPE-PARAMETER` |

---

#### `execute-parameter-proposal`

Applies the outcome of a passed parameter-change proposal. Updates one or more of the four governance parameters. All new values must fall within the permitted ranges defined in the [Governance Parameters](#governance-parameters) section.

```
(execute-parameter-proposal
  (proposal-id          uint)
  (new-voting-period    uint)
  (new-quorum-bps       uint)
  (new-approval-bps     uint)
  (new-proposal-deposit uint)
) -> (response bool uint)
```

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the parameter proposal to execute |
| `new-voting-period` | `uint` | New voting period in blocks |
| `new-quorum-bps` | `uint` | New quorum threshold in basis points |
| `new-approval-bps` | `uint` | New approval threshold in basis points |
| `new-proposal-deposit` | `uint` | New proposal deposit in CWT micro-units |

---

### Admin and Emergency

#### `cancel-proposal`

Cancels an active proposal. Restricted to the contract owner for use in extreme circumstances (e.g., a malicious or erroneous proposal). The proposal deposit is refunded to the proposer.

```
(cancel-proposal (proposal-id uint)) -> (response bool uint)
```

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the active proposal to cancel |

| Requirement | Detail |
|---|---|
| Caller | `CONTRACT-OWNER` only |
| Proposal status | Must be `STATUS-ACTIVE` |

---

#### `distribute-treasury`

Transfers CWT from the contract treasury to a specified recipient. Intended for funding cultural events, artist grants, or other community initiatives approved outside of a specific proposal execution.

```
(distribute-treasury (amount uint) (recipient principal)) -> (response bool uint)
```

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | CWT micro-units to distribute |
| `recipient` | `principal` | Address to receive the funds |

| Requirement | Detail |
|---|---|
| Caller | `CONTRACT-OWNER` only |
| `amount` | Must be > 0 and <= current `treasury-balance` |

---

### Read-Only Functions

#### `get-proposal`

Returns the full data record for a proposal.

```
(get-proposal (proposal-id uint)) -> (optional {proposal-data})
```

---

#### `get-vote`

Returns the vote record cast by a specific voter on a specific proposal.

```
(get-vote (proposal-id uint) (voter principal)) -> (optional {vote-option uint, vote-weight uint, voted-at uint})
```

---

#### `get-member`

Returns the membership record for an address, including reputation, token balance snapshot, and participation counts.

```
(get-member (addr principal)) -> (optional {member-data})
```

---

#### `get-nomination`

Returns the full data record for a nomination.

```
(get-nomination (nomination-id uint)) -> (optional {nomination-data})
```

---

#### `has-endorsed`

Returns `true` if the specified address has endorsed the specified nomination.

```
(has-endorsed (nomination-id uint) (addr principal)) -> bool
```

---

#### `get-featured-artist`

Returns the on-chain registry entry for a featured artist by name.

```
(get-featured-artist (name (string-ascii 128))) -> (optional {approved-at uint, proposal-id uint, metadata-uri string-ascii, active bool})
```

---

#### `get-approved-event`

Returns the on-chain registry entry for an approved event by name.

```
(get-approved-event (name (string-ascii 128))) -> (optional {approved-at uint, proposal-id uint, metadata-uri string-ascii, active bool})
```

---

#### `get-approved-program`

Returns the on-chain registry entry for an approved cultural program by name.

```
(get-approved-program (name (string-ascii 128))) -> (optional {approved-at uint, proposal-id uint, metadata-uri string-ascii, active bool})
```

---

#### `get-curation-weight`

Returns the current CWT balance (voting weight) of an address.

```
(get-curation-weight (addr principal)) -> uint
```

---

#### `get-dao-params`

Returns a snapshot of all current governance parameters and counters.

```
(get-dao-params) -> {
  voting-period    uint,
  quorum-bps       uint,
  approval-bps     uint,
  proposal-deposit uint,
  treasury-balance uint,
  total-supply     uint,
  proposal-count   uint,
  nomination-count uint
}
```

---

#### `get-proposal-result`

Returns a detailed vote summary for a proposal, including percentage breakdowns.

```
(get-proposal-result (proposal-id uint)) -> (response {
  yes-votes     uint,
  no-votes      uint,
  abstain-votes uint,
  total-cast    uint,
  yes-pct       uint,  ;; basis points of total-cast
  no-pct        uint,  ;; basis points of total-cast
  status        uint
} uint)
```

Percentages are expressed in basis points (e.g., `5000` = 50.00%).

---

#### `is-proposal-active`

Returns `true` if the proposal is in `STATUS-ACTIVE` and the current block has not passed the `end-block`.

```
(is-proposal-active (proposal-id uint)) -> bool
```

---

#### `quorum-met`

Returns `true` if the combined Yes and No vote weight on a proposal has already reached the quorum threshold.

```
(quorum-met (proposal-id uint)) -> bool
```

---

## Error Reference

| Constant | Code | Meaning |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller is not the contract owner |
| `ERR-ALREADY-MEMBER` | `u101` | Address is already registered as a member, or DAO already initialized |
| `ERR-NOT-MEMBER` | `u102` | Caller is not a registered member |
| `ERR-PROPOSAL-NOT-FOUND` | `u103` | No proposal exists with the given ID |
| `ERR-PROPOSAL-EXPIRED` | `u104` | Proposal voting period has ended or status is not active |
| `ERR-PROPOSAL-ACTIVE` | `u105` | Proposal is still active (used when a closed state is required) |
| `ERR-ALREADY-VOTED` | `u106` | Caller has already voted on this proposal |
| `ERR-INSUFFICIENT-WEIGHT` | `u107` | Caller does not hold enough CWT to propose or vote |
| `ERR-INVALID-PARAMETERS` | `u108` | A supplied parameter value is out of range or invalid |
| `ERR-PROPOSAL-NOT-PASSED` | `u109` | Proposal has not reached `STATUS-PASSED` |
| `ERR-ALREADY-EXECUTED` | `u110` | Proposal has already been executed |
| `ERR-QUORUM-NOT-MET` | `u111` | Insufficient participation to finalize the proposal |
| `ERR-ZERO-AMOUNT` | `u112` | A token amount of zero was supplied |
| `ERR-NOMINATION-NOT-FOUND` | `u113` | No nomination exists with the given ID |
| `ERR-ALREADY-NOMINATED` | `u114` | Caller has already endorsed this nomination, or it is already promoted |
| `ERR-NOT-ENOUGH-TOKENS` | `u115` | Treasury balance is insufficient for the requested distribution |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) v18 or later (for test scripts)
- [Git](https://git-scm.com/)

### Install Clarinet

The recommended installation method uses the Clarinet binary release:

```bash
# macOS / Linux via Homebrew
brew install clarinet

# Or via cargo
cargo install clarinet
```

Verify the installation:

```bash
clarinet --version
```

### Clone and Set Up the Project

```bash
git clone <repository-url>
cd curator-dao
```

### Initialize the Clarinet Project

If you are setting up a fresh Clarinet project, run:

```bash
clarinet new curator-dao
cd curator-dao
```

Copy the contract file into the `contracts/` directory:

```bash
cp curator-dao.clar contracts/curator-dao.clar
```

Register the contract in `Clarinet.toml`:

```toml
[contracts.curator-dao]
path = "contracts/curator-dao.clar"
clarity_version = 2
epoch = "2.5"
```

### Check the Contract

Validate syntax and perform static analysis:

```bash
clarinet check
```

---

## Running Tests

Clarinet supports both a REPL-based console and automated test suites written in TypeScript using Vitest.

### Interactive Console

```bash
clarinet console
```

From the console you can call contract functions directly. Example session:

```clarity
;; Initialize the DAO
(contract-call? .curator-dao initialize)

;; Check DAO parameters
(contract-call? .curator-dao get-dao-params)

;; Transfer tokens to a test member
(contract-call? .curator-dao transfer-tokens u5000000000 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)

;; Nominate an artist
(contract-call? .curator-dao nominate "Ada Vox" u1 "Experimental electronic artist based in Berlin." "ipfs://Qm...")
```

### Automated Tests

Place Vitest test files in the `tests/` directory and run:

```bash
clarinet test
```

To run a specific test file:

```bash
clarinet test tests/curator-dao.test.ts
```

---

## Deployment

### Testnet Deployment

1. Configure your Stacks testnet account in `settings/Testnet.toml`:

```toml
[network]
name = "testnet"

[accounts.deployer]
mnemonic = "your twenty four word mnemonic phrase here ..."
```

2. Deploy to testnet using the Clarinet CLI:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

3. Once deployed, call `initialize` to mint the initial token supply:

```bash
stx call <contract-address>.curator-dao initialize \
  --network testnet \
  --fee 2000
```

### Mainnet Deployment

1. Configure your Stacks mainnet account in `settings/Mainnet.toml`:

```toml
[network]
name = "mainnet"

[accounts.deployer]
mnemonic = "your twenty four word mnemonic phrase here ..."
```

2. Review and confirm the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

4. Call `initialize` once the contract is confirmed on-chain:

```bash
stx call <contract-address>.curator-dao initialize \
  --network mainnet \
  --fee 10000
```

### Post-Deployment Checklist

- [ ] Confirm `dao-initialized` is set to `true` via `get-dao-params`
- [ ] Distribute initial CWT supply to founding members via `transfer-tokens`
- [ ] Verify governance parameters via `get-dao-params`
- [ ] Submit and execute a test proposal on testnet before going live
- [ ] Store the deployer mnemonic securely and offline

---

## Security Considerations

- **Deposit forfeiture** — Proposal deposits are forfeited to the treasury if a proposal fails. Ensure your CWT balance exceeds the current `proposal-deposit` before submitting.
- **Vote weight snapshot** — Voting weight is read from the voter's live CWT balance at the time `cast-vote` is called. There is no snapshot mechanism. Transferring tokens after voting does not affect a cast vote, but it reduces the weight available for future votes on other proposals.
- **Owner authority** — The contract owner retains the ability to cancel proposals and distribute treasury funds. These capabilities are intended for emergency use and community grant distribution. Consider a multi-sig owner address for production deployments.
- **Parameter bounds** — The `execute-parameter-proposal` function enforces minimum and maximum bounds on all parameters to prevent governance from being locked or captured through extreme settings.
- **Integer arithmetic** — All token amounts use 6-decimal fixed-point unsigned integers. Ensure off-chain tooling correctly accounts for the `1,000,000` micro-unit factor when displaying balances.
- **Abstain exclusion** — Abstain votes count toward participation visibility but are excluded from both quorum and approval calculations. Only Yes and No votes are decisive.

---

## License

This project is released under the MIT License. See `LICENSE` for details.