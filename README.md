# PlotTwist

A collaborative fiction engine deployed on the Stacks blockchain. Community members collectively steer plot arcs, character fates, and story branches by staking PLOT governance tokens on chapter voting outcomes. Authors earn rewards for engagement; winning voters earn a share of the staked pool.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Governance Parameters](#governance-parameters)
- [PLOT Token](#plot-token)
- [Data Structures](#data-structures)
- [Contract Functions](#contract-functions)
  - [Token Administration](#token-administration)
  - [Story Management](#story-management)
  - [Character Management](#character-management)
  - [Chapter Management](#chapter-management)
  - [Voting](#voting)
  - [Finalization and Rewards](#finalization-and-rewards)
  - [Read-Only Queries](#read-only-queries)
- [Error Codes](#error-codes)
- [Reward Mechanics](#reward-mechanics)
- [Installation](#installation)
- [Deployment](#deployment)
- [Usage Walkthrough](#usage-walkthrough)

---

## Overview

PlotTwist turns collaborative storytelling into an on-chain governance activity. Each story is divided into chapters. Every chapter presents up to eight branching choices that represent possible directions the narrative can take. Token holders vote by staking PLOT tokens behind the choice they want to see realized. After the voting window closes, the branch with the highest staked weight wins, the author receives a reward cut, and winning-side voters can claim a proportional share of the staked pool.

---

## Features

- **Token-weighted voting** — each PLOT token staked equals one unit of influence; voters with greater conviction can commit more stake.
- **Chapter-based story arcs** — authors build stories chapter by chapter, each with its own branching vote.
- **Up to eight choices per chapter** — authors define between one and eight possible narrative branches per chapter.
- **Author rewards** — 10 percent of a chapter's staked pool is automatically transferred to the story author on finalization.
- **Voter rewards** — 90 percent of the pool is distributed proportionally among winning-side voters.
- **Losing-stake reclaim** — voters who backed the losing choice recover their principal with no bonus.
- **Character management** — authors can introduce named characters, track their alive status, and record their fate on-chain.
- **Story following** — readers can follow or unfollow stories to signal interest; follower counts are tracked on-chain.
- **Author reputation** — per-author statistics track stories created, votes received, and total rewards earned.
- **Platform statistics** — global counters for total stories created and total votes cast are always queryable.
- **Permissionless finalization** — any principal may finalize a chapter once its voting window has expired.

---

## Governance Parameters

| Parameter | Value | Description |
|---|---|---|
| `MIN-VOTE-DURATION` | `144` blocks (~1 day) | Minimum blocks a chapter vote must stay open |
| `MAX-VOTE-DURATION` | `10080` blocks (~70 days) | Maximum blocks a chapter vote may stay open |
| `MAX-CHOICES-PER-CHAPTER` | `8` | Maximum branch choices allowed per chapter |
| `MIN-TOKENS-TO-VOTE` | `1` PLOT | Minimum stake required to cast a vote |
| `MIN-TOKENS-TO-CREATE` | `10` PLOT | Minimum balance required to create a story |
| `AUTHOR-REWARD-PERCENT` | `10%` | Share of the staked pool paid to the author |
| `VOTER-REWARD-POOL` | `90%` | Share of the staked pool available to winning voters |

---

## PLOT Token

PlotTwist defines a native SIP-010-compatible fungible token called **PLOT**. It serves as both the governance instrument and the economic incentive within the platform.

- **Minting** — only the contract owner can mint PLOT tokens (bootstrapping or faucet use).
- **Transfers** — any principal may transfer PLOT tokens they own.
- **Staking** — PLOT tokens are locked in the contract when a vote is cast and released on finalization or stake reclaim.

---

## Data Structures

### Story

| Field | Type | Description |
|---|---|---|
| `author` | `principal` | Creator of the story |
| `title` | `string-ascii 80` | Story title |
| `genre` | `string-ascii 40` | Genre label |
| `synopsis` | `string-ascii 256` | Short story summary |
| `is-open` | `bool` | Whether the story is still active |
| `current-chapter` | `uint` | Chapter ID of the most recent chapter |
| `chapter-count` | `uint` | Total number of chapters added |
| `created-at` | `uint` | Block height at creation |
| `closed-at` | `uint` | Block height when closed (0 if still open) |
| `total-staked` | `uint` | Cumulative PLOT staked across all chapters |

### Chapter

| Field | Type | Description |
|---|---|---|
| `story-id` | `uint` | Parent story identifier |
| `chapter-number` | `uint` | Sequential number within the story |
| `title` | `string-ascii 80` | Chapter title |
| `content` | `string-ascii 512` | Chapter body text |
| `author-note` | `string-ascii 256` | Optional note from the author |
| `vote-start` | `uint` | Block height when voting opens |
| `vote-end` | `uint` | Block height when voting closes |
| `is-finalized` | `bool` | Whether the winning choice has been determined |
| `winning-choice` | `uint` | Index of the winning branch choice |
| `total-votes` | `uint` | Number of votes cast |
| `staked-pool` | `uint` | Total PLOT staked in this chapter |

### Choice

| Field | Type | Description |
|---|---|---|
| `label` | `string-ascii 80` | Short name for this branch |
| `description` | `string-ascii 256` | Detailed description of the narrative direction |
| `vote-count` | `uint` | Number of individual voters who backed this choice |
| `staked-total` | `uint` | Total PLOT tokens staked on this choice |

### Character

| Field | Type | Description |
|---|---|---|
| `story-id` | `uint` | Story this character belongs to |
| `name` | `string-ascii 60` | Character name |
| `description` | `string-ascii 256` | Character description |
| `is-alive` | `bool` | Current alive status |
| `fate` | `string-ascii 128` | Fate description set by the author |
| `introduced-at-chapter` | `uint` | Chapter count at time of introduction |

### Vote Record

| Field | Type | Description |
|---|---|---|
| `choice-index` | `uint` | The choice this voter backed |
| `tokens-staked` | `uint` | PLOT staked with this vote |
| `block-height` | `uint` | Block height when vote was cast |
| `rewarded` | `bool` | Whether the reward or stake has been reclaimed |

---

## Contract Functions

### Token Administration

#### `mint-tokens`

```clarity
(mint-tokens (amount uint) (recipient principal))
```

Mints new PLOT tokens to a specified recipient. Only callable by the contract owner. Used for initial bootstrapping or operating a faucet.

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Number of tokens to mint; must be greater than zero |
| `recipient` | `principal` | Address to receive the minted tokens |

Returns `(ok uint)` on success.

---

#### `transfer-tokens`

```clarity
(transfer-tokens (amount uint) (sender principal) (recipient principal))
```

Transfers PLOT tokens from `sender` to `recipient`. The transaction sender must match the `sender` parameter.

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Number of tokens to transfer; must be greater than zero |
| `sender` | `principal` | Address sending the tokens; must equal `tx-sender` |
| `recipient` | `principal` | Address receiving the tokens |

Returns `(ok bool)` on success.

---

### Story Management

#### `create-story`

```clarity
(create-story (title (string-ascii 80)) (genre (string-ascii 40)) (synopsis (string-ascii 256)))
```

Creates a new collaborative story. The caller becomes the story author. Requires a minimum balance of 10 PLOT tokens.

| Parameter | Type | Description |
|---|---|---|
| `title` | `string-ascii 80` | Story title; must be at least one character |
| `genre` | `string-ascii 40` | Genre category |
| `synopsis` | `string-ascii 256` | Story summary; must be at least one character |

Returns `(ok uint)` containing the new story ID.

---

#### `close-story`

```clarity
(close-story (story-id uint))
```

Marks a story as completed or ended. Only the story author may close their own story. A closed story no longer accepts new chapters or votes.

| Parameter | Type | Description |
|---|---|---|
| `story-id` | `uint` | ID of the story to close |

Returns `(ok uint)` containing the story ID.

---

#### `update-synopsis`

```clarity
(update-synopsis (story-id uint) (new-synopsis (string-ascii 256)))
```

Updates the synopsis of an open story. Only callable by the story author while the story remains open.

| Parameter | Type | Description |
|---|---|---|
| `story-id` | `uint` | ID of the story to update |
| `new-synopsis` | `string-ascii 256` | Replacement synopsis text |

Returns `(ok true)` on success.

---

#### `follow-story`

```clarity
(follow-story (story-id uint))
```

Records the caller as a follower of the specified story. A principal may only follow a given story once at a time.

| Parameter | Type | Description |
|---|---|---|
| `story-id` | `uint` | ID of the story to follow |

Returns `(ok true)` on success.

---

#### `unfollow-story`

```clarity
(unfollow-story (story-id uint))
```

Removes the caller's follower record for the specified story.

| Parameter | Type | Description |
|---|---|---|
| `story-id` | `uint` | ID of the story to unfollow |

Returns `(ok true)` on success.

---

### Character Management

#### `add-character`

```clarity
(add-character (story-id uint) (name (string-ascii 60)) (description (string-ascii 256)))
```

Introduces a new character to a story. Only the story author may add characters, and only while the story is open. Characters are initialized as alive with no fate assigned.

| Parameter | Type | Description |
|---|---|---|
| `story-id` | `uint` | ID of the story this character belongs to |
| `name` | `string-ascii 60` | Character name; must be at least one character |
| `description` | `string-ascii 256` | Character description |

Returns `(ok uint)` containing the new character ID.

---

#### `set-character-fate`

```clarity
(set-character-fate (character-id uint) (is-alive bool) (fate (string-ascii 128)))
```

Updates a character's alive status and assigns a fate description. Only callable by the author of the story the character belongs to.

| Parameter | Type | Description |
|---|---|---|
| `character-id` | `uint` | ID of the character to update |
| `is-alive` | `bool` | Whether the character is currently alive |
| `fate` | `string-ascii 128` | Narrative description of the character's fate |

Returns `(ok true)` on success.

---

### Chapter Management

#### `add-chapter`

```clarity
(add-chapter (story-id uint) (title (string-ascii 80)) (content (string-ascii 512)) (author-note (string-ascii 256)) (vote-duration uint))
```

Adds a new chapter to an open story and immediately opens a voting window. Only the story author may call this function. Voting begins at the current block height and closes after `vote-duration` blocks.

| Parameter | Type | Description |
|---|---|---|
| `story-id` | `uint` | ID of the story to extend |
| `title` | `string-ascii 80` | Chapter title |
| `content` | `string-ascii 512` | Chapter body text |
| `author-note` | `string-ascii 256` | Author commentary or hints |
| `vote-duration` | `uint` | Number of blocks the vote stays open; must be between 144 and 10080 |

Returns `(ok uint)` containing the new chapter ID.

---

#### `add-choice`

```clarity
(add-choice (chapter-id uint) (label (string-ascii 80)) (description (string-ascii 256)))
```

Adds a branch choice to a chapter. Only the story author may add choices, the chapter must not be finalized, and the voting window must not have closed. A maximum of eight choices are allowed per chapter.

| Parameter | Type | Description |
|---|---|---|
| `chapter-id` | `uint` | ID of the chapter to add a choice to |
| `label` | `string-ascii 80` | Short name for the branch |
| `description` | `string-ascii 256` | Detailed description of this narrative direction |

Returns `(ok uint)` containing the choice index (zero-based).

---

### Voting

#### `cast-vote`

```clarity
(cast-vote (chapter-id uint) (choice-index uint) (stake-amount uint))
```

Casts a vote on a chapter branch by staking PLOT tokens. Each principal may only vote once per chapter. Tokens are transferred from the voter to the contract and held until finalization. Voting influence is proportional to the amount staked.

| Parameter | Type | Description |
|---|---|---|
| `chapter-id` | `uint` | ID of the chapter being voted on |
| `choice-index` | `uint` | Zero-based index of the choice to vote for |
| `stake-amount` | `uint` | Number of PLOT tokens to stake; minimum 1 |

Requirements:
- The parent story must be open.
- The current block must fall within the chapter's `vote-start` and `vote-end` range.
- The chapter must not be finalized.
- The caller must not have already voted on this chapter.
- At least one choice must exist and the `choice-index` must be valid.
- The caller must hold at least `stake-amount` PLOT tokens.

Returns `(ok true)` on success.

---

### Finalization and Rewards

#### `finalize-chapter`

```clarity
(finalize-chapter (chapter-id uint))
```

Closes the voting period for a chapter and determines the winning branch. Any principal may call this function once the `vote-end` block has passed. The winning choice is the one with the highest cumulative staked total. The author's 10 percent reward share is transferred from the contract automatically.

| Parameter | Type | Description |
|---|---|---|
| `chapter-id` | `uint` | ID of the chapter to finalize |

Returns `(ok uint)` containing the index of the winning choice.

---

#### `claim-voter-reward`

```clarity
(claim-voter-reward (chapter-id uint))
```

Claims the caller's share of the voter reward pool after a chapter is finalized. Only voters who backed the winning choice are eligible. The reward is proportional to the voter's stake relative to the total winning-side stake, applied against 90 percent of the chapter's staked pool.

| Parameter | Type | Description |
|---|---|---|
| `chapter-id` | `uint` | ID of the finalized chapter |

Requirements:
- The chapter must be finalized.
- The caller must have an unclaimed vote record on this chapter.
- The caller must have voted for the winning choice.

Returns `(ok uint)` containing the reward amount transferred.

---

#### `reclaim-losing-stake`

```clarity
(reclaim-losing-stake (chapter-id uint))
```

Returns the staked tokens to a voter who backed the losing choice. No bonus reward is given; only the original principal is returned.

| Parameter | Type | Description |
|---|---|---|
| `chapter-id` | `uint` | ID of the finalized chapter |

Requirements:
- The chapter must be finalized.
- The caller must have an unclaimed vote record on this chapter.
- The caller must have voted for a choice that is not the winning choice.

Returns `(ok uint)` containing the amount of staked tokens returned.

---

### Read-Only Queries

#### `get-story`

```clarity
(get-story (story-id uint))
```

Returns the full story record for the given ID, or `none` if not found.

---

#### `get-chapter`

```clarity
(get-chapter (chapter-id uint))
```

Returns the full chapter record for the given ID, or `none` if not found.

---

#### `get-chapter-by-number`

```clarity
(get-chapter-by-number (story-id uint) (chapter-number uint))
```

Returns the chapter record for a given story and sequential chapter number, or `none` if not found.

---

#### `get-choice`

```clarity
(get-choice (chapter-id uint) (choice-index uint))
```

Returns the choice record at the specified index for a given chapter, or `none` if not found.

---

#### `get-choice-count`

```clarity
(get-choice-count (chapter-id uint))
```

Returns a map containing the number of choices registered for a chapter.

---

#### `get-vote`

```clarity
(get-vote (chapter-id uint) (voter principal))
```

Returns the vote record for a specific voter on a specific chapter, or `none` if no vote was cast.

---

#### `get-character`

```clarity
(get-character (character-id uint))
```

Returns the character record for the given ID, or `none` if not found.

---

#### `get-story-character-count`

```clarity
(get-story-character-count (story-id uint))
```

Returns the number of characters associated with the given story.

---

#### `get-story-character`

```clarity
(get-story-character (story-id uint) (index uint))
```

Returns a character record by its position index within a story's character list, or `none` if not found.

---

#### `get-follower-count`

```clarity
(get-follower-count (story-id uint))
```

Returns the current follower count for a story.

---

#### `is-following`

```clarity
(is-following (story-id uint) (user principal))
```

Returns `true` if the specified principal is currently following the story, `false` otherwise.

---

#### `get-author-stats`

```clarity
(get-author-stats (author principal))
```

Returns the reputation record for an author containing `stories-created`, `total-votes-received`, and `total-rewards-earned`.

---

#### `get-token-balance`

```clarity
(get-token-balance (user principal))
```

Returns the PLOT token balance for the specified principal.

---

#### `get-total-supply`

```clarity
(get-total-supply)
```

Returns the total supply of PLOT tokens currently in circulation.

---

#### `get-platform-stats`

```clarity
(get-platform-stats)
```

Returns a summary of platform-wide statistics including `total-stories`, `total-votes`, `next-story-id`, `next-chapter-id`, `next-character-id`, and `current-block`.

---

#### `is-voting-active`

```clarity
(is-voting-active (chapter-id uint))
```

Returns `true` if the chapter's voting window is currently open and the chapter has not been finalized.

---

#### `get-chapter-results`

```clarity
(get-chapter-results (chapter-id uint))
```

Returns a summary of finalized voting results for a chapter including `winning-choice`, `total-votes`, `staked-pool`, and `is-finalized`. Returns `none` if the chapter has not yet been finalized.

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| `u100` | `ERR-NOT-OWNER` | Caller is not the contract owner |
| `u101` | `ERR-STORY-NOT-FOUND` | No story exists with the given ID |
| `u102` | `ERR-CHAPTER-NOT-FOUND` | No chapter exists with the given ID |
| `u103` | `ERR-CHOICE-NOT-FOUND` | No choice exists at the given index, or caller voted for the wrong side |
| `u104` | `ERR-ALREADY-VOTED` | Caller has already voted on this chapter, or already follows this story |
| `u105` | `ERR-VOTING-CLOSED` | The voting window is not currently active |
| `u106` | `ERR-VOTING-OPEN` | Action requires voting to be closed |
| `u107` | `ERR-STORY-CLOSED` | The story is no longer open |
| `u108` | `ERR-STORY-OPEN` | Action requires the story to be closed |
| `u109` | `ERR-INVALID-TITLE` | Title or name field is empty |
| `u110` | `ERR-INVALID-CONTENT` | Content or synopsis field is empty |
| `u111` | `ERR-INVALID-CHOICE` | Choice label is empty |
| `u112` | `ERR-NO-CHOICES` | Chapter has no choices registered |
| `u113` | `ERR-ALREADY-FINALIZED` | Chapter is already finalized, or reward already claimed |
| `u114` | `ERR-NOT-FINALIZED` | Chapter has not yet been finalized |
| `u115` | `ERR-INSUFFICIENT-TOKENS` | Caller does not hold enough PLOT tokens |
| `u116` | `ERR-NOT-AUTHOR` | Caller is not the story author, or sender mismatch |
| `u117` | `ERR-INVALID-DURATION` | Vote duration is outside the allowed range |
| `u118` | `ERR-MAX-CHOICES-REACHED` | Chapter already has the maximum number of choices |
| `u119` | `ERR-CHARACTER-NOT-FOUND` | No character exists with the given ID |
| `u120` | `ERR-TRANSFER-FAILED` | Token transfer failed |
| `u121` | `ERR-ZERO-AMOUNT` | Amount must be greater than zero |
| `u122` | `ERR-NOT-FOUND` | Generic not-found error (e.g., no follow record) |

---

## Reward Mechanics

When a chapter is finalized the staked pool is split as follows:

```
Author reward  = staked-pool * 10 / 100
Voter pool     = staked-pool * 90 / 100

Individual voter reward = (voter-pool * voter-stake) / winning-side-total-stake
```

Winning-side voters call `claim-voter-reward` to receive their proportional share. Losing-side voters call `reclaim-losing-stake` to recover their original principal. Both actions mark the vote record as `rewarded: true`, preventing double claims.

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (optional, for frontend integrations)
- A Stacks wallet such as [Leather](https://leather.io/) or [Xverse](https://www.xverse.app/) for mainnet/testnet interaction

### Install Clarinet

```bash
# macOS (Homebrew)
brew install clarinet

# Or via the installer script
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin
```

Verify the installation:

```bash
clarinet --version
```

### Clone and Set Up the Project

```bash
git clone <repository-url>
cd plottwist
```

If initializing from scratch:

```bash
clarinet new plottwist
cd plottwist
```

Place the contract file at `contracts/plottwist.clar`.

Register the contract in `Clarinet.toml`:

```toml
[contracts.plottwist]
path = "contracts/plottwist.clar"
clarity_version = 2
epoch = "2.5"
```

### Run Tests

```bash
# Check the contract for syntax and analysis errors
clarinet check

# Open the interactive console
clarinet console

# Run the test suite (if tests are present under /tests)
clarinet test
```

---

## Deployment

### Local Development (Devnet)

Start a local Stacks devnet:

```bash
clarinet devnet start
```

This launches a local Stacks node, Bitcoin node, and Stacks API instance. The contract is deployed automatically to the devnet based on your `Clarinet.toml` configuration.

### Testnet Deployment

1. Configure your deployer account in `settings/Testnet.toml` with a funded testnet address. Obtain testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Deploy using the Clarinet deploy command:

```bash
clarinet deployments apply --testnet
```

3. Confirm the deployment by searching for your contract address on the [Stacks testnet explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet Deployment

1. Ensure your deployer wallet holds sufficient STX to cover transaction fees.

2. Generate a deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Review the generated plan at `deployments/default.mainnet-plan.yaml`.

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

5. Confirm the deployed contract address on the [Stacks explorer](https://explorer.hiro.so/).

---

## Usage Walkthrough

The following sequence illustrates the full lifecycle of a PlotTwist story using Clarinet console commands.

**1. Mint tokens to an author account**

```clarity
(contract-call? .plottwist mint-tokens u100 'ST1AUTHOR...)
```

**2. Create a story**

```clarity
(contract-call? .plottwist create-story "The Hollow King" "Fantasy" "A monarch discovers the throne was cursed before his birth.")
```

**3. Add a chapter and define choices**

```clarity
(contract-call? .plottwist add-chapter u1 "The First Court" "The king convenes his advisors..." "Who speaks first matters." u288)

(contract-call? .plottwist add-choice u1 "Trust the Spymaster" "Reveal the curse to the spymaster alone.")
(contract-call? .plottwist add-choice u1 "Call a Public Council" "Announce the curse openly to the court.")
```

**4. Cast votes from community members**

```clarity
;; Voter A backs choice 0 with 20 tokens
(contract-call? .plottwist cast-vote u1 u0 u20)

;; Voter B backs choice 1 with 35 tokens
(contract-call? .plottwist cast-vote u1 u1 u35)
```

**5. Finalize the chapter after the vote window closes**

```clarity
(contract-call? .plottwist finalize-chapter u1)
```

**6. Claim rewards**

```clarity
;; Winning voter claims reward
(contract-call? .plottwist claim-voter-reward u1)

;; Losing voter reclaims principal
(contract-call? .plottwist reclaim-losing-stake u1)
```

**7. Query results**

```clarity
(contract-call? .plottwist get-chapter-results u1)
(contract-call? .plottwist get-platform-stats)
```