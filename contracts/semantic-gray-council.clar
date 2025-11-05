;; title: semantic-gray-council
;; version: 1.0.0
;; summary: Governs semantic naming and classification of neutral tones
;; description: A wisdom-based contract that manages the official registry
;;              of gray color nomenclature. Elders with proven expertise
;;              propose and validate new gray definitions, ensuring philosophical
;;              and technical consistency across the neutral color spectrum.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-value (err u204))
(define-constant err-not-elder (err u205))
(define-constant err-invalid-name (err u206))
(define-constant err-proposal-pending (err u207))

;; Gray value ranges (0-255 for RGB values)
(define-constant min-gray-value u0)
(define-constant max-gray-value u255)

;; Elder thresholds
(define-constant elder-min-reputation u50)
(define-constant proposal-approval-threshold u3)

;; data vars
(define-data-var gray-definition-count uint u0)
(define-data-var elder-count uint u0)
(define-data-var proposal-nonce uint u0)
(define-data-var contract-paused bool false)

;; data maps

;; Official gray color registry
(define-map gray-registry
  { name: (string-ascii 64) }
  {
    rgb-value: uint,
    hex-equivalent: (string-ascii 7),
    semantic-category: (string-ascii 32),
    proposer: principal,
    approved-at: uint,
    version: uint
  }
)

;; Elder council members
(define-map elders
  { elder: principal }
  {
    reputation: uint,
    proposals-made: uint,
    proposals-approved: uint,
    appointed-at: uint,
    active: bool
  }
)

;; Gray naming proposals awaiting approval
(define-map gray-proposals
  { proposal-id: uint }
  {
    proposer: principal,
    name: (string-ascii 64),
    rgb-value: uint,
    hex-equivalent: (string-ascii 7),
    semantic-category: (string-ascii 32),
    approvals: uint,
    rejections: uint,
    created-at: uint,
    status: (string-ascii 16)
  }
)

;; Track elder votes on proposals
(define-map proposal-votes
  { proposal-id: uint, elder: principal }
  { approved: bool, voted-at: uint }
)

;; Gray name version history
(define-map gray-history
  { name: (string-ascii 64), version: uint }
  { rgb-value: uint, changed-at: uint, changed-by: principal }
)

;; Semantic category registry
(define-map semantic-categories
  { category: (string-ascii 32) }
  { description: (string-ascii 256), gray-count: uint }
)

;; public functions

;; Appoint a new elder (owner only)
(define-public (appoint-elder (new-elder principal) (initial-reputation uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? elders { elder: new-elder }))
              err-already-exists)
    (map-set elders
      { elder: new-elder }
      {
        reputation: initial-reputation,
        proposals-made: u0,
        proposals-approved: u0,
        appointed-at: stacks-block-height,
        active: true
      }
    )
    (var-set elder-count (+ (var-get elder-count) u1))
    (ok true)
  )
)

;; Propose a new gray color definition (elders only)
(define-public (propose-gray 
                (name (string-ascii 64))
                (rgb-value uint)
                (hex-equiv (string-ascii 7))
                (category (string-ascii 32)))
  (let
    (
      (proposer tx-sender)
      (elder-data (unwrap! (map-get? elders { elder: proposer })
                           err-not-elder))
      (proposal-id (+ (var-get proposal-nonce) u1))
    )
    (asserts! (not (var-get contract-paused)) (err u208))
    (asserts! (get active elder-data) err-unauthorized)
    (asserts! (>= (get reputation elder-data) elder-min-reputation)
              err-unauthorized)
    (asserts! (and (>= rgb-value min-gray-value)
                   (<= rgb-value max-gray-value))
              err-invalid-value)
    (asserts! (is-none (map-get? gray-registry { name: name }))
              err-already-exists)
    
    ;; Create proposal
    (map-set gray-proposals
      { proposal-id: proposal-id }
      {
        proposer: proposer,
        name: name,
        rgb-value: rgb-value,
        hex-equivalent: hex-equiv,
        semantic-category: category,
        approvals: u0,
        rejections: u0,
        created-at: stacks-block-height,
        status: "pending"
      }
    )
    
    ;; Update elder stats
    (map-set elders
      { elder: proposer }
      (merge elder-data {
        proposals-made: (+ (get proposals-made elder-data) u1)
      })
    )
    
    (var-set proposal-nonce proposal-id)
    (ok proposal-id)
  )
)

;; Vote on a gray proposal (elders only)
(define-public (vote-on-proposal (proposal-id uint) (approve bool))
  (let
    (
      (voter tx-sender)
      (elder-data (unwrap! (map-get? elders { elder: voter })
                           err-not-elder))
      (proposal (unwrap! (map-get? gray-proposals { proposal-id: proposal-id })
                         err-not-found))
    )
    (asserts! (get active elder-data) err-unauthorized)
    (asserts! (is-eq (get status proposal) "pending") err-proposal-pending)
    (asserts! (is-none (map-get? proposal-votes
                                 { proposal-id: proposal-id, elder: voter }))
              (err u209))
    
    ;; Record vote
    (map-set proposal-votes
      { proposal-id: proposal-id, elder: voter }
      { approved: approve, voted-at: stacks-block-height }
    )
    
    ;; Update proposal vote counts
    (map-set gray-proposals
      { proposal-id: proposal-id }
      (merge proposal {
        approvals: (if approve
                      (+ (get approvals proposal) u1)
                      (get approvals proposal)),
        rejections: (if approve
                       (get rejections proposal)
                       (+ (get rejections proposal) u1))
      })
    )
    
    (ok true)
  )
)

;; Finalize approved proposal
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? gray-proposals { proposal-id: proposal-id })
                         err-not-found))
      (proposer-data (unwrap! (map-get? elders { elder: (get proposer proposal) })
                              err-not-found))
    )
    (asserts! (is-eq (get status proposal) "pending") err-proposal-pending)
    (asserts! (>= (get approvals proposal) proposal-approval-threshold)
              (err u210))
    
    ;; Add to official registry
    (map-set gray-registry
      { name: (get name proposal) }
      {
        rgb-value: (get rgb-value proposal),
        hex-equivalent: (get hex-equivalent proposal),
        semantic-category: (get semantic-category proposal),
        proposer: (get proposer proposal),
        approved-at: stacks-block-height,
        version: u1
      }
    )
    
    ;; Update proposal status
    (map-set gray-proposals
      { proposal-id: proposal-id }
      (merge proposal { status: "approved" })
    )
    
    ;; Update proposer stats
    (map-set elders
      { elder: (get proposer proposal) }
      (merge proposer-data {
        proposals-approved: (+ (get proposals-approved proposer-data) u1),
        reputation: (+ (get reputation proposer-data) u10)
      })
    )
    
    ;; Update counters
    (var-set gray-definition-count (+ (var-get gray-definition-count) u1))
    
    ;; Add to history
    (map-set gray-history
      { name: (get name proposal), version: u1 }
      {
        rgb-value: (get rgb-value proposal),
        changed-at: stacks-block-height,
        changed-by: (get proposer proposal)
      }
    )
    
    (ok true)
  )
)

;; Register a semantic category
(define-public (register-category (category (string-ascii 32)) (description (string-ascii 256)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set semantic-categories
      { category: category }
      { description: description, gray-count: u0 }
    )
    (ok true)
  )
)

;; read only functions

;; Get gray definition
(define-read-only (get-gray-definition (name (string-ascii 64)))
  (ok (map-get? gray-registry { name: name }))
)

;; Get elder information
(define-read-only (get-elder-info (elder principal))
  (ok (map-get? elders { elder: elder }))
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (ok (map-get? gray-proposals { proposal-id: proposal-id }))
)

;; Check if principal is an elder
(define-read-only (is-elder (candidate principal))
  (let
    (
      (elder-data (map-get? elders { elder: candidate }))
    )
    (ok (and (is-some elder-data)
             (get active (unwrap! elder-data (err u211)))))
  )
)

;; Get elder vote on proposal
(define-read-only (get-elder-vote (proposal-id uint) (elder principal))
  (ok (map-get? proposal-votes { proposal-id: proposal-id, elder: elder }))
)

;; Get total gray definitions
(define-read-only (get-total-grays)
  (ok (var-get gray-definition-count))
)

;; Get total elders
(define-read-only (get-total-elders)
  (ok (var-get elder-count))
)

;; Get gray history
(define-read-only (get-gray-history (name (string-ascii 64)) (version uint))
  (ok (map-get? gray-history { name: name, version: version }))
)

;; Get semantic category info
(define-read-only (get-category-info (category (string-ascii 32)))
  (ok (map-get? semantic-categories { category: category }))
)

