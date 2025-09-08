;; Investment Tracker Smart Contract  
;; Portfolio management and performance analytics

;; Constants
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_INVESTMENT_NOT_FOUND (err u404))
(define-constant ERR_INVALID_AMOUNT (err u400))
(define-constant ERR_INVALID_VALUATION (err u402))
(define-constant ERR_ALREADY_EXISTS (err u405))

(define-constant CONTRACT_OWNER tx-sender)
(define-constant MAX_INVESTMENTS u1000)

;; Data Variables
(define-data-var total-investments uint u0)
(define-data-var total-portfolio-value uint u0)
(define-data-var admin principal CONTRACT_OWNER)
(define-data-var is-paused bool false)

;; Data Maps
(define-map investments uint {
    venture-name: (string-ascii 100),
    investment-amount: uint,
    current-valuation: uint,
    investment-date: uint,
    investor: principal,
    funding-round: (string-ascii 20),
    sector: (string-ascii 50),
    status: (string-ascii 20),
    exit-date: (optional uint),
    exit-amount: (optional uint)
})

(define-map investment-performance uint {
    roi-percentage: uint,
    multiple-return: uint,
    time-invested: uint,
    last-valuation-update: uint,
    performance-score: uint,
    risk-rating: (string-ascii 20)
})

(define-map venture-profiles (string-ascii 100) {
    total-funding: uint,
    funding-rounds: uint,
    current-stage: (string-ascii 30),
    team-size: uint,
    market-size: uint,
    revenue: uint,
    burn-rate: uint
})

(define-map portfolio-analytics principal {
    total-investments: uint,
    portfolio-value: uint,
    realized-returns: uint,
    unrealized-gains: uint,
    average-roi: uint,
    best-performing: (optional uint),
    worst-performing: (optional uint)
})

(define-map due-diligence uint {
    financial-score: uint,
    team-score: uint,
    market-score: uint,
    technology-score: uint,
    overall-score: uint,
    recommendation: (string-ascii 20),
    analyst: principal
})

;; Counters
(define-data-var investment-counter uint u0)

;; Read-only functions
(define-read-only (get-investment-info (investment-id uint))
    (map-get? investments investment-id))

(define-read-only (get-investment-performance (investment-id uint))
    (map-get? investment-performance investment-id))

(define-read-only (get-venture-profile (venture-name (string-ascii 100)))
    (map-get? venture-profiles venture-name))

(define-read-only (get-portfolio-analytics (investor principal))
    (map-get? portfolio-analytics investor))

(define-read-only (get-due-diligence (investment-id uint))
    (map-get? due-diligence investment-id))

(define-read-only (get-total-investments)
    (var-get investment-counter))

(define-read-only (calculate-roi (investment-id uint))
    (match (get-investment-info investment-id)
        investment
            (let ((initial-amount (get investment-amount investment))
                  (current-value (get current-valuation investment)))
                (if (> initial-amount u0)
                    (ok (/ (* (- current-value initial-amount) u10000) initial-amount))
                    ERR_INVALID_AMOUNT))
        ERR_INVESTMENT_NOT_FOUND))

;; Private functions
(define-private (is-admin (caller principal))
    (is-eq caller (var-get admin)))

(define-private (increment-investment-counter)
    (let ((current (var-get investment-counter))
          (new-counter (+ current u1)))
        (var-set investment-counter new-counter)
        new-counter))

(define-private (update-portfolio-analytics (investor principal) (investment-amount uint) (current-valuation uint))
    (let ((current-analytics (default-to 
        { total-investments: u0, portfolio-value: u0, realized-returns: u0, unrealized-gains: u0, 
          average-roi: u0, best-performing: none, worst-performing: none }
        (get-portfolio-analytics investor))))
        (map-set portfolio-analytics investor
            (merge current-analytics {
                total-investments: (+ (get total-investments current-analytics) u1),
                portfolio-value: (+ (get portfolio-value current-analytics) current-valuation)
            }))))

;; Public functions
(define-public (track-investment 
    (venture-name (string-ascii 100))
    (investment-amount uint)
    (funding-round (string-ascii 20))
    (sector (string-ascii 50)))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (> investment-amount u0) ERR_INVALID_AMOUNT)
        
        (let ((investment-id (increment-investment-counter)))
            (map-set investments investment-id {
                venture-name: venture-name,
                investment-amount: investment-amount,
                current-valuation: investment-amount,
                investment-date: block-height,
                investor: tx-sender,
                funding-round: funding-round,
                sector: sector,
                status: "active",
                exit-date: none,
                exit-amount: none
            })
            
            (map-set investment-performance investment-id {
                roi-percentage: u0,
                multiple-return: u10000,
                time-invested: u0,
                last-valuation-update: block-height,
                performance-score: u50,
                risk-rating: "medium"
            })
            
            (update-portfolio-analytics tx-sender investment-amount investment-amount)
            (var-set total-investments (+ (var-get total-investments) u1))
            (var-set total-portfolio-value (+ (var-get total-portfolio-value) investment-amount))
            (ok investment-id))))

(define-public (update-valuation (investment-id uint) (new-valuation uint))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (> new-valuation u0) ERR_INVALID_VALUATION)
        
        (match (get-investment-info investment-id)
            investment
                (begin
                    (asserts! (is-eq tx-sender (get investor investment)) ERR_UNAUTHORIZED)
                    
                    (let ((old-valuation (get current-valuation investment))
                          (investment-amount (get investment-amount investment)))
                        
                        (map-set investments investment-id
                            (merge investment { current-valuation: new-valuation }))
                        
                        (let ((roi-pct (if (> investment-amount u0)
                                (/ (* (- new-valuation investment-amount) u10000) investment-amount)
                                u0))
                              (multiple (if (> investment-amount u0)
                                (/ (* new-valuation u10000) investment-amount)
                                u10000)))
                            
                            (match (get-investment-performance investment-id)
                                perf
                                    (map-set investment-performance investment-id
                                        (merge perf {
                                            roi-percentage: roi-pct,
                                            multiple-return: multiple,
                                            last-valuation-update: block-height
                                        }))
                                false))
                        
                        (var-set total-portfolio-value 
                            (+ (- (var-get total-portfolio-value) old-valuation) new-valuation))
                        (ok true)))
            ERR_INVESTMENT_NOT_FOUND)))

(define-public (record-exit (investment-id uint) (exit-amount uint))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (> exit-amount u0) ERR_INVALID_AMOUNT)
        
        (match (get-investment-info investment-id)
            investment
                (begin
                    (asserts! (is-eq tx-sender (get investor investment)) ERR_UNAUTHORIZED)
                    (asserts! (is-eq (get status investment) "active") ERR_INVALID_AMOUNT)
                    
                    (map-set investments investment-id
                        (merge investment {
                            status: "exited",
                            exit-date: (some block-height),
                            exit-amount: (some exit-amount)
                        }))
                    
                    (let ((investment-amount (get investment-amount investment))
                          (realized-return (if (> exit-amount investment-amount)
                                (- exit-amount investment-amount)
                                u0)))
                        
                        (match (get-portfolio-analytics tx-sender)
                            analytics
                                (map-set portfolio-analytics tx-sender
                                    (merge analytics {
                                        realized-returns: (+ (get realized-returns analytics) realized-return)
                                    }))
                            false))
                    (ok true))
            ERR_INVESTMENT_NOT_FOUND)))

(define-public (submit-due-diligence 
    (investment-id uint)
    (financial-score uint)
    (team-score uint)
    (market-score uint)
    (technology-score uint))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (<= financial-score u100) ERR_INVALID_AMOUNT)
        (asserts! (<= team-score u100) ERR_INVALID_AMOUNT)
        (asserts! (<= market-score u100) ERR_INVALID_AMOUNT)
        (asserts! (<= technology-score u100) ERR_INVALID_AMOUNT)
        
        (let ((overall-score (/ (+ financial-score team-score market-score technology-score) u4))
              (recommendation (if (>= overall-score u75) "strong-buy"
                             (if (>= overall-score u60) "buy"
                             (if (>= overall-score u40) "hold" "avoid")))))
            
            (map-set due-diligence investment-id {
                financial-score: financial-score,
                team-score: team-score,
                market-score: market-score,
                technology-score: technology-score,
                overall-score: overall-score,
                recommendation: recommendation,
                analyst: tx-sender
            })
            (ok overall-score))))

(define-public (update-venture-profile 
    (venture-name (string-ascii 100))
    (revenue uint)
    (burn-rate uint)
    (team-size uint))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        
        (let ((current-profile (default-to
            { total-funding: u0, funding-rounds: u0, current-stage: "seed", 
              team-size: u0, market-size: u0, revenue: u0, burn-rate: u0 }
            (get-venture-profile venture-name))))
            
            (map-set venture-profiles venture-name
                (merge current-profile {
                    revenue: revenue,
                    burn-rate: burn-rate,
                    team-size: team-size
                }))
            (ok true))))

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
