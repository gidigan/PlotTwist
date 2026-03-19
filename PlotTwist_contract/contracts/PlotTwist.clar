;; PlotTwist - Collaborative Fiction Engine
;; Community votes steer plot arcs, character fates, and story branches.
;; Each story has chapters; each chapter has branching choices voted on by token holders.

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER            (err u100))
(define-constant ERR-STORY-NOT-FOUND      (err u101))
(define-constant ERR-CHAPTER-NOT-FOUND    (err u102))
(define-constant ERR-CHOICE-NOT-FOUND     (err u103))
(define-constant ERR-ALREADY-VOTED        (err u104))
(define-constant ERR-VOTING-CLOSED        (err u105))
(define-constant ERR-VOTING-OPEN          (err u106))
(define-constant ERR-STORY-CLOSED         (err u107))
(define-constant ERR-STORY-OPEN           (err u108))
(define-constant ERR-INVALID-TITLE        (err u109))
(define-constant ERR-INVALID-CONTENT      (err u110))
(define-constant ERR-INVALID-CHOICE       (err u111))
(define-constant ERR-NO-CHOICES           (err u112))
(define-constant ERR-ALREADY-FINALIZED    (err u113))
(define-constant ERR-NOT-FINALIZED        (err u114))
(define-constant ERR-INSUFFICIENT-TOKENS  (err u115))
(define-constant ERR-NOT-AUTHOR           (err u116))
(define-constant ERR-INVALID-DURATION     (err u117))
(define-constant ERR-MAX-CHOICES-REACHED  (err u118))
(define-constant ERR-CHARACTER-NOT-FOUND  (err u119))
(define-constant ERR-TRANSFER-FAILED      (err u120))
(define-constant ERR-ZERO-AMOUNT          (err u121))
(define-constant ERR-NOT-FOUND            (err u122))

;; Governance parameters
(define-constant MIN-VOTE-DURATION        u144)    ;; ~1 day in blocks
(define-constant MAX-VOTE-DURATION        u10080)  ;; ~70 days in blocks
(define-constant MAX-CHOICES-PER-CHAPTER  u8)
(define-constant MIN-TOKENS-TO-VOTE       u1)
(define-constant MIN-TOKENS-TO-CREATE     u10)
(define-constant AUTHOR-REWARD-PERCENT    u10)     ;; 10% of staked pool goes to author on finalize
(define-constant VOTER-REWARD-POOL        u90)     ;; 90% distributed to winning-side voters

;; ============================================================
;; Fungible Token - PLOT governance token
;; ============================================================

(define-fungible-token PLOT)

;; ============================================================
;; Data Maps and Vars
;; ============================================================

(define-data-var next-story-id     uint u1)
(define-data-var next-chapter-id   uint u1)
(define-data-var next-character-id uint u1)
(define-data-var total-stories-created uint u0)
(define-data-var total-votes-cast      uint u0)

;; Story record
(define-map stories
  { story-id: uint }
  {
    author:          principal,
    title:           (string-ascii 80),
    genre:           (string-ascii 40),
    synopsis:        (string-ascii 256),
    is-open:         bool,
    current-chapter: uint,
    chapter-count:   uint,
    created-at:      uint,
    closed-at:       uint,
    total-staked:    uint
  }
)

;; Chapter record - one node per story arc branch point
(define-map chapters
  { chapter-id: uint }
  {
    story-id:       uint,
    chapter-number: uint,
    title:          (string-ascii 80),
    content:        (string-ascii 512),
    author-note:    (string-ascii 256),
    vote-start:     uint,
    vote-end:       uint,
    is-finalized:   bool,
    winning-choice: uint,
    total-votes:    uint,
    staked-pool:    uint
  }
)

;; Index: story-id + chapter-number -> chapter-id
(define-map story-chapter-index
  { story-id: uint, chapter-number: uint }
  { chapter-id: uint }
)

;; Branch choice for a chapter
(define-map choices
  { chapter-id: uint, choice-index: uint }
  {
    label:        (string-ascii 80),
    description:  (string-ascii 256),
    vote-count:   uint,
    staked-total: uint
  }
)

;; Track number of choices per chapter
(define-map chapter-choice-count
  { chapter-id: uint }
  { count: uint }
)

;; Character record - characters whose fates can be voted on
(define-map characters
  { character-id: uint }
  {
    story-id:              uint,
    name:                  (string-ascii 60),
    description:           (string-ascii 256),
    is-alive:              bool,
    fate:                  (string-ascii 128),
    introduced-at-chapter: uint
  }
)

;; story-id -> total character count
(define-map story-character-count
  { story-id: uint }
  { count: uint }
)

;; story-id + index -> character-id
(define-map story-character-index
  { story-id: uint, index: uint }
  { character-id: uint }
)

;; Vote record per voter per chapter
(define-map votes
  { chapter-id: uint, voter: principal }
  {
    choice-index:  uint,
    tokens-staked: uint,
    block-height:  uint,
    rewarded:      bool
  }
)

;; Story follower / subscriber tracking
(define-map story-followers
  { story-id: uint, follower: principal }
  { following: bool, followed-at: uint }
)

(define-map follower-count
  { story-id: uint }
  { count: uint }
)

;; Author reputation and reward history
(define-map author-stats
  { author: principal }
  {
    stories-created:      uint,
    total-votes-received: uint,
    total-rewards-earned: uint
  }
)

;; ============================================================
;; Private Helpers
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (voting-is-active (chapter-id uint))
  (match (map-get? chapters { chapter-id: chapter-id })
    ch (and
          (>= stacks-block-height (get vote-start ch))
          (<= stacks-block-height (get vote-end ch))
          (not (get is-finalized ch)))
    false
  )
)

(define-private (update-author-stats (author principal) (votes-delta uint) (rewards-delta uint))
  (let ((existing (default-to
                    { stories-created: u0, total-votes-received: u0, total-rewards-earned: u0 }
                    (map-get? author-stats { author: author }))))
    (map-set author-stats
      { author: author }
      {
        stories-created:      (get stories-created existing),
        total-votes-received: (+ (get total-votes-received existing) votes-delta),
        total-rewards-earned: (+ (get total-rewards-earned existing) rewards-delta)
      }
    )
  )
)

(define-private (increment-story-count (author principal))
  (let ((existing (default-to
                    { stories-created: u0, total-votes-received: u0, total-rewards-earned: u0 }
                    (map-get? author-stats { author: author }))))
    (map-set author-stats
      { author: author }
      (merge existing { stories-created: (+ (get stories-created existing) u1) })
    )
  )
)

(define-private (get-choice-stake (chapter-id uint) (choice-index uint))
  (match (map-get? choices { chapter-id: chapter-id, choice-index: choice-index })
    c (get staked-total c)
    u0
  )
)

;; Determine the winning choice index by comparing staked totals across all 8 slots
(define-private (find-winning-choice (chapter-id uint) (total-choices uint))
  (let (
    (c0 (get-choice-stake chapter-id u0))
    (c1 (get-choice-stake chapter-id u1))
    (c2 (get-choice-stake chapter-id u2))
    (c3 (get-choice-stake chapter-id u3))
    (c4 (get-choice-stake chapter-id u4))
    (c5 (get-choice-stake chapter-id u5))
    (c6 (get-choice-stake chapter-id u6))
    (c7 (get-choice-stake chapter-id u7))
  )
    (let (
      (best-idx-1 (if (and (> total-choices u1) (> c1 c0)) u1 u0))
      (best-val-1 (if (> c1 c0) c1 c0))
      (best-idx-2 (if (and (> total-choices u2) (> c2 best-val-1)) u2 best-idx-1))
      (best-val-2 (if (and (> total-choices u2) (> c2 best-val-1)) c2 best-val-1))
      (best-idx-3 (if (and (> total-choices u3) (> c3 best-val-2)) u3 best-idx-2))
      (best-val-3 (if (and (> total-choices u3) (> c3 best-val-2)) c3 best-val-2))
      (best-idx-4 (if (and (> total-choices u4) (> c4 best-val-3)) u4 best-idx-3))
      (best-val-4 (if (and (> total-choices u4) (> c4 best-val-3)) c4 best-val-3))
      (best-idx-5 (if (and (> total-choices u5) (> c5 best-val-4)) u5 best-idx-4))
      (best-val-5 (if (and (> total-choices u5) (> c5 best-val-4)) c5 best-val-4))
      (best-idx-6 (if (and (> total-choices u6) (> c6 best-val-5)) u6 best-idx-5))
      (best-val-6 (if (and (> total-choices u6) (> c6 best-val-5)) c6 best-val-5))
      (best-idx-7 (if (and (> total-choices u7) (> c7 best-val-6)) u7 best-idx-6))
    )
      best-idx-7
    )
  )
)

;; ============================================================
;; Token Administration
;; ============================================================

;; Mint PLOT tokens - only contract owner (bootstrapping / faucet)
(define-public (mint-tokens (amount uint) (recipient principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (ft-mint? PLOT amount recipient)
  )
)

;; Transfer PLOT tokens between principals
(define-public (transfer-tokens (amount uint) (sender principal) (recipient principal))
  (begin
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (asserts! (is-eq tx-sender sender) ERR-NOT-AUTHOR)
    (ft-transfer? PLOT amount sender recipient)
  )
)

;; ============================================================
;; Story Management
;; ============================================================

;; Create a new collaborative story
(define-public (create-story
    (title    (string-ascii 80))
    (genre    (string-ascii 40))
    (synopsis (string-ascii 256)))
  (let (
    (story-id (var-get next-story-id))
    (balance  (ft-get-balance PLOT tx-sender))
  )
    (asserts! (>= (len title) u1)    ERR-INVALID-TITLE)
    (asserts! (>= (len synopsis) u1) ERR-INVALID-CONTENT)
    (asserts! (>= balance MIN-TOKENS-TO-CREATE) ERR-INSUFFICIENT-TOKENS)

    (map-set stories
      { story-id: story-id }
      {
        author:          tx-sender,
        title:           title,
        genre:           genre,
        synopsis:        synopsis,
        is-open:         true,
        current-chapter: u0,
        chapter-count:   u0,
        created-at:      stacks-block-height,
        closed-at:       u0,
        total-staked:    u0
      }
    )
    (map-set story-character-count { story-id: story-id } { count: u0 })
    (map-set follower-count        { story-id: story-id } { count: u0 })
    (var-set next-story-id (+ story-id u1))
    (var-set total-stories-created (+ (var-get total-stories-created) u1))
    (increment-story-count tx-sender)
    (ok story-id)
  )
)

;; Close a story (author only) - marks it as completed / ended
(define-public (close-story (story-id uint))
  (let ((story (unwrap! (map-get? stories { story-id: story-id }) ERR-STORY-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get author story)) ERR-NOT-AUTHOR)
    (asserts! (get is-open story) ERR-STORY-CLOSED)
    (map-set stories
      { story-id: story-id }
      (merge story { is-open: false, closed-at: stacks-block-height })
    )
    (ok story-id)
  )
)

;; Update story synopsis (author only, story must be open)
(define-public (update-synopsis (story-id uint) (new-synopsis (string-ascii 256)))
  (let ((story (unwrap! (map-get? stories { story-id: story-id }) ERR-STORY-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get author story)) ERR-NOT-AUTHOR)
    (asserts! (get is-open story) ERR-STORY-CLOSED)
    (asserts! (>= (len new-synopsis) u1) ERR-INVALID-CONTENT)
    (map-set stories
      { story-id: story-id }
      (merge story { synopsis: new-synopsis })
    )
    (ok true)
  )
)

;; Follow a story to signal interest and receive update notifications off-chain
(define-public (follow-story (story-id uint))
  (let (
    (fc       (default-to { count: u0 } (map-get? follower-count { story-id: story-id })))
    (existing (map-get? story-followers { story-id: story-id, follower: tx-sender }))
  )
    (asserts! (is-some (map-get? stories { story-id: story-id })) ERR-STORY-NOT-FOUND)
    (asserts!
      (or (is-none existing) (not (get following (unwrap-panic existing))))
      ERR-ALREADY-VOTED
    )
    (map-set story-followers
      { story-id: story-id, follower: tx-sender }
      { following: true, followed-at: stacks-block-height }
    )
    (map-set follower-count
      { story-id: story-id }
      { count: (+ (get count fc) u1) }
    )
    (ok true)
  )
)

;; Unfollow a story
(define-public (unfollow-story (story-id uint))
  (let (
    (fc       (default-to { count: u0 } (map-get? follower-count { story-id: story-id })))
    (existing (unwrap! (map-get? story-followers { story-id: story-id, follower: tx-sender }) ERR-NOT-FOUND))
  )
    (asserts! (get following existing) ERR-NOT-FOUND)
    (map-set story-followers
      { story-id: story-id, follower: tx-sender }
      (merge existing { following: false })
    )
    (map-set follower-count
      { story-id: story-id }
      { count: (if (> (get count fc) u0) (- (get count fc) u1) u0) }
    )
    (ok true)
  )
)

;; ============================================================
;; Character Management
;; ============================================================

;; Add a character to a story (author only)
(define-public (add-character
    (story-id    uint)
    (name        (string-ascii 60))
    (description (string-ascii 256)))
  (let (
    (story   (unwrap! (map-get? stories { story-id: story-id }) ERR-STORY-NOT-FOUND))
    (char-id (var-get next-character-id))
    (sc      (default-to { count: u0 } (map-get? story-character-count { story-id: story-id })))
  )
    (asserts! (is-eq tx-sender (get author story)) ERR-NOT-AUTHOR)
    (asserts! (get is-open story) ERR-STORY-CLOSED)
    (asserts! (>= (len name) u1) ERR-INVALID-TITLE)

    (map-set characters
      { character-id: char-id }
      {
        story-id:              story-id,
        name:                  name,
        description:           description,
        is-alive:              true,
        fate:                  "",
        introduced-at-chapter: (get chapter-count story)
      }
    )
    (map-set story-character-index
      { story-id: story-id, index: (get count sc) }
      { character-id: char-id }
    )
    (map-set story-character-count
      { story-id: story-id }
      { count: (+ (get count sc) u1) }
    )
    (var-set next-character-id (+ char-id u1))
    (ok char-id)
  )
)

;; Update a character's alive status and fate description (author only)
(define-public (set-character-fate
    (character-id uint)
    (is-alive     bool)
    (fate         (string-ascii 128)))
  (let (
    (char  (unwrap! (map-get? characters { character-id: character-id }) ERR-CHARACTER-NOT-FOUND))
    (story (unwrap! (map-get? stories { story-id: (get story-id char) }) ERR-STORY-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get author story)) ERR-NOT-AUTHOR)
    (map-set characters
      { character-id: character-id }
      (merge char { is-alive: is-alive, fate: fate })
    )
    (ok true)
  )
)

;; ============================================================
;; Chapter Management
;; ============================================================

;; Add a new chapter to an open story (author only)
;; vote-duration is the number of Stacks blocks the voting window stays open
(define-public (add-chapter
    (story-id      uint)
    (title         (string-ascii 80))
    (content       (string-ascii 512))
    (author-note   (string-ascii 256))
    (vote-duration uint))
  (let (
    (story      (unwrap! (map-get? stories { story-id: story-id }) ERR-STORY-NOT-FOUND))
    (chapter-id (var-get next-chapter-id))
    (chap-num   (+ (get chapter-count story) u1))
    (vote-start stacks-block-height)
    (vote-end   (+ stacks-block-height vote-duration))
  )
    (asserts! (is-eq tx-sender (get author story)) ERR-NOT-AUTHOR)
    (asserts! (get is-open story) ERR-STORY-CLOSED)
    (asserts! (>= (len title) u1)   ERR-INVALID-TITLE)
    (asserts! (>= (len content) u1) ERR-INVALID-CONTENT)
    (asserts! (>= vote-duration MIN-VOTE-DURATION) ERR-INVALID-DURATION)
    (asserts! (<= vote-duration MAX-VOTE-DURATION) ERR-INVALID-DURATION)

    (map-set chapters
      { chapter-id: chapter-id }
      {
        story-id:       story-id,
        chapter-number: chap-num,
        title:          title,
        content:        content,
        author-note:    author-note,
        vote-start:     vote-start,
        vote-end:       vote-end,
        is-finalized:   false,
        winning-choice: u0,
        total-votes:    u0,
        staked-pool:    u0
      }
    )
    (map-set chapter-choice-count { chapter-id: chapter-id } { count: u0 })
    (map-set story-chapter-index
      { story-id: story-id, chapter-number: chap-num }
      { chapter-id: chapter-id }
    )
    (map-set stories
      { story-id: story-id }
      (merge story {
        chapter-count:   chap-num,
        current-chapter: chapter-id
      })
    )
    (var-set next-chapter-id (+ chapter-id u1))
    (ok chapter-id)
  )
)

;; Add a branch choice to a chapter (author only, before voting window closes)
(define-public (add-choice
    (chapter-id  uint)
    (label       (string-ascii 80))
    (description (string-ascii 256)))
  (let (
    (chapter (unwrap! (map-get? chapters { chapter-id: chapter-id }) ERR-CHAPTER-NOT-FOUND))
    (story   (unwrap! (map-get? stories { story-id: (get story-id chapter) }) ERR-STORY-NOT-FOUND))
    (cc      (default-to { count: u0 } (map-get? chapter-choice-count { chapter-id: chapter-id })))
    (idx     (get count cc))
  )
    (asserts! (is-eq tx-sender (get author story)) ERR-NOT-AUTHOR)
    (asserts! (not (get is-finalized chapter)) ERR-ALREADY-FINALIZED)
    (asserts! (<= stacks-block-height (get vote-end chapter)) ERR-VOTING-CLOSED)
    (asserts! (>= (len label) u1) ERR-INVALID-CHOICE)
    (asserts! (< idx MAX-CHOICES-PER-CHAPTER) ERR-MAX-CHOICES-REACHED)

    (map-set choices
      { chapter-id: chapter-id, choice-index: idx }
      {
        label:        label,
        description:  description,
        vote-count:   u0,
        staked-total: u0
      }
    )
    (map-set chapter-choice-count { chapter-id: chapter-id } { count: (+ idx u1) })
    (ok idx)
  )
)

;; ============================================================
;; Voting
;; ============================================================

;; Cast a vote on a chapter branch by staking PLOT tokens
;; Voters with more tokens exert proportionally more influence (token-weighted voting)
(define-public (cast-vote
    (chapter-id   uint)
    (choice-index uint)
    (stake-amount uint))
  (let (
    (chapter  (unwrap! (map-get? chapters { chapter-id: chapter-id }) ERR-CHAPTER-NOT-FOUND))
    (story    (unwrap! (map-get? stories { story-id: (get story-id chapter) }) ERR-STORY-NOT-FOUND))
    (cc       (default-to { count: u0 } (map-get? chapter-choice-count { chapter-id: chapter-id })))
    (choice   (unwrap! (map-get? choices { chapter-id: chapter-id, choice-index: choice-index }) ERR-CHOICE-NOT-FOUND))
    (balance  (ft-get-balance PLOT tx-sender))
    (existing (map-get? votes { chapter-id: chapter-id, voter: tx-sender }))
  )
    (asserts! (get is-open story)                                           ERR-STORY-CLOSED)
    (asserts! (>= stacks-block-height (get vote-start chapter))            ERR-VOTING-CLOSED)
    (asserts! (<= stacks-block-height (get vote-end chapter))              ERR-VOTING-CLOSED)
    (asserts! (not (get is-finalized chapter))                             ERR-ALREADY-FINALIZED)
    (asserts! (is-none existing)                                           ERR-ALREADY-VOTED)
    (asserts! (> (get count cc) u0)                                        ERR-NO-CHOICES)
    (asserts! (< choice-index (get count cc))                              ERR-CHOICE-NOT-FOUND)
    (asserts! (>= stake-amount MIN-TOKENS-TO-VOTE)                         ERR-INSUFFICIENT-TOKENS)
    (asserts! (>= balance stake-amount)                                    ERR-INSUFFICIENT-TOKENS)

    ;; Stake PLOT tokens into the chapter pool held by the contract
    (try! (ft-transfer? PLOT stake-amount tx-sender (as-contract tx-sender)))

    ;; Record vote
    (map-set votes
      { chapter-id: chapter-id, voter: tx-sender }
      {
        choice-index:  choice-index,
        tokens-staked: stake-amount,
        block-height:  stacks-block-height,
        rewarded:      false
      }
    )

    ;; Update choice tally
    (map-set choices
      { chapter-id: chapter-id, choice-index: choice-index }
      (merge choice {
        vote-count:   (+ (get vote-count choice) u1),
        staked-total: (+ (get staked-total choice) stake-amount)
      })
    )

    ;; Update chapter pool totals
    (map-set chapters
      { chapter-id: chapter-id }
      (merge chapter {
        total-votes: (+ (get total-votes chapter) u1),
        staked-pool: (+ (get staked-pool chapter) stake-amount)
      })
    )

    ;; Accumulate story-level staked total
    (map-set stories
      { story-id: (get story-id chapter) }
      (merge story { total-staked: (+ (get total-staked story) stake-amount) })
    )

    ;; Increment global vote counter
    (var-set total-votes-cast (+ (var-get total-votes-cast) u1))

    ;; Credit the author with one vote received
    (update-author-stats (get author story) u1 u0)

    (ok true)
  )
)

;; ============================================================
;; Finalization and Rewards
;; ============================================================

;; Finalize a chapter after its voting period ends - determines winning branch
;; Anyone can call this once the vote window has passed
(define-public (finalize-chapter (chapter-id uint))
  (let (
    (chapter (unwrap! (map-get? chapters { chapter-id: chapter-id }) ERR-CHAPTER-NOT-FOUND))
    (story   (unwrap! (map-get? stories { story-id: (get story-id chapter) }) ERR-STORY-NOT-FOUND))
    (cc      (default-to { count: u0 } (map-get? chapter-choice-count { chapter-id: chapter-id })))
  )
    (asserts! (not (get is-finalized chapter))               ERR-ALREADY-FINALIZED)
    (asserts! (> stacks-block-height (get vote-end chapter)) ERR-VOTING-OPEN)
    (asserts! (> (get count cc) u0)                         ERR-NO-CHOICES)

    (let (
      (winner     (find-winning-choice chapter-id (get count cc)))
      (pool       (get staked-pool chapter))
      (author-cut (/ (* pool AUTHOR-REWARD-PERCENT) u100))
    )
      ;; Mark chapter finalized with the computed winning choice
      (map-set chapters
        { chapter-id: chapter-id }
        (merge chapter { is-finalized: true, winning-choice: winner })
      )

      ;; Transfer author's reward share from the contract
      (if (> author-cut u0)
        (try! (as-contract (ft-transfer? PLOT author-cut tx-sender (get author story))))
        true
      )

      ;; Record the reward in author stats
      (update-author-stats (get author story) u0 author-cut)

      (ok winner)
    )
  )
)

;; Claim voter reward after chapter is finalized
;; Only winning-side voters receive a share of the reward pool
;; Reward is proportional to the voter's share of the winning stake
(define-public (claim-voter-reward (chapter-id uint))
  (let (
    (chapter  (unwrap! (map-get? chapters { chapter-id: chapter-id }) ERR-CHAPTER-NOT-FOUND))
    (vote-rec (unwrap! (map-get? votes { chapter-id: chapter-id, voter: tx-sender }) ERR-CHOICE-NOT-FOUND))
  )
    (asserts! (get is-finalized chapter)                                       ERR-NOT-FINALIZED)
    (asserts! (not (get rewarded vote-rec))                                    ERR-ALREADY-FINALIZED)
    ;; Must be on the winning side
    (asserts! (is-eq (get choice-index vote-rec) (get winning-choice chapter)) ERR-CHOICE-NOT-FOUND)

    (let (
      (pool          (get staked-pool chapter))
      (voter-pool    (/ (* pool VOTER-REWARD-POOL) u100))
      (winning-data  (unwrap!
                       (map-get? choices { chapter-id: chapter-id, choice-index: (get winning-choice chapter) })
                       ERR-CHOICE-NOT-FOUND))
      (winning-stake (get staked-total winning-data))
      (voter-stake   (get tokens-staked vote-rec))
      (reward        (if (> winning-stake u0)
                       (/ (* voter-pool voter-stake) winning-stake)
                       u0))
    )
      ;; Mark voter reward as claimed
      (map-set votes
        { chapter-id: chapter-id, voter: tx-sender }
        (merge vote-rec { rewarded: true })
      )

      ;; Send reward tokens from contract to voter
      (if (> reward u0)
        (try! (as-contract (ft-transfer? PLOT reward tx-sender tx-sender)))
        true
      )

      (ok reward)
    )
  )
)

;; Reclaim staked tokens for losing-side voters (principal returned, no bonus reward)
(define-public (reclaim-losing-stake (chapter-id uint))
  (let (
    (chapter  (unwrap! (map-get? chapters { chapter-id: chapter-id }) ERR-CHAPTER-NOT-FOUND))
    (vote-rec (unwrap! (map-get? votes { chapter-id: chapter-id, voter: tx-sender }) ERR-CHOICE-NOT-FOUND))
  )
    (asserts! (get is-finalized chapter)    ERR-NOT-FINALIZED)
    (asserts! (not (get rewarded vote-rec)) ERR-ALREADY-FINALIZED)
    ;; Only losing-side voters use this path
    (asserts!
      (not (is-eq (get choice-index vote-rec) (get winning-choice chapter)))
      ERR-CHOICE-NOT-FOUND
    )

    (let ((voter-stake (get tokens-staked vote-rec)))
      (map-set votes
        { chapter-id: chapter-id, voter: tx-sender }
        (merge vote-rec { rewarded: true })
      )
      (if (> voter-stake u0)
        (try! (as-contract (ft-transfer? PLOT voter-stake tx-sender tx-sender)))
        true
      )
      (ok voter-stake)
    )
  )
)

;; ============================================================
;; Read-Only Queries
;; ============================================================

(define-read-only (get-story (story-id uint))
  (map-get? stories { story-id: story-id })
)

(define-read-only (get-chapter (chapter-id uint))
  (map-get? chapters { chapter-id: chapter-id })
)

(define-read-only (get-chapter-by-number (story-id uint) (chapter-number uint))
  (match (map-get? story-chapter-index { story-id: story-id, chapter-number: chapter-number })
    idx (map-get? chapters { chapter-id: (get chapter-id idx) })
    none
  )
)

(define-read-only (get-choice (chapter-id uint) (choice-index uint))
  (map-get? choices { chapter-id: chapter-id, choice-index: choice-index })
)

(define-read-only (get-choice-count (chapter-id uint))
  (default-to { count: u0 } (map-get? chapter-choice-count { chapter-id: chapter-id }))
)

(define-read-only (get-vote (chapter-id uint) (voter principal))
  (map-get? votes { chapter-id: chapter-id, voter: voter })
)

(define-read-only (get-character (character-id uint))
  (map-get? characters { character-id: character-id })
)

(define-read-only (get-story-character-count (story-id uint))
  (default-to { count: u0 } (map-get? story-character-count { story-id: story-id }))
)

(define-read-only (get-story-character (story-id uint) (index uint))
  (match (map-get? story-character-index { story-id: story-id, index: index })
    idx (map-get? characters { character-id: (get character-id idx) })
    none
  )
)

(define-read-only (get-follower-count (story-id uint))
  (default-to { count: u0 } (map-get? follower-count { story-id: story-id }))
)

(define-read-only (is-following (story-id uint) (user principal))
  (match (map-get? story-followers { story-id: story-id, follower: user })
    f (get following f)
    false
  )
)

(define-read-only (get-author-stats (author principal))
  (default-to
    { stories-created: u0, total-votes-received: u0, total-rewards-earned: u0 }
    (map-get? author-stats { author: author })
  )
)

(define-read-only (get-token-balance (user principal))
  (ft-get-balance PLOT user)
)

(define-read-only (get-total-supply)
  (ft-get-supply PLOT)
)

(define-read-only (get-platform-stats)
  {
    total-stories:     (var-get total-stories-created),
    total-votes:       (var-get total-votes-cast),
    next-story-id:     (var-get next-story-id),
    next-chapter-id:   (var-get next-chapter-id),
    next-character-id: (var-get next-character-id),
    current-block:     stacks-block-height
  }
)

(define-read-only (is-voting-active (chapter-id uint))
  (voting-is-active chapter-id)
)

(define-read-only (get-chapter-results (chapter-id uint))
  (match (map-get? chapters { chapter-id: chapter-id })
    chapter
    (if (get is-finalized chapter)
      (some {
        winning-choice: (get winning-choice chapter),
        total-votes:    (get total-votes chapter),
        staked-pool:    (get staked-pool chapter),
        is-finalized:   true
      })
      none
    )
    none
  )
)
