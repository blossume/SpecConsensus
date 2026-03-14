# SpecConsensus

**Version:** 1.0.0

SpecConsensus is a Clarity smart contract deployed on the Stacks blockchain that coordinates industry-wide adoption of technical specifications and best-practice frameworks. It enables organisations to propose, review, vote on, and ratify technical specifications through a fully on-chain governed lifecycle. Every state transition is recorded immutably, providing a transparent and auditable record of consensus decisions.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Proposal Lifecycle](#proposal-lifecycle)
- [Governance Parameters](#governance-parameters)
- [Contract Functions](#contract-functions)
  - [Admin and Membership](#admin-and-membership)
  - [Proposal Lifecycle Functions](#proposal-lifecycle-functions)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)

---

## Overview

SpecConsensus provides a decentralised coordination layer for industry consortiums, standards bodies, and working groups. Rather than relying on off-chain processes and informal agreement, SpecConsensus moves the entire specification lifecycle on-chain, from initial draft through peer review, formal voting, and final ratification or rejection.

Membership is managed through a consortium model: only approved members may create proposals and cast votes, and only designated admins may manage membership and advance proposals through governance gates.

---

## Features

- **Consortium membership management** -- Admin-controlled member registration with soft-delete removal and active-status tracking.
- **Multi-admin governance** -- The contract owner can appoint and remove additional admins who share management responsibilities.
- **Structured proposal lifecycle** -- Proposals move through well-defined stages: Draft, Review, Voting, and Ratified/Rejected.
- **On-chain peer review** -- Members can attach review comments to proposals during the review phase, creating an immutable audit trail.
- **Time-bounded voting** -- Voting windows are enforced at the block level with configurable duration.
- **Quorum and approval thresholds** -- Finalization checks both quorum (minimum voter participation) and approval percentage before ratifying a proposal.
- **Version tracking** -- Draft proposals support spec URI updates with automatic version incrementing.
- **Single-vote enforcement** -- Each member may cast exactly one vote per proposal.

---

## Architecture

The contract is organised around the following on-chain data structures:

| Data Structure | Type | Purpose |
|---|---|---|
| `proposals` | map (uint) | Core proposal storage keyed by proposal ID |
| `votes` | map (proposal-id, voter) | Tracks individual votes per proposal per member |
| `members` | map (principal) | Consortium membership registry |
| `admins` | map (principal) | Admin privilege registry |
| `review-comments` | map (proposal-id, index) | Indexed review comments per proposal |
| `comment-counts` | map (uint) | Comment counter per proposal |
| `proposal-counter` | data-var | Global auto-incrementing proposal ID |
| `member-count` | data-var | Active member count for quorum calculation |

---

## Proposal Lifecycle

```
  DRAFT  -->  REVIEW  -->  VOTING  -->  RATIFIED
                                   \-->  REJECTED
```

1. **Draft** -- A consortium member creates a proposal with a title, specification URI, and category. The author may update the spec URI while the proposal remains in draft status.
2. **Review** -- The author or an admin advances the proposal to review. During this phase, any active member can submit review comments.
3. **Voting** -- An admin opens the voting window. Members have a fixed number of blocks (default: 144, approximately one day) to cast a single for-or-against vote.
4. **Ratified / Rejected** -- After the voting period ends, anyone may call `finalize-proposal`. The contract checks quorum and approval thresholds and sets the final status accordingly.

---

## Governance Parameters

| Parameter | Value | Description |
|---|---|---|
| `VOTING_PERIOD` | 144 blocks | Duration of the voting window (approximately 1 day at 10-minute block times) |
| `QUORUM_PERCENT` | 30% | Minimum percentage of active members that must vote for the result to be valid |
| `APPROVAL_PERCENT` | 60% | Minimum percentage of cast votes that must be in favour for ratification |

---

## Contract Functions

### Admin and Membership

#### `add-admin`

```clarity
(define-public (add-admin (new-admin principal)) ...)
```

**Purpose:** Grants admin privileges to a new principal.

| Parameter | Type | Description |
|---|---|---|
| `new-admin` | `principal` | The principal to be granted admin rights |

**Access:** Current admins only.

---

#### `remove-admin`

```clarity
(define-public (remove-admin (target principal)) ...)
```

**Purpose:** Revokes admin privileges from a principal.

| Parameter | Type | Description |
|---|---|---|
| `target` | `principal` | The principal whose admin rights are revoked |

**Access:** Contract owner only.

---

#### `add-member`

```clarity
(define-public (add-member (new-member principal)) ...)
```

**Purpose:** Adds a new member to the consortium. Sets their status to active and records the block height at which they joined. Increments the global member count.

| Parameter | Type | Description |
|---|---|---|
| `new-member` | `principal` | The principal to be added as a consortium member |

**Access:** Admins only. Fails if the principal is already an active member.

---

#### `remove-member`

```clarity
(define-public (remove-member (target principal)) ...)
```

**Purpose:** Performs a soft-delete on a consortium member by setting their active flag to false. Decrements the global member count.

| Parameter | Type | Description |
|---|---|---|
| `target` | `principal` | The principal to be removed from the consortium |

**Access:** Admins only. Fails if the principal is not an active member.

---

### Proposal Lifecycle Functions

#### `create-proposal`

```clarity
(define-public (create-proposal
    (title (string-ascii 80))
    (spec-uri (string-ascii 256))
    (category (string-ascii 40))) ...)
```

**Purpose:** Creates a new specification proposal in Draft status. Assigns an auto-incremented proposal ID and records the author and creation block height.

| Parameter | Type | Description |
|---|---|---|
| `title` | `string-ascii 80` | Human-readable title for the specification |
| `spec-uri` | `string-ascii 256` | URI pointing to the full specification document |
| `category` | `string-ascii 40` | Classification category for the specification |

**Returns:** `(ok uint)` -- the new proposal ID.

**Access:** Active members only. Title and spec-uri must be non-empty.

---

#### `submit-for-review`

```clarity
(define-public (submit-for-review (proposal-id uint)) ...)
```

**Purpose:** Advances a proposal from Draft to Review status, opening it for peer review comments.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to advance |

**Access:** Proposal author or any admin. Proposal must be in Draft status.

---

#### `add-review-comment`

```clarity
(define-public (add-review-comment
    (proposal-id uint)
    (comment (string-ascii 256))) ...)
```

**Purpose:** Attaches a review comment to a proposal that is in Review status. Comments are indexed sequentially per proposal.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to comment on |
| `comment` | `string-ascii 256` | The review comment text |

**Returns:** `(ok uint)` -- the new comment count for the proposal.

**Access:** Active members only. Proposal must be in Review status. Comment must be non-empty.

---

#### `open-voting`

```clarity
(define-public (open-voting (proposal-id uint)) ...)
```

**Purpose:** Transitions a proposal from Review to Voting status. Sets the vote start block to the current block height and the vote end block to the current height plus the voting period.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to open for voting |

**Access:** Admins only. Proposal must be in Review status.

---

#### `cast-vote`

```clarity
(define-public (cast-vote (proposal-id uint) (in-favour bool)) ...)
```

**Purpose:** Records a member's vote on an active proposal. Each member may vote exactly once per proposal. Updates the proposal's vote tallies.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to vote on |
| `in-favour` | `bool` | `true` to vote in favour, `false` to vote against |

**Access:** Active members only. Proposal must be in Voting status and the voting window must not have elapsed. Member must not have already voted on this proposal.

---

#### `finalize-proposal`

```clarity
(define-public (finalize-proposal (proposal-id uint)) ...)
```

**Purpose:** Finalizes a proposal after the voting period has ended. Checks whether quorum was met (at least 30% of active members voted) and whether the approval threshold was met (at least 60% of votes cast were in favour). Sets the proposal status to Ratified or Rejected accordingly.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to finalize |

**Returns:** `(ok bool)` -- `true` if the proposal was ratified, `false` if rejected.

**Access:** Anyone may call this function. Proposal must be in Voting status and the voting period must have ended.

---

#### `update-spec`

```clarity
(define-public (update-spec (proposal-id uint) (new-uri (string-ascii 256))) ...)
```

**Purpose:** Updates the specification URI of a draft proposal and increments its version number.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to update |
| `new-uri` | `string-ascii 256` | The new specification URI |

**Access:** Proposal author only. Proposal must be in Draft status. URI must be non-empty.

---

### Read-Only Functions

| Function | Parameters | Returns | Description |
|---|---|---|---|
| `get-proposal` | `proposal-id: uint` | `optional {tuple}` | Returns the full proposal record |
| `get-proposal-count` | -- | `uint` | Returns the total number of proposals created |
| `get-member-count` | -- | `uint` | Returns the number of active consortium members |
| `get-vote` | `proposal-id: uint, voter: principal` | `optional {in-favour: bool}` | Returns a specific member's vote on a proposal |
| `get-review-comment` | `proposal-id: uint, index: uint` | `optional {author, comment, block}` | Returns a specific review comment by proposal and index |
| `get-comment-count` | `proposal-id: uint` | `uint` | Returns the number of review comments on a proposal |
| `is-member` | `who: principal` | `bool` | Returns whether the given principal is an active member |
| `check-is-admin` | `who: principal` | `bool` | Returns whether the given principal is an admin |
| `get-proposal-status` | `proposal-id: uint` | `(response uint uint)` | Returns the status code of a proposal |
| `get-voting-info` | `proposal-id: uint` | `(response {tuple} uint)` | Returns voting metadata including tallies, block window, and total members |

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| `u100` | `ERR_UNAUTHORIZED` | Caller lacks the required permissions |
| `u101` | `ERR_NOT_FOUND` | The specified proposal does not exist |
| `u102` | `ERR_INVALID_STATUS` | The proposal is not in the required status for this operation |
| `u103` | `ERR_ALREADY_VOTED` | The member has already voted on this proposal |
| `u104` | `ERR_VOTING_CLOSED` | The voting period has ended |
| `u105` | `ERR_INVALID_INPUT` | A required input field is empty or invalid |
| `u106` | `ERR_NOT_MEMBER` | The caller is not an active consortium member |
| `u107` | `ERR_ALREADY_MEMBER` | The principal is already an active consortium member |
| `u108` | `ERR_PROPOSAL_EXISTS` | Reserved -- proposal already exists |
| `u109` | `ERR_VOTING_NOT_ENDED` | The voting period has not yet concluded |
| `u110` | `ERR_ALREADY_FINALIZED` | Reserved -- proposal has already been finalized |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0 or later)
- [Stacks CLI](https://docs.stacks.co/) (for mainnet/testnet deployment)

### Project Setup

1. Create a new Clarinet project:

```bash
clarinet new spec-consensus
cd spec-consensus
```

2. Create the contract file:

```bash
mkdir -p contracts
```

Place the SpecConsensus contract source in `contracts/spec-consensus.clar`.

3. Register the contract in `Clarinet.toml`:

```toml
[contracts.spec-consensus]
path = "contracts/spec-consensus.clar"
clarity_version = 2
epoch = 2.5
```

4. Verify the project compiles:

```bash
clarinet check
```

---

## Testing

### Using the Clarinet Console

Launch an interactive REPL session with:

```bash
clarinet console
```

Example session:

```clarity
;; Add a member
(contract-call? .spec-consensus add-member 'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5)

;; Create a proposal (as the member)
;; Switch sender in the console, then:
(contract-call? .spec-consensus create-proposal
    "TLS 1.4 Migration Standard"
    "https://specs.example.org/tls-1.4-draft.pdf"
    "security")

;; Submit for review
(contract-call? .spec-consensus submit-for-review u1)

;; Add a review comment
(contract-call? .spec-consensus add-review-comment u1 "Recommend adding rollback procedures.")

;; Open voting (as admin)
(contract-call? .spec-consensus open-voting u1)

;; Cast a vote
(contract-call? .spec-consensus cast-vote u1 true)

;; Read proposal details
(contract-call? .spec-consensus get-proposal u1)
(contract-call? .spec-consensus get-voting-info u1)
```

### Unit Tests

Write unit tests in the `tests/` directory using Clarinet's testing framework. Run them with:

```bash
clarinet test
```

---

## Deployment

### Testnet

1. Configure your deployment plan in `settings/Testnet.toml` with your testnet wallet credentials.

2. Generate a deployment plan:

```bash
clarinet deployments generate --testnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --testnet
```

### Mainnet

1. Configure your deployment plan in `settings/Mainnet.toml` with your mainnet wallet credentials.

2. Generate a deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Review the generated plan carefully, then apply:

```bash
clarinet deployments apply --mainnet
```

After deployment, the contract deployer wallet becomes the `CONTRACT_OWNER` and initial admin. Use `add-admin` and `add-member` to bootstrap the consortium.

---

## License

This project is open source. See the repository for licence details.