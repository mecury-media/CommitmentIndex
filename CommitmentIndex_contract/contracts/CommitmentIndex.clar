;; title: CommitmentIndex
;; version: 1.0.0
;; summary: Commitment behavior reputation oracle tracking position duration, early exit penalties, and compound participation
;; description: Time-lock weighted scoring system that rewards long-term commitment and penalizes early exits

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-duration (err u103))
(define-constant err-position-locked (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-early-exit (err u106))

;; Minimum lock duration in blocks (~1 day = 144 blocks)
(define-constant min-lock-duration u144)

;; Penalty percentage for early exit (50%)
(define-constant early-exit-penalty-percent u50)

;; Scoring multipliers (basis points, 10000 = 1x)
(define-constant base-score-multiplier u10000)
(define-constant time-bonus-per-month u500) ;; 5% per month

;; data vars
(define-data-var total-positions uint u0)
(define-data-var total-commitments uint u0)

;; data maps

;; User commitment positions
(define-map positions
    { user: principal, position-id: uint }
    {
        amount: uint,
        lock-start: uint,
        lock-end: uint,
        duration: uint,
        active: bool,
        exit-block: uint,
        early-exit: bool
    }
)

;; User reputation scores
(define-map reputation-scores
    principal
    {
        total-score: uint,
        completed-positions: uint,
        early-exits: uint,
        total-commitment-time: uint,
        last-updated: uint
    }
)

;; Track user's position count
(define-map user-position-count
    principal
    uint
)

;; Penalty pool for redistributing early exit penalties
(define-data-var penalty-pool uint u0)

;; read only functions

;; Get position details
(define-read-only (get-position (user principal) (position-id uint))
    (map-get? positions { user: user, position-id: position-id })
)

;; Get user reputation score
(define-read-only (get-reputation (user principal))
    (map-get? reputation-scores user)
)

;; Get user's total positions
(define-read-only (get-user-position-count (user principal))
    (default-to u0 (map-get? user-position-count user))
)

;; Get penalty pool balance
(define-read-only (get-penalty-pool)
    (ok (var-get penalty-pool))
)

;; Calculate commitment score based on duration and amount
(define-read-only (calculate-commitment-score (amount uint) (duration uint))
    (let
        (
            (months (/ duration u4320)) ;; ~30 days in blocks
            (time-multiplier (+ base-score-multiplier (* months time-bonus-per-month)))
            (score (/ (* amount time-multiplier) u10000))
        )
        (ok score)
    )
)

;; Calculate time-weighted score for active position
(define-read-only (get-time-weighted-score (user principal) (position-id uint))
    (match (get-position user position-id)
        position
        (let
            (
                (time-elapsed (- stacks-block-height (get lock-start position)))
                (progress-percent (/ (* time-elapsed u100) (get duration position)))
            )
            (ok {
                time-elapsed: time-elapsed,
                progress: progress-percent,
                is-complete: (>= stacks-block-height (get lock-end position))
            })
        )
        (err err-not-found)
    )
)

;; Check if position can be exited
(define-read-only (can-exit-position (user principal) (position-id uint))
    (match (get-position user position-id)
        position
        (ok {
            can-exit: (get active position),
            is-early: (< stacks-block-height (get lock-end position)),
            blocks-remaining: (if (< stacks-block-height (get lock-end position))
                (- (get lock-end position) stacks-block-height)
                u0
            )
        })
        (err err-not-found)
    )
)

;; Calculate early exit penalty
(define-read-only (calculate-penalty (amount uint))
    (ok (/ (* amount early-exit-penalty-percent) u100))
)

;; public functions

;; Create a new commitment position
(define-public (create-position (amount uint) (duration uint))
    (let
        (
            (user tx-sender)
            (current-count (get-user-position-count user))
            (new-position-id (+ current-count u1))
            (lock-end (+ stacks-block-height duration))
        )
        ;; Validate inputs
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (>= duration min-lock-duration) err-invalid-duration)

        ;; Create position
        (map-set positions
            { user: user, position-id: new-position-id }
            {
                amount: amount,
                lock-start: stacks-block-height,
                lock-end: lock-end,
                duration: duration,
                active: true,
                exit-block: u0,
                early-exit: false
            }
        )

        ;; Update counters
        (map-set user-position-count user new-position-id)
        (var-set total-positions (+ (var-get total-positions) u1))
        (var-set total-commitments (+ (var-get total-commitments) amount))

        ;; Initialize reputation if needed
        (if (is-none (get-reputation user))
            (map-set reputation-scores user {
                total-score: u0,
                completed-positions: u0,
                early-exits: u0,
                total-commitment-time: u0,
                last-updated: stacks-block-height
            })
            true
        )

        (ok new-position-id)
    )
)

;; Exit position (with penalty if early)
(define-public (exit-position (position-id uint))
    (let
        (
            (user tx-sender)
            (position-key { user: user, position-id: position-id })
        )
        (match (map-get? positions position-key)
            position
            (let
                (
                    (is-early (< stacks-block-height (get lock-end position)))
                    (time-held (- stacks-block-height (get lock-start position)))
                    (amount (get amount position))
                    (penalty-amount (/ (* amount early-exit-penalty-percent) u100))
                )
                ;; Validate position is active
                (asserts! (get active position) err-position-locked)

                ;; Update position
                (map-set positions position-key
                    (merge position {
                        active: false,
                        exit-block: stacks-block-height,
                        early-exit: is-early
                    })
                )

                ;; Calculate scores
                (let
                    (
                        (commitment-score (/ (* amount time-held (+ base-score-multiplier (* (/ time-held u4320) time-bonus-per-month))) u10000))
                        (adjusted-score (if is-early
                            (/ commitment-score u2)
                            commitment-score
                        ))
                    )
                    ;; Update reputation
                    (match (get-reputation user)
                        rep
                        (begin
                            (map-set reputation-scores user {
                                total-score: (+ (get total-score rep) adjusted-score),
                                completed-positions: (+ (get completed-positions rep) u1),
                                early-exits: (if is-early
                                    (+ (get early-exits rep) u1)
                                    (get early-exits rep)
                                ),
                                total-commitment-time: (+ (get total-commitment-time rep) time-held),
                                last-updated: stacks-block-height
                            })
                            true
                        )
                        true
                    )

                    ;; Add penalty to pool if early exit
                    (if is-early
                        (var-set penalty-pool (+ (var-get penalty-pool) penalty-amount))
                        true
                    )

                    (ok {
                        exited: true,
                        early-exit: is-early,
                        penalty: (if is-early penalty-amount u0),
                        time-held: time-held
                    })
                )
            )
            err-not-found
        )
    )
)

;; Extend existing position duration
(define-public (extend-position (position-id uint) (additional-duration uint))
    (let
        (
            (user tx-sender)
            (position-key { user: user, position-id: position-id })
        )
        (match (map-get? positions position-key)
            position
            (begin
                ;; Validate position is active
                (asserts! (get active position) err-position-locked)
                (asserts! (> additional-duration u0) err-invalid-duration)

                (let
                    (
                        (new-lock-end (+ (get lock-end position) additional-duration))
                        (new-duration (+ (get duration position) additional-duration))
                    )
                    ;; Update position
                    (map-set positions position-key
                        (merge position {
                            lock-end: new-lock-end,
                            duration: new-duration
                        })
                    )

                    (ok new-lock-end)
                )
            )
            err-not-found
        )
    )
)

;; Compound into new position (roll over completed position)
(define-public (compound-position (old-position-id uint) (new-duration uint))
    (let
        (
            (user tx-sender)
        )
        (match (get-position user old-position-id)
            old-position
            (begin
                ;; Validate old position is complete and active
                (asserts! (get active old-position) err-position-locked)
                (asserts! (>= stacks-block-height (get lock-end old-position)) err-position-locked)
                (asserts! (>= new-duration min-lock-duration) err-invalid-duration)

                (let
                    (
                        (amount (get amount old-position))
                    )
                    ;; Exit old position
                    (try! (exit-position old-position-id))

                    ;; Create new position with bonus (5% compound bonus)
                    (let
                        (
                            (bonus-amount (/ (* amount u5) u100))
                            (new-amount (+ amount bonus-amount))
                            (new-position-id (try! (create-position new-amount new-duration)))
                        )
                        (ok {
                            old-position: old-position-id,
                            new-position: new-position-id,
                            bonus: bonus-amount
                        })
                    )
                )
            )
            err-not-found
        )
    )
)

;; Admin function to distribute penalty pool (owner only)
(define-public (distribute-penalty-pool (recipient principal) (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= amount (var-get penalty-pool)) err-invalid-amount)

        (var-set penalty-pool (- (var-get penalty-pool) amount))
        (ok true)
    )
)

;; Get global statistics
(define-read-only (get-stats)
    (ok {
        total-positions: (var-get total-positions),
        total-commitments: (var-get total-commitments),
        penalty-pool: (var-get penalty-pool)
    })
)
