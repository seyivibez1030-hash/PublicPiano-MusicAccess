;; Arts & Culture Rewards Contract
;; Token incentives for piano donors, tuning volunteers, and performance organizers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-not-found (err u401))
(define-constant err-unauthorized (err u402))
(define-constant err-insufficient-balance (err u403))
(define-constant err-invalid-amount (err u404))
(define-constant err-already-claimed (err u405))

;; Reward type constants
(define-constant reward-type-piano-donation u1)
(define-constant reward-type-maintenance u2)
(define-constant reward-type-event-organizer u3)
(define-constant reward-type-performer u4)
(define-constant reward-type-attendee u5)
(define-constant reward-type-community u6)

;; Reward amounts (in micro-tokens)
(define-constant reward-piano-donation u1000000)
(define-constant reward-maintenance-completed u50000)
(define-constant reward-event-organized u30000)
(define-constant reward-performance u25000)
(define-constant reward-event-attendance u5000)
(define-constant reward-community-bonus u10000)

;; Data Variables
(define-data-var total-rewards-distributed uint u0)
(define-data-var total-reward-claims uint u0)
(define-data-var reward-pool-balance uint u10000000000)

;; Data Maps
(define-map user-balances
  { user: principal }
  { 
    balance: uint,
    total-earned: uint,
    total-claimed: uint,
    last-claim-date: uint
  }
)

(define-map reward-history
  { reward-id: uint }
  {
    recipient: principal,
    reward-type: uint,
    amount: uint,
    reference-id: uint,
    issued-date: uint,
    claimed: bool,
    claim-date: uint,
    description: (string-ascii 200)
  }
)

(define-data-var reward-id-nonce uint u0)

(define-map user-reward-multiplier
  { user: principal }
  { multiplier: uint }
)

(define-map milestone-rewards
  { milestone-id: uint }
  {
    milestone-type: uint,
    threshold: uint,
    reward-amount: uint,
    description: (string-ascii 200)
  }
)

(define-map user-milestones
  { user: principal, milestone-id: uint }
  { claimed: bool, claim-date: uint }
)

(define-map contribution-scores
  { user: principal }
  {
    piano-donations: uint,
    maintenance-count: uint,
    events-organized: uint,
    performances: uint,
    events-attended: uint,
    total-score: uint
  }
)

(define-map leaderboard-position
  { user: principal }
  { rank: uint, score: uint }
)

;; Read-only functions
(define-read-only (get-user-balance (user principal))
  (default-to
    {
      balance: u0,
      total-earned: u0,
      total-claimed: u0,
      last-claim-date: u0
    }
    (map-get? user-balances { user: user })
  )
)

(define-read-only (get-reward-history (reward-id uint))
  (map-get? reward-history { reward-id: reward-id })
)

(define-read-only (get-total-rewards-distributed)
  (var-get total-rewards-distributed)
)

(define-read-only (get-reward-pool-balance)
  (var-get reward-pool-balance)
)

(define-read-only (get-user-multiplier (user principal))
  (default-to
    { multiplier: u100 }
    (map-get? user-reward-multiplier { user: user })
  )
)

(define-read-only (get-contribution-score (user principal))
  (default-to
    {
      piano-donations: u0,
      maintenance-count: u0,
      events-organized: u0,
      performances: u0,
      events-attended: u0,
      total-score: u0
    }
    (map-get? contribution-scores { user: user })
  )
)

(define-read-only (get-milestone-status (user principal) (milestone-id uint))
  (default-to
    { claimed: false, claim-date: u0 }
    (map-get? user-milestones { user: user, milestone-id: milestone-id })
  )
)

;; Private functions
(define-private (calculate-reward-amount (base-amount uint) (user principal))
  (let
    (
      (multiplier-data (get-user-multiplier user))
      (multiplier (get multiplier multiplier-data))
    )
    (/ (* base-amount multiplier) u100)
  )
)

;; Public functions
(define-public (issue-reward
  (recipient principal)
  (reward-type uint)
  (reference-id uint)
  (description (string-ascii 200))
)
  (let
    (
      (new-reward-id (+ (var-get reward-id-nonce) u1))
      (base-amount (if (is-eq reward-type reward-type-piano-donation)
                      reward-piano-donation
                      (if (is-eq reward-type reward-type-maintenance)
                        reward-maintenance-completed
                        (if (is-eq reward-type reward-type-event-organizer)
                          reward-event-organized
                          (if (is-eq reward-type reward-type-performer)
                            reward-performance
                            (if (is-eq reward-type reward-type-attendee)
                              reward-event-attendance
                              reward-community-bonus))))))
      (reward-amount (calculate-reward-amount base-amount recipient))
      (user-balance (get-user-balance recipient))
    )
    ;; Check reward pool has sufficient balance
    (asserts! (>= (var-get reward-pool-balance) reward-amount) err-insufficient-balance)
    
    ;; Create reward record
    (map-set reward-history
      { reward-id: new-reward-id }
      {
        recipient: recipient,
        reward-type: reward-type,
        amount: reward-amount,
        reference-id: reference-id,
        issued-date: stacks-block-height,
        claimed: false,
        claim-date: u0,
        description: description
      }
    )
    
    ;; Update user balance
    (map-set user-balances
      { user: recipient }
      (merge user-balance {
        balance: (+ (get balance user-balance) reward-amount),
        total-earned: (+ (get total-earned user-balance) reward-amount)
      })
    )
    
    ;; Update contribution scores
    (unwrap-panic (update-contribution-score recipient reward-type))
    
    ;; Update counters
    (var-set reward-id-nonce new-reward-id)
    (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) reward-amount))
    (var-set reward-pool-balance (- (var-get reward-pool-balance) reward-amount))
    
    (ok new-reward-id)
  )
)

(define-public (claim-reward (reward-id uint))
  (let
    (
      (reward (unwrap! (map-get? reward-history { reward-id: reward-id }) err-not-found))
      (user-balance (get-user-balance tx-sender))
    )
    ;; Check if caller is the recipient
    (asserts! (is-eq tx-sender (get recipient reward)) err-unauthorized)
    ;; Check if already claimed
    (asserts! (not (get claimed reward)) err-already-claimed)
    
    ;; Mark reward as claimed
    (map-set reward-history
      { reward-id: reward-id }
      (merge reward {
        claimed: true,
        claim-date: stacks-block-height
      })
    )
    
    ;; Update user balance
    (map-set user-balances
      { user: tx-sender }
      (merge user-balance {
        total-claimed: (+ (get total-claimed user-balance) (get amount reward)),
        last-claim-date: stacks-block-height
      })
    )
    
    ;; Update global counter
    (var-set total-reward-claims (+ (var-get total-reward-claims) u1))
    
    (ok (get amount reward))
  )
)

(define-public (transfer-rewards (recipient principal) (amount uint))
  (let
    (
      (sender-balance (get-user-balance tx-sender))
    )
    ;; Validate amount
    (asserts! (> amount u0) err-invalid-amount)
    ;; Check sender has sufficient balance
    (asserts! (>= (get balance sender-balance) amount) err-insufficient-balance)
    
    ;; Update sender balance
    (map-set user-balances
      { user: tx-sender }
      (merge sender-balance {
        balance: (- (get balance sender-balance) amount)
      })
    )
    
    ;; Update recipient balance
    (let
      (
        (recipient-balance (get-user-balance recipient))
      )
      (map-set user-balances
        { user: recipient }
        (merge recipient-balance {
          balance: (+ (get balance recipient-balance) amount)
        })
      )
    )
    
    (ok true)
  )
)

(define-public (set-user-multiplier (user principal) (multiplier uint))
  (begin
    ;; Only contract owner can set multiplier
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    ;; Multiplier should be between 50 and 200 (0.5x to 2x)
    (asserts! (and (>= multiplier u50) (<= multiplier u200)) err-invalid-amount)
    
    (map-set user-reward-multiplier
      { user: user }
      { multiplier: multiplier }
    )
    (ok true)
  )
)

(define-public (create-milestone
  (milestone-id uint)
  (milestone-type uint)
  (threshold uint)
  (reward-amount uint)
  (description (string-ascii 200))
)
  (begin
    ;; Only contract owner can create milestones
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    
    (map-set milestone-rewards
      { milestone-id: milestone-id }
      {
        milestone-type: milestone-type,
        threshold: threshold,
        reward-amount: reward-amount,
        description: description
      }
    )
    (ok true)
  )
)

(define-public (claim-milestone-reward (milestone-id uint))
  (let
    (
      (milestone (unwrap! (map-get? milestone-rewards { milestone-id: milestone-id }) err-not-found))
      (user-score (get-contribution-score tx-sender))
      (milestone-status (get-milestone-status tx-sender milestone-id))
      (user-balance (get-user-balance tx-sender))
    )
    ;; Check if already claimed
    (asserts! (not (get claimed milestone-status)) err-already-claimed)
    
    ;; Check if user meets threshold based on milestone type
    (asserts!
      (>= (get total-score user-score) (get threshold milestone))
      err-unauthorized
    )
    
    ;; Mark milestone as claimed
    (map-set user-milestones
      { user: tx-sender, milestone-id: milestone-id }
      { claimed: true, claim-date: stacks-block-height }
    )
    
    ;; Update user balance
    (map-set user-balances
      { user: tx-sender }
      (merge user-balance {
        balance: (+ (get balance user-balance) (get reward-amount milestone)),
        total-earned: (+ (get total-earned user-balance) (get reward-amount milestone))
      })
    )
    
    (ok (get reward-amount milestone))
  )
)

(define-private (update-contribution-score (user principal) (reward-type uint))
  (let
    (
      (current-score (get-contribution-score user))
    )
    (if (is-eq reward-type reward-type-piano-donation)
      (map-set contribution-scores
        { user: user }
        (merge current-score {
          piano-donations: (+ (get piano-donations current-score) u1),
          total-score: (+ (get total-score current-score) u100)
        }))
      (if (is-eq reward-type reward-type-maintenance)
        (map-set contribution-scores
          { user: user }
          (merge current-score {
            maintenance-count: (+ (get maintenance-count current-score) u1),
            total-score: (+ (get total-score current-score) u10)
          }))
        (if (is-eq reward-type reward-type-event-organizer)
          (map-set contribution-scores
            { user: user }
            (merge current-score {
              events-organized: (+ (get events-organized current-score) u1),
              total-score: (+ (get total-score current-score) u15)
            }))
          (if (is-eq reward-type reward-type-performer)
            (map-set contribution-scores
              { user: user }
              (merge current-score {
                performances: (+ (get performances current-score) u1),
                total-score: (+ (get total-score current-score) u12)
              }))
            (if (is-eq reward-type reward-type-attendee)
              (map-set contribution-scores
                { user: user }
                (merge current-score {
                  events-attended: (+ (get events-attended current-score) u1),
                  total-score: (+ (get total-score current-score) u5)
                }))
              (map-set contribution-scores
                { user: user }
                (merge current-score {
                  total-score: (+ (get total-score current-score) u8)
                }))
            )
          )
        )
      )
    )
    (ok true)
  )
)

(define-public (fund-reward-pool (amount uint))
  (begin
    ;; Only contract owner can fund pool
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (asserts! (> amount u0) err-invalid-amount)
    
    (var-set reward-pool-balance (+ (var-get reward-pool-balance) amount))
    (ok true)
  )
)

(define-public (withdraw-from-pool (amount uint) (recipient principal))
  (begin
    ;; Only contract owner can withdraw
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= (var-get reward-pool-balance) amount) err-insufficient-balance)
    
    (var-set reward-pool-balance (- (var-get reward-pool-balance) amount))
    (ok true)
  )
)

;; title: arts-culture-rewards
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

