;; Sacred Spaces Fund - Tokenized Religious Facility Maintenance Fund
;; A transparent community funding system for religious facilities

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-proposal-not-found (err u104))
(define-constant err-proposal-expired (err u105))
(define-constant err-proposal-not-active (err u106))
(define-constant err-already-voted (err u107))
(define-constant err-proposal-not-approved (err u108))
(define-constant err-proposal-already-executed (err u109))
(define-constant err-invalid-proposal (err u110))
(define-constant err-not-administrator (err u111))
(define-constant err-invalid-voting-period (err u112))
(define-constant err-cannot-withdraw (err u113))
(define-constant err-minimum-not-met (err u114))

;; Minimum contribution amount (0.1 STX)
(define-constant minimum-contribution u100000)

;; Voting period in blocks (approximately 2 weeks)
(define-constant voting-period u2016)

;; Quorum percentage (40% of total tokens must vote)
(define-constant quorum-percentage u40)

;; Data Variables
(define-data-var total-contributions uint u0)
(define-data-var total-supply uint u0)
(define-data-var proposal-counter uint u0)
(define-data-var facility-name (string-ascii 100) "")
(define-data-var emergency-fund-threshold uint u1000000000) ;; 1000 STX

;; Data Maps

;; Track member token balances (contribution shares)
(define-map token-balances
  principal
  uint
)

;; Track total contributions per member
(define-map member-contributions
  principal
  uint
)

;; Track facility administrators
(define-map administrators
  principal
  bool
)

;; Track maintenance proposals
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    amount-requested: uint,
    recipient: principal,
    votes-for: uint,
    votes-against: uint,
    start-block: uint,
    end-block: uint,
    executed: bool,
    approved: bool,
    total-voters: uint
  }
)

;; Track votes per proposal per member
(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { vote: bool, weight: uint }
)

;; Track contribution history
(define-map contribution-history
  { contributor: principal, contribution-id: uint }
  { amount: uint, block-height: uint, timestamp: uint }
)

(define-map member-contribution-count
  principal
  uint
)

;; Initialize contract owner as first administrator
(map-set administrators contract-owner true)

;; Read-only functions

(define-read-only (get-balance (account principal))
  (ok (default-to u0 (map-get? token-balances account)))
)

(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

(define-read-only (get-total-contributions)
  (ok (var-get total-contributions))
)

(define-read-only (get-member-contribution (member principal))
  (ok (default-to u0 (map-get? member-contributions member)))
)

(define-read-only (get-contract-balance)
  (ok (stx-get-balance (as-contract tx-sender)))
)

(define-read-only (is-administrator (account principal))
  (ok (default-to false (map-get? administrators account)))
)

(define-read-only (get-proposal (proposal-id uint))
  (ok (map-get? proposals proposal-id))
)

(define-read-only (get-proposal-count)
  (ok (var-get proposal-counter))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (ok (map-get? proposal-votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-facility-name)
  (ok (var-get facility-name))
)

(define-read-only (has-voted (proposal-id uint) (voter principal))
  (ok (is-some (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })))
)

(define-read-only (calculate-voting-power (account principal))
  (ok (default-to u0 (map-get? token-balances account)))
)

(define-read-only (get-contribution-history (contributor principal) (contribution-id uint))
  (ok (map-get? contribution-history { contributor: contributor, contribution-id: contribution-id }))
)

(define-read-only (get-member-contribution-count (member principal))
  (ok (default-to u0 (map-get? member-contribution-count member)))
)

;; Public functions

;; Set facility name (owner only)
(define-public (set-facility-name (name (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set facility-name name)
    (ok true)
  )
)

;; Add administrator (owner only)
(define-public (add-administrator (admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set administrators admin true)
    (ok true)
  )
)

;; Remove administrator (owner only)
(define-public (remove-administrator (admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (is-eq admin contract-owner)) err-not-authorized)
    (map-set administrators admin false)
    (ok true)
  )
)

;; Contribute to the fund
(define-public (contribute (amount uint))
  (let
    (
      (contributor tx-sender)
      (current-balance (default-to u0 (map-get? token-balances contributor)))
      (current-contribution (default-to u0 (map-get? member-contributions contributor)))
      (contribution-count (default-to u0 (map-get? member-contribution-count contributor)))
    )
    (asserts! (>= amount minimum-contribution) err-invalid-amount)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? amount contributor (as-contract tx-sender)))
    
    ;; Update token balances (1:1 ratio with STX)
    (map-set token-balances contributor (+ current-balance amount))
    
    ;; Update total contribution tracking
    (map-set member-contributions contributor (+ current-contribution amount))
    
    ;; Record contribution history
    (map-set contribution-history
      { contributor: contributor, contribution-id: contribution-count }
      { amount: amount, block-height: stacks-block-height, timestamp: stacks-block-height }
    )
    
    ;; Update contribution count
    (map-set member-contribution-count contributor (+ contribution-count u1))
    
    ;; Update totals
    (var-set total-supply (+ (var-get total-supply) amount))
    (var-set total-contributions (+ (var-get total-contributions) amount))
    
    (ok true)
  )
)

;; Create maintenance proposal
(define-public (create-proposal 
    (title (string-ascii 100))
    (description (string-ascii 500))
    (amount-requested uint)
    (recipient principal)
  )
  (let
    (
      (proposal-id (+ (var-get proposal-counter) u1))
      (proposer-balance (default-to u0 (map-get? token-balances tx-sender)))
    )
    ;; Require proposer to have tokens (contributed to fund)
    (asserts! (> proposer-balance u0) err-not-authorized)
    (asserts! (> amount-requested u0) err-invalid-amount)
    
    ;; Create proposal
    (map-set proposals proposal-id
      {
        proposer: tx-sender,
        title: title,
        description: description,
        amount-requested: amount-requested,
        recipient: recipient,
        votes-for: u0,
        votes-against: u0,
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height voting-period),
        executed: false,
        approved: false,
        total-voters: u0
      }
    )
    
    ;; Increment counter
    (var-set proposal-counter proposal-id)
    
    (ok proposal-id)
  )
)

;; Vote on proposal
(define-public (vote (proposal-id uint) (vote-for bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (voter-balance (default-to u0 (map-get? token-balances tx-sender)))
      (current-votes-for (get votes-for proposal))
      (current-votes-against (get votes-against proposal))
      (current-voters (get total-voters proposal))
    )
    ;; Validate voter has tokens
    (asserts! (> voter-balance u0) err-not-authorized)
    
    ;; Check if already voted
    (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender }))
              err-already-voted)
    
    ;; Check if proposal is active
    (asserts! (<= stacks-block-height (get end-block proposal)) err-proposal-expired)
    (asserts! (not (get executed proposal)) err-proposal-already-executed)
    
    ;; Record vote
    (map-set proposal-votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: vote-for, weight: voter-balance }
    )
    
    ;; Update proposal vote counts
    (map-set proposals proposal-id
      (merge proposal {
        votes-for: (if vote-for (+ current-votes-for voter-balance) current-votes-for),
        votes-against: (if vote-for current-votes-against (+ current-votes-against voter-balance)),
        total-voters: (+ current-voters u1)
      })
    )
    
    (ok true)
  )
)

;; Finalize proposal voting and determine outcome
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (votes-for (get votes-for proposal))
      (votes-against (get votes-against proposal))
      (total-votes (+ votes-for votes-against))
      (total-tokens (var-get total-supply))
      (quorum-required (/ (* total-tokens quorum-percentage) u100))
    )
    ;; Check voting period ended
    (asserts! (> stacks-block-height (get end-block proposal)) err-proposal-not-active)
    (asserts! (not (get executed proposal)) err-proposal-already-executed)
    
    ;; Check quorum met
    (asserts! (>= total-votes quorum-required) err-minimum-not-met)
    
    ;; Determine if approved (more votes for than against)
    (let ((approved (> votes-for votes-against)))
      (map-set proposals proposal-id
        (merge proposal { approved: approved })
      )
      (ok approved)
    )
  )
)

;; Execute approved proposal
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (amount (get amount-requested proposal))
      (recipient (get recipient proposal))
    )
    ;; Verify proposal is approved and not executed
    (asserts! (get approved proposal) err-proposal-not-approved)
    (asserts! (not (get executed proposal)) err-proposal-already-executed)
    
    ;; Verify voting period ended
    (asserts! (> stacks-block-height (get end-block proposal)) err-proposal-not-active)
    
    ;; Check sufficient funds
    (asserts! (>= (stx-get-balance (as-contract tx-sender)) amount) err-insufficient-balance)
    
    ;; Transfer funds
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    
    ;; Mark as executed
    (map-set proposals proposal-id
      (merge proposal { executed: true })
    )
    
    (ok true)
  )
)

;; Emergency withdrawal (administrator only, requires justification)
(define-public (emergency-withdrawal (amount uint) (recipient principal) (reason (string-ascii 200)))
  (begin
    (asserts! (default-to false (map-get? administrators tx-sender)) err-not-administrator)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= amount (var-get emergency-fund-threshold)) err-cannot-withdraw)
    (asserts! (>= (stx-get-balance (as-contract tx-sender)) amount) err-insufficient-balance)
    
    ;; Transfer funds
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    
    (ok true)
  )
)

;; Update emergency fund threshold (owner only)
(define-public (set-emergency-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set emergency-fund-threshold new-threshold)
    (ok true)
  )
)


