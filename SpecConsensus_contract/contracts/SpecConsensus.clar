;; title: SpecConsensus
;; version: 1.0.0
;; summary: On-chain coordination for industry-wide adoption of technical specifications
;; description: SpecConsensus enables organisations to propose, review, vote on,
;;   and ratify technical specifications and best-practice frameworks. Proposals
;;   move through a governed lifecycle (draft -> review -> voting -> ratified/rejected)
;;   and every state transition is recorded immutably on-chain.

;; ============================================================================
;; Constants
;; ============================================================================

;; Contract deployer is the initial admin
(define-constant CONTRACT_OWNER tx-sender)

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_STATUS (err u102))
(define-constant ERR_ALREADY_VOTED (err u103))
(define-constant ERR_VOTING_CLOSED (err u104))
(define-constant ERR_INVALID_INPUT (err u105))
(define-constant ERR_NOT_MEMBER (err u106))
(define-constant ERR_ALREADY_MEMBER (err u107))
(define-constant ERR_PROPOSAL_EXISTS (err u108))
(define-constant ERR_VOTING_NOT_ENDED (err u109))
(define-constant ERR_ALREADY_FINALIZED (err u110))

;; Proposal status codes
(define-constant STATUS_DRAFT u0)
(define-constant STATUS_REVIEW u1)
(define-constant STATUS_VOTING u2)
(define-constant STATUS_RATIFIED u3)
(define-constant STATUS_REJECTED u4)

;; Governance parameters
(define-constant VOTING_PERIOD u144) ;; ~1 day in blocks (10-min blocks)
(define-constant QUORUM_PERCENT u30) ;; 30% of members must vote
(define-constant APPROVAL_PERCENT u60) ;; 60% approval to ratify

;; ============================================================================
;; Data Variables
;; ============================================================================

(define-data-var proposal-counter uint u0)
(define-data-var member-count uint u0)

;; ============================================================================
;; Data Maps
;; ============================================================================

;; Core proposal storage
(define-map proposals uint {
    title: (string-ascii 80),
    spec-uri: (string-ascii 256),
    category: (string-ascii 40),
    author: principal,
    status: uint,
    created-at: uint,
    vote-start-block: uint,
    vote-end-block: uint,
    votes-for: uint,
    votes-against: uint,
    version: uint
})

;; Track whether a member has voted on a specific proposal
(define-map votes { proposal-id: uint, voter: principal } { in-favour: bool })

;; Consortium membership - only members may propose and vote
(define-map members principal { joined-at: uint, active: bool })

;; Admins who can manage membership and advance proposals
(define-map admins principal bool)

;; Comments / review notes per proposal (indexed by counter per proposal)
(define-map review-comments { proposal-id: uint, index: uint } {
    author: principal,
    comment: (string-ascii 256),
    block: uint
})

;; Per-proposal comment counter
(define-map comment-counts uint uint)

;; ============================================================================
;; Private helpers
;; ============================================================================

(define-private (is-admin (caller principal))
    (default-to (is-eq caller CONTRACT_OWNER) (map-get? admins caller))
)

(define-private (is-active-member (who principal))
    (match (map-get? members who)
        member (get active member)
        false
    )
)

;; ============================================================================
;; Public Functions - Admin / Membership
;; ============================================================================

;; Add an admin
(define-public (add-admin (new-admin principal))
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (ok (map-set admins new-admin true))
    )
)

;; Remove an admin
(define-public (remove-admin (target principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (ok (map-delete admins target))
    )
)

;; Add a member to the consortium
(define-public (add-member (new-member principal))
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (asserts! (not (is-active-member new-member)) ERR_ALREADY_MEMBER)
        (map-set members new-member { joined-at: stacks-block-height, active: true })
        (var-set member-count (+ (var-get member-count) u1))
        (ok true)
    )
)

;; Remove a member (soft-delete)
(define-public (remove-member (target principal))
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-active-member target) ERR_NOT_MEMBER)
        (map-set members target
            (merge (unwrap-panic (map-get? members target)) { active: false })
        )
        (var-set member-count (- (var-get member-count) u1))
        (ok true)
    )
)

;; ============================================================================
;; Public Functions - Proposal Lifecycle
;; ============================================================================

;; 1. Create a new specification proposal (status = DRAFT)
(define-public (create-proposal
    (title (string-ascii 80))
    (spec-uri (string-ascii 256))
    (category (string-ascii 40))
)
    (let (
        (new-id (+ (var-get proposal-counter) u1))
    )
        (asserts! (is-active-member tx-sender) ERR_NOT_MEMBER)
        (asserts! (> (len title) u0) ERR_INVALID_INPUT)
        (asserts! (> (len spec-uri) u0) ERR_INVALID_INPUT)
        (map-set proposals new-id {
            title: title,
            spec-uri: spec-uri,
            category: category,
            author: tx-sender,
            status: STATUS_DRAFT,
            created-at: stacks-block-height,
            vote-start-block: u0,
            vote-end-block: u0,
            votes-for: u0,
            votes-against: u0,
            version: u1
        })
        (map-set comment-counts new-id u0)
        (var-set proposal-counter new-id)
        (ok new-id)
    )
)

;; 2. Advance a draft proposal to REVIEW (author or admin)
(define-public (submit-for-review (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_NOT_FOUND))
    )
        (asserts! (or (is-eq tx-sender (get author proposal)) (is-admin tx-sender))
                  ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status proposal) STATUS_DRAFT) ERR_INVALID_STATUS)
        (map-set proposals proposal-id (merge proposal { status: STATUS_REVIEW }))
        (ok true)
    )
)

;; 3. Add a review comment on a proposal in REVIEW status
(define-public (add-review-comment (proposal-id uint) (comment (string-ascii 256)))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_NOT_FOUND))
        (current-count (default-to u0 (map-get? comment-counts proposal-id)))
    )
        (asserts! (is-active-member tx-sender) ERR_NOT_MEMBER)
        (asserts! (is-eq (get status proposal) STATUS_REVIEW) ERR_INVALID_STATUS)
        (asserts! (> (len comment) u0) ERR_INVALID_INPUT)
        (map-set review-comments
            { proposal-id: proposal-id, index: current-count }
            { author: tx-sender, comment: comment, block: stacks-block-height }
        )
        (map-set comment-counts proposal-id (+ current-count u1))
        (ok (+ current-count u1))
    )
)

;; 4. Open voting on a reviewed proposal (admin only)
(define-public (open-voting (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_NOT_FOUND))
    )
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status proposal) STATUS_REVIEW) ERR_INVALID_STATUS)
        (map-set proposals proposal-id
            (merge proposal {
                status: STATUS_VOTING,
                vote-start-block: stacks-block-height,
                vote-end-block: (+ stacks-block-height VOTING_PERIOD)
            })
        )
        (ok true)
    )
)

;; 5. Cast a vote (members only, once per proposal)
(define-public (cast-vote (proposal-id uint) (in-favour bool))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_NOT_FOUND))
    )
        (asserts! (is-active-member tx-sender) ERR_NOT_MEMBER)
        (asserts! (is-eq (get status proposal) STATUS_VOTING) ERR_INVALID_STATUS)
        (asserts! (<= stacks-block-height (get vote-end-block proposal)) ERR_VOTING_CLOSED)
        (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
                  ERR_ALREADY_VOTED)
        ;; Record vote
        (map-set votes { proposal-id: proposal-id, voter: tx-sender } { in-favour: in-favour })
        ;; Update tallies
        (map-set proposals proposal-id
            (merge proposal {
                votes-for: (if in-favour (+ (get votes-for proposal) u1) (get votes-for proposal)),
                votes-against: (if in-favour (get votes-against proposal) (+ (get votes-against proposal) u1))
            })
        )
        (ok true)
    )
)

;; 6. Finalize a proposal after the voting period ends
(define-public (finalize-proposal (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_NOT_FOUND))
        (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
        (members-total (var-get member-count))
        (quorum-met (>= (* total-votes u100) (* members-total QUORUM_PERCENT)))
        (approval-met (if (> total-votes u0)
                          (>= (* (get votes-for proposal) u100) (* total-votes APPROVAL_PERCENT))
                          false))
    )
        (asserts! (is-eq (get status proposal) STATUS_VOTING) ERR_INVALID_STATUS)
        (asserts! (> stacks-block-height (get vote-end-block proposal)) ERR_VOTING_NOT_ENDED)
        (if (and quorum-met approval-met)
            (map-set proposals proposal-id (merge proposal { status: STATUS_RATIFIED }))
            (map-set proposals proposal-id (merge proposal { status: STATUS_REJECTED }))
        )
        (ok (and quorum-met approval-met))
    )
)

;; 7. Update spec URI on a draft proposal (author only, bumps version)
(define-public (update-spec (proposal-id uint) (new-uri (string-ascii 256)))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender (get author proposal)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status proposal) STATUS_DRAFT) ERR_INVALID_STATUS)
        (asserts! (> (len new-uri) u0) ERR_INVALID_INPUT)
        (map-set proposals proposal-id
            (merge proposal {
                spec-uri: new-uri,
                version: (+ (get version proposal) u1)
            })
        )
        (ok true)
    )
)

;; ============================================================================
;; Read-Only Functions
;; ============================================================================

(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

(define-read-only (get-proposal-count)
    (var-get proposal-counter)
)

(define-read-only (get-member-count)
    (var-get member-count)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
    (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-review-comment (proposal-id uint) (index uint))
    (map-get? review-comments { proposal-id: proposal-id, index: index })
)

(define-read-only (get-comment-count (proposal-id uint))
    (default-to u0 (map-get? comment-counts proposal-id))
)

(define-read-only (is-member (who principal))
    (is-active-member who)
)

(define-read-only (check-is-admin (who principal))
    (is-admin who)
)

(define-read-only (get-proposal-status (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (ok (get status proposal))
        ERR_NOT_FOUND
    )
)

(define-read-only (get-voting-info (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (ok {
            status: (get status proposal),
            votes-for: (get votes-for proposal),
            votes-against: (get votes-against proposal),
            vote-start-block: (get vote-start-block proposal),
            vote-end-block: (get vote-end-block proposal),
            total-members: (var-get member-count)
        })
        ERR_NOT_FOUND
    )
)
