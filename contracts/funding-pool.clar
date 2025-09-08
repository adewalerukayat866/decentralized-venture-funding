;; Funding Pool Smart Contract
;; Capital pool management and investor onboarding

;; Constants
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_INSUFFICIENT_FUNDS (err u402))
(define-constant ERR_POOL_NOT_FOUND (err u404))
(define-constant ERR_INVALID_AMOUNT (err u400))
(define-constant ERR_POOL_CLOSED (err u403))
(define-constant ERR_ALREADY_INVESTED (err u405))

(define-constant CONTRACT_OWNER tx-sender)
(define-constant MIN_INVESTMENT u1000000000)
(define-constant MAX_POOLS u100)

;; Data Variables
(define-data-var total-pools uint u0)
(define-data-var total-invested uint u0)
(define-data-var admin principal CONTRACT_OWNER)
(define-data-var is-paused bool false)

;; Data Maps
(define-map funding-pools uint {
    manager: principal,
    target-amount: uint,
    raised-amount: uint,
    investor-count: uint,
    investment-focus: (string-ascii 100),
    is-active: bool,
    created-at: uint,
    deadline: uint,
    fee-percentage: uint
})

(define-map pool-investors { pool-id: uint, investor: principal } {
    investment-amount: uint,
    investment-date: uint,
    share-percentage: uint,
    is-verified: bool
})

(define-map investor-profiles principal {
    total-invested: uint,
    active-investments: uint,
    kyc-status: (string-ascii 20),
    risk-profile: (string-ascii 20),
    accredited: bool
})

(define-map pool-governance uint {
    voting-threshold: uint,
    proposal-count: uint,
    active-proposals: uint,
    governance-token: (string-ascii 50)
})

;; Counters
(define-data-var pool-counter uint u0)

;; Read-only functions
(define-read-only (get-pool-info (pool-id uint))
    (map-get? funding-pools pool-id))

(define-read-only (get-investor-info (pool-id uint) (investor principal))
    (map-get? pool-investors { pool-id: pool-id, investor: investor }))

(define-read-only (get-investor-profile (investor principal))
    (map-get? investor-profiles investor))

(define-read-only (get-total-pools)
    (var-get pool-counter))

;; Private functions
(define-private (is-admin (caller principal))
    (is-eq caller (var-get admin)))

(define-private (increment-pool-counter)
    (let ((current (var-get pool-counter))
          (new-counter (+ current u1)))
        (var-set pool-counter new-counter)
        new-counter))

;; Public functions
(define-public (create-funding-pool 
    (target-amount uint)
    (investment-focus (string-ascii 100))
    (deadline uint)
    (fee-percentage uint))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (> target-amount MIN_INVESTMENT) ERR_INVALID_AMOUNT)
        (asserts! (<= fee-percentage u1000) ERR_INVALID_AMOUNT)
        
        (let ((pool-id (increment-pool-counter)))
            (map-set funding-pools pool-id {
                manager: tx-sender,
                target-amount: target-amount,
                raised-amount: u0,
                investor-count: u0,
                investment-focus: investment-focus,
                is-active: true,
                created-at: block-height,
                deadline: deadline,
                fee-percentage: fee-percentage
            })
            
            (map-set pool-governance pool-id {
                voting-threshold: u6700,
                proposal-count: u0,
                active-proposals: u0,
                governance-token: "FUND-TOKEN"
            })
            
            (var-set total-pools (+ (var-get total-pools) u1))
            (ok pool-id))))

(define-public (invest-in-pool (pool-id uint) (amount uint))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (>= amount MIN_INVESTMENT) ERR_INVALID_AMOUNT)
        
        (match (get-pool-info pool-id)
            pool-data
                (begin
                    (asserts! (get is-active pool-data) ERR_POOL_CLOSED)
                    (asserts! (<= block-height (get deadline pool-data)) ERR_POOL_CLOSED)
                    
                    (match (stx-transfer? amount tx-sender (as-contract tx-sender))
                        success
                            (let ((new-raised (+ (get raised-amount pool-data) amount))
                                  (share-pct (/ (* amount u10000) (get target-amount pool-data))))
                                
                                (map-set funding-pools pool-id
                                    (merge pool-data {
                                        raised-amount: new-raised,
                                        investor-count: (+ (get investor-count pool-data) u1)
                                    }))
                                
                                (map-set pool-investors { pool-id: pool-id, investor: tx-sender } {
                                    investment-amount: amount,
                                    investment-date: block-height,
                                    share-percentage: share-pct,
                                    is-verified: true
                                })
                                
                                (let ((current-profile (default-to 
                                    { total-invested: u0, active-investments: u0, kyc-status: "pending", risk-profile: "moderate", accredited: false }
                                    (get-investor-profile tx-sender))))
                                    (map-set investor-profiles tx-sender
                                        (merge current-profile {
                                            total-invested: (+ (get total-invested current-profile) amount),
                                            active-investments: (+ (get active-investments current-profile) u1)
                                        })))
                                
                                (var-set total-invested (+ (var-get total-invested) amount))
                                (ok true))
                        error ERR_INSUFFICIENT_FUNDS))
            ERR_POOL_NOT_FOUND)))

(define-public (distribute-returns (pool-id uint) (total-returns uint))
    (begin
        (match (get-pool-info pool-id)
            pool-data
                (begin
                    (asserts! (is-eq tx-sender (get manager pool-data)) ERR_UNAUTHORIZED)
                    (asserts! (> total-returns u0) ERR_INVALID_AMOUNT)
                    
                    (let ((management-fee (/ (* total-returns (get fee-percentage pool-data)) u10000))
                          (investor-returns (- total-returns management-fee)))
                        
                        (match (as-contract (stx-transfer? management-fee tx-sender (get manager pool-data)))
                            success (ok investor-returns)
                            error ERR_INSUFFICIENT_FUNDS)))
            ERR_POOL_NOT_FOUND)))

(define-public (close-pool (pool-id uint))
    (begin
        (match (get-pool-info pool-id)
            pool-data
                (begin
                    (asserts! (is-eq tx-sender (get manager pool-data)) ERR_UNAUTHORIZED)
                    (map-set funding-pools pool-id
                        (merge pool-data { is-active: false }))
                    (ok true))
            ERR_POOL_NOT_FOUND)))

(define-public (update-kyc-status (investor principal) (status (string-ascii 20)))
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (match (get-investor-profile investor)
            profile
                (begin
                    (map-set investor-profiles investor
                        (merge profile { kyc-status: status }))
                    (ok true))
            (begin
                (map-set investor-profiles investor {
                    total-invested: u0,
                    active-investments: u0,
                    kyc-status: status,
                    risk-profile: "moderate",
                    accredited: false
                })
                (ok true)))))

(define-public (pause-contract)
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (var-set is-paused true)
        (ok true)))

(define-public (resume-contract)
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (var-set is-paused false)
        (ok true)))

(define-public (transfer-admin (new-admin principal))
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (var-set admin new-admin)
        (ok true)))
