;; title: border-radius-bargaining-unit
;; version: 1.0.0
;; summary: Mediates border radius consensus between design factions
;; description: A governance contract that enables democratic decision-making
;;              for border radius values through proposal and voting mechanisms.
;;              Tracks faction allegiance and implements weighted voting to reach
;;              design consensus between 4px minimalists and 6px moderates.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-voted (err u102))
(define-constant err-proposal-closed (err u103))
(define-constant err-invalid-radius (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-invalid-faction (err u106))

;; Faction identifiers
(define-constant faction-minimalist u1)
(define-constant faction-moderate u2)
(define-constant faction-neutral u0)

;; Voting thresholds
(define-constant min-votes-required u10)
(define-constant voting-period u1440) ;; blocks (~10 days)

;; data vars
(define-data-var proposal-nonce uint u0)
(define-data-var current-consensus-radius uint u4)
(define-data-var total-members uint u0)
(define-data-var contract-active bool true)

;; data maps

;; Proposal structure
(define-map proposals
  { proposal-id: uint }
  {
    proposer: principal,
    radius-value: uint,
    votes-for: uint,
    votes-against: uint,
    created-at: uint,
    expires-at: uint,
    executed: bool,
    description: (string-ascii 256)
  }
)

;; Track member voting on proposals
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, weight: uint }
)

;; Member faction allegiance
(define-map member-factions
  { member: principal }
  { faction: uint, reputation: uint, joined-at: uint }
)

;; Historical consensus values
(define-map consensus-history
  { block-height: uint }
  { radius: uint, proposal-id: uint }
)

;; public functions

;; Join the bargaining unit with faction preference
(define-public (join-faction (faction-choice uint))
  (let
    (
      (member tx-sender)
    )
    (asserts! (or (is-eq faction-choice faction-minimalist)
                  (is-eq faction-choice faction-moderate)
                  (is-eq faction-choice faction-neutral))
              err-invalid-faction)
    (asserts! (is-none (map-get? member-factions { member: member }))
              (err u107)) ;; already member
    (map-set member-factions
      { member: member }
      {
        faction: faction-choice,
        reputation: u1,
        joined-at: stacks-block-height
      }
    )
    (var-set total-members (+ (var-get total-members) u1))
    (ok true)
  )
)

;; Propose a new border radius value
(define-public (propose-radius (radius uint) (description (string-ascii 256)))
  (let
    (
      (proposer tx-sender)
      (proposal-id (+ (var-get proposal-nonce) u1))
      (member-data (unwrap! (map-get? member-factions { member: proposer })
                            err-unauthorized))
    )
    (asserts! (var-get contract-active) (err u108))
    (asserts! (and (>= radius u1) (<= radius u20)) err-invalid-radius)
    (map-set proposals
      { proposal-id: proposal-id }
      {
        proposer: proposer,
        radius-value: radius,
        votes-for: u0,
        votes-against: u0,
        created-at: stacks-block-height,
        expires-at: (+ stacks-block-height voting-period),
        executed: false,
        description: description
      }
    )
    (var-set proposal-nonce proposal-id)
    (ok proposal-id)
  )
)

;; Cast vote on a proposal
(define-public (cast-vote (proposal-id uint) (vote-for bool))
  (let
    (
      (voter tx-sender)
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id })
                         err-not-found))
      (member-data (unwrap! (map-get? member-factions { member: voter })
                            err-unauthorized))
      (vote-weight (get reputation member-data))
    )
    (asserts! (< stacks-block-height (get expires-at proposal)) err-proposal-closed)
    (asserts! (not (get executed proposal)) err-proposal-closed)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: voter }))
              err-already-voted)
    
    ;; Record vote
    (map-set votes
      { proposal-id: proposal-id, voter: voter }
      { vote: vote-for, weight: vote-weight }
    )
    
    ;; Update proposal vote counts
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal {
        votes-for: (if vote-for
                      (+ (get votes-for proposal) vote-weight)
                      (get votes-for proposal)),
        votes-against: (if vote-for
                          (get votes-against proposal)
                          (+ (get votes-against proposal) vote-weight))
      })
    )
    (ok true)
  )
)

;; Execute approved proposal
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id })
                         err-not-found))
      (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
    )
    (asserts! (>= stacks-block-height (get expires-at proposal)) (err u109))
    (asserts! (not (get executed proposal)) err-proposal-closed)
    (asserts! (>= total-votes min-votes-required) (err u110))
    (asserts! (> (get votes-for proposal) (get votes-against proposal)) (err u111))
    
    ;; Update consensus radius
    (var-set current-consensus-radius (get radius-value proposal))
    
    ;; Mark as executed
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal { executed: true })
    )
    
    ;; Record in history
    (map-set consensus-history
      { block-height: stacks-block-height }
      { radius: (get radius-value proposal), proposal-id: proposal-id }
    )
    
    (ok true)
  )
)

;; Increase member reputation (owner only)
(define-public (increase-reputation (member principal) (amount uint))
  (let
    (
      (member-data (unwrap! (map-get? member-factions { member: member })
                            err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set member-factions
      { member: member }
      (merge member-data {
        reputation: (+ (get reputation member-data) amount)
      })
    )
    (ok true)
  )
)

;; read only functions

;; Get current consensus radius
(define-read-only (get-current-radius)
  (ok (var-get current-consensus-radius))
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (ok (map-get? proposals { proposal-id: proposal-id }))
)

;; Get member faction info
(define-read-only (get-member-info (member principal))
  (ok (map-get? member-factions { member: member }))
)

;; Check if member voted on proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (ok (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

;; Get total member count
(define-read-only (get-total-members)
  (ok (var-get total-members))
)

;; Get consensus history at block
(define-read-only (get-historical-consensus (block uint))
  (ok (map-get? consensus-history { block-height: block }))
)

;; Get proposal status
(define-read-only (get-proposal-status (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id })
                         err-not-found))
    )
    (ok {
      is-active: (and (< stacks-block-height (get expires-at proposal))
                      (not (get executed proposal))),
      is-passed: (> (get votes-for proposal) (get votes-against proposal)),
      total-votes: (+ (get votes-for proposal) (get votes-against proposal))
    })
  )
)

