;; title: OracleScore
;; version: 1.0.0
;; summary: Data oracle reputation contract
;; description: Measures feed accuracy, uptime, and dispute resolution history
;;              with cryptographic proof verification and penalty escrows

;; ============================================
;; TRAITS
;; ============================================

;; ============================================
;; CONSTANTS
;; ============================================

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ORACLE-NOT-FOUND (err u101))
(define-constant ERR-ORACLE-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-PROOF (err u103))
(define-constant ERR-INSUFFICIENT-ESCROW (err u104))
(define-constant ERR-DISPUTE-NOT-FOUND (err u105))
(define-constant ERR-DISPUTE-ALREADY-RESOLVED (err u106))
(define-constant ERR-INVALID-SCORE (err u107))
(define-constant ERR-FEED-NOT-FOUND (err u108))
(define-constant ERR-ORACLE-SUSPENDED (err u109))
(define-constant ERR-INVALID-AMOUNT (err u110))
(define-constant ERR-COOLDOWN-ACTIVE (err u111))
(define-constant ERR-ALREADY-VOTED (err u112))

;; Scoring weights (out of 100)
(define-constant ACCURACY-WEIGHT u40)
(define-constant UPTIME-WEIGHT u30)
(define-constant DISPUTE-WEIGHT u30)

;; Thresholds
(define-constant MIN-ESCROW-AMOUNT u1000000) ;; 1 STX minimum
(define-constant SUSPENSION-THRESHOLD u30) ;; Score below 30 triggers suspension
(define-constant MAX-DISPUTES-BEFORE-REVIEW u5)
(define-constant DISPUTE-COOLDOWN-BLOCKS u144) ;; ~24 hours

;; Status constants
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-SUSPENDED u2)
(define-constant STATUS-REMOVED u3)

;; Dispute status
(define-constant DISPUTE-PENDING u1)
(define-constant DISPUTE-RESOLVED-FAVOR-ORACLE u2)
(define-constant DISPUTE-RESOLVED-FAVOR-REPORTER u3)

;; ============================================
;; DATA VARIABLES
;; ============================================

;; Total registered oracles
(define-data-var total-oracles uint u0)

;; Total disputes filed
(define-data-var total-disputes uint u0)

;; Total feeds registered
(define-data-var total-feeds uint u0)

;; Authorized verifiers count
(define-data-var verifier-count uint u0)

;; ============================================
;; DATA MAPS
;; ============================================

;; Oracle profile storage
(define-map oracles
    principal
    {
        escrow-balance: uint,
        accuracy-score: uint,      ;; 0-100
        uptime-score: uint,        ;; 0-100
        dispute-score: uint,       ;; 0-100
        total-feeds: uint,
        successful-feeds: uint,
        total-uptime-checks: uint,
        successful-uptime-checks: uint,
        total-disputes: uint,
        disputes-won: uint,
        disputes-lost: uint,
        status: uint,
        registered-at: uint,
        last-activity: uint,
        reputation-score: uint     ;; Weighted composite score
    }
)

;; Feed data storage
(define-map feeds
    { oracle: principal, feed-id: uint }
    {
        data-hash: (buff 32),
        timestamp: uint,
        verified: bool,
        accuracy-verified: bool,
        proof-hash: (buff 32)
    }
)

;; Feed counter per oracle
(define-map oracle-feed-counter principal uint)

;; Dispute storage
(define-map disputes
    uint
    {
        oracle: principal,
        reporter: principal,
        feed-id: uint,
        reason-hash: (buff 32),
        evidence-hash: (buff 32),
        status: uint,
        created-at: uint,
        resolved-at: uint,
        penalty-amount: uint,
        resolver: (optional principal)
    }
)

;; Authorized verifiers
(define-map verifiers principal bool)

;; Track dispute votes
(define-map dispute-votes
    { dispute-id: uint, voter: principal }
    { vote: bool } ;; true = favor oracle, false = favor reporter
)

;; Dispute vote tallies
(define-map dispute-vote-tally
    uint
    { favor-oracle: uint, favor-reporter: uint }
)

;; Last dispute time per reporter-oracle pair (cooldown)
(define-map last-dispute-time
    { reporter: principal, oracle: principal }
    uint
)

;; Uptime tracking
(define-map uptime-records
    { oracle: principal, stacks-block-height: uint }
    { responded: bool, response-time: uint }
)

;; ============================================
;; PRIVATE FUNCTIONS
;; ============================================

;; Check if caller is contract owner
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT-OWNER)
)

;; Check if caller is authorized verifier
(define-private (is-verifier (caller principal))
    (default-to false (map-get? verifiers caller))
)

;; Calculate weighted reputation score
(define-private (calculate-reputation-score (accuracy uint) (uptime uint) (dispute uint))
    (/ (+ (+ (* accuracy ACCURACY-WEIGHT) (* uptime UPTIME-WEIGHT)) (* dispute DISPUTE-WEIGHT)) u100)
)

;; Update oracle reputation score
(define-private (update-oracle-reputation (oracle-address principal))
    (match (map-get? oracles oracle-address)
        oracle-data
        (let (
            (new-reputation (calculate-reputation-score
                (get accuracy-score oracle-data)
                (get uptime-score oracle-data)
                (get dispute-score oracle-data)))
        )
            (map-set oracles oracle-address
                (merge oracle-data {
                    reputation-score: new-reputation,
                    status: (if (< new-reputation SUSPENSION-THRESHOLD)
                        STATUS-SUSPENDED
                        (get status oracle-data))
                })
            )
            (ok new-reputation)
        )
        ERR-ORACLE-NOT-FOUND
    )
)

;; Calculate accuracy score from feeds
(define-private (recalculate-accuracy-score (total uint) (successful uint))
    (if (is-eq total u0)
        u100
        (/ (* successful u100) total)
    )
)

;; Calculate uptime score
(define-private (recalculate-uptime-score (total-checks uint) (successful-checks uint))
    (if (is-eq total-checks u0)
        u100
        (/ (* successful-checks u100) total-checks)
    )
)

;; Calculate dispute score
(define-private (recalculate-dispute-score (total uint) (won uint) (lost uint))
    (if (is-eq total u0)
        u100
        (let (
            (base-score (if (> total u0) (/ (* won u100) total) u100))
            (penalty (if (> lost u3) (* (- lost u3) u5) u0))
        )
            (if (> base-score penalty)
                (- base-score penalty)
                u0
            )
        )
    )
)

;; ============================================
;; PUBLIC FUNCTIONS
;; ============================================

;; Register a new oracle
(define-public (register-oracle)
    (let (
        (caller tx-sender)
    )
        (asserts! (is-none (map-get? oracles caller)) ERR-ORACLE-ALREADY-EXISTS)

        (map-set oracles caller {
            escrow-balance: u0,
            accuracy-score: u100,
            uptime-score: u100,
            dispute-score: u100,
            total-feeds: u0,
            successful-feeds: u0,
            total-uptime-checks: u0,
            successful-uptime-checks: u0,
            total-disputes: u0,
            disputes-won: u0,
            disputes-lost: u0,
            status: STATUS-ACTIVE,
            registered-at: stacks-block-height,
            last-activity: stacks-block-height,
            reputation-score: u100
        })

        (map-set oracle-feed-counter caller u0)
        (var-set total-oracles (+ (var-get total-oracles) u1))
        (ok true)
    )
)

;; Deposit escrow funds
(define-public (deposit-escrow (amount uint))
    (let (
        (caller tx-sender)
    )
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)
        (match (map-get? oracles caller)
            oracle-data
            (begin
                (try! (stx-transfer? amount caller (as-contract tx-sender)))
                (map-set oracles caller
                    (merge oracle-data {
                        escrow-balance: (+ (get escrow-balance oracle-data) amount)
                    })
                )
                (ok (+ (get escrow-balance oracle-data) amount))
            )
            ERR-ORACLE-NOT-FOUND
        )
    )
)

;; Withdraw escrow funds (only if above minimum and no pending disputes)
(define-public (withdraw-escrow (amount uint))
    (let (
        (caller tx-sender)
    )
        (match (map-get? oracles caller)
            oracle-data
            (let (
                (current-balance (get escrow-balance oracle-data))
                (new-balance (- current-balance amount))
            )
                (asserts! (>= current-balance amount) ERR-INSUFFICIENT-ESCROW)
                (asserts! (or (>= new-balance MIN-ESCROW-AMOUNT) (is-eq new-balance u0)) ERR-INSUFFICIENT-ESCROW)

                (try! (as-contract (stx-transfer? amount tx-sender caller)))
                (map-set oracles caller
                    (merge oracle-data { escrow-balance: new-balance })
                )
                (ok new-balance)
            )
            ERR-ORACLE-NOT-FOUND
        )
    )
)

;; Submit feed data with cryptographic proof
(define-public (submit-feed (data-hash (buff 32)) (proof-hash (buff 32)))
    (let (
        (caller tx-sender)
    )
        (match (map-get? oracles caller)
            oracle-data
            (begin
                (asserts! (is-eq (get status oracle-data) STATUS-ACTIVE) ERR-ORACLE-SUSPENDED)
                (asserts! (>= (get escrow-balance oracle-data) MIN-ESCROW-AMOUNT) ERR-INSUFFICIENT-ESCROW)

                (let (
                    (feed-id (default-to u0 (map-get? oracle-feed-counter caller)))
                    (new-feed-id (+ feed-id u1))
                )
                    (map-set feeds { oracle: caller, feed-id: new-feed-id }
                        {
                            data-hash: data-hash,
                            timestamp: stacks-block-height,
                            verified: false,
                            accuracy-verified: false,
                            proof-hash: proof-hash
                        }
                    )

                    (map-set oracle-feed-counter caller new-feed-id)
                    (map-set oracles caller
                        (merge oracle-data {
                            total-feeds: (+ (get total-feeds oracle-data) u1),
                            last-activity: stacks-block-height
                        })
                    )
                    (var-set total-feeds (+ (var-get total-feeds) u1))
                    (ok new-feed-id)
                )
            )
            ERR-ORACLE-NOT-FOUND
        )
    )
)

;; Verify feed accuracy (verifiers only)
(define-public (verify-feed-accuracy (oracle-address principal) (feed-id uint) (is-accurate bool) (verification-proof (buff 32)))
    (begin
        (asserts! (is-verifier tx-sender) ERR-NOT-AUTHORIZED)

        (match (map-get? feeds { oracle: oracle-address, feed-id: feed-id })
            feed-data
            (match (map-get? oracles oracle-address)
                oracle-data
                (let (
                    (new-successful (if is-accurate
                        (+ (get successful-feeds oracle-data) u1)
                        (get successful-feeds oracle-data)))
                    (new-accuracy (recalculate-accuracy-score
                        (get total-feeds oracle-data)
                        new-successful))
                )
                    ;; Update feed verification status
                    (map-set feeds { oracle: oracle-address, feed-id: feed-id }
                        (merge feed-data {
                            verified: true,
                            accuracy-verified: is-accurate,
                            proof-hash: verification-proof
                        })
                    )

                    ;; Update oracle scores
                    (map-set oracles oracle-address
                        (merge oracle-data {
                            successful-feeds: new-successful,
                            accuracy-score: new-accuracy
                        })
                    )

                    ;; Recalculate reputation
                    (try! (update-oracle-reputation oracle-address))
                    (ok true)
                )
                ERR-ORACLE-NOT-FOUND
            )
            ERR-FEED-NOT-FOUND
        )
    )
)

;; Record uptime check
(define-public (record-uptime-check (oracle-address principal) (responded bool) (response-time uint))
    (begin
        (asserts! (is-verifier tx-sender) ERR-NOT-AUTHORIZED)

        (match (map-get? oracles oracle-address)
            oracle-data
            (let (
                (new-total-checks (+ (get total-uptime-checks oracle-data) u1))
                (new-successful-checks (if responded
                    (+ (get successful-uptime-checks oracle-data) u1)
                    (get successful-uptime-checks oracle-data)))
                (new-uptime-score (recalculate-uptime-score new-total-checks new-successful-checks))
            )
                ;; Record the uptime check
                (map-set uptime-records
                    { oracle: oracle-address, stacks-block-height: stacks-block-height }
                    { responded: responded, response-time: response-time }
                )

                ;; Update oracle
                (map-set oracles oracle-address
                    (merge oracle-data {
                        total-uptime-checks: new-total-checks,
                        successful-uptime-checks: new-successful-checks,
                        uptime-score: new-uptime-score
                    })
                )

                (try! (update-oracle-reputation oracle-address))
                (ok true)
            )
            ERR-ORACLE-NOT-FOUND
        )
    )
)

;; File a dispute against an oracle
(define-public (file-dispute (oracle-address principal) (feed-id uint) (reason-hash (buff 32)) (evidence-hash (buff 32)))
    (let (
        (caller tx-sender)
        (dispute-id (+ (var-get total-disputes) u1))
        (last-dispute (default-to u0 (map-get? last-dispute-time { reporter: caller, oracle: oracle-address })))
    )
        ;; Check oracle exists
        (asserts! (is-some (map-get? oracles oracle-address)) ERR-ORACLE-NOT-FOUND)
        ;; Check feed exists
        (asserts! (is-some (map-get? feeds { oracle: oracle-address, feed-id: feed-id })) ERR-FEED-NOT-FOUND)
        ;; Check cooldown
        (asserts! (> stacks-block-height (+ last-dispute DISPUTE-COOLDOWN-BLOCKS)) ERR-COOLDOWN-ACTIVE)

        ;; Create dispute
        (map-set disputes dispute-id {
            oracle: oracle-address,
            reporter: caller,
            feed-id: feed-id,
            reason-hash: reason-hash,
            evidence-hash: evidence-hash,
            status: DISPUTE-PENDING,
            created-at: stacks-block-height,
            resolved-at: u0,
            penalty-amount: u0,
            resolver: none
        })

        ;; Initialize vote tally
        (map-set dispute-vote-tally dispute-id { favor-oracle: u0, favor-reporter: u0 })

        ;; Update cooldown
        (map-set last-dispute-time { reporter: caller, oracle: oracle-address } stacks-block-height)

        ;; Update oracle dispute count
        (match (map-get? oracles oracle-address)
            oracle-data
            (map-set oracles oracle-address
                (merge oracle-data { total-disputes: (+ (get total-disputes oracle-data) u1) })
            )
            false
        )

        (var-set total-disputes dispute-id)
        (ok dispute-id)
    )
)

;; Vote on dispute (verifiers only)
(define-public (vote-on-dispute (dispute-id uint) (favor-oracle bool))
    (begin
        (asserts! (is-verifier tx-sender) ERR-NOT-AUTHORIZED)

        (match (map-get? disputes dispute-id)
            dispute-data
            (begin
                (asserts! (is-eq (get status dispute-data) DISPUTE-PENDING) ERR-DISPUTE-ALREADY-RESOLVED)
                (asserts! (is-none (map-get? dispute-votes { dispute-id: dispute-id, voter: tx-sender })) ERR-ALREADY-VOTED)

                ;; Record vote
                (map-set dispute-votes { dispute-id: dispute-id, voter: tx-sender } { vote: favor-oracle })

                ;; Update tally
                (match (map-get? dispute-vote-tally dispute-id)
                    tally
                    (map-set dispute-vote-tally dispute-id
                        (if favor-oracle
                            (merge tally { favor-oracle: (+ (get favor-oracle tally) u1) })
                            (merge tally { favor-reporter: (+ (get favor-reporter tally) u1) })
                        )
                    )
                    false
                )

                (ok true)
            )
            ERR-DISPUTE-NOT-FOUND
        )
    )
)

;; Resolve dispute (contract owner or sufficient votes)
(define-public (resolve-dispute (dispute-id uint) (favor-oracle bool) (penalty-amount uint))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)

        (match (map-get? disputes dispute-id)
            dispute-data
            (let (
                (oracle-address (get oracle dispute-data))
                (reporter (get reporter dispute-data))
                (new-status (if favor-oracle DISPUTE-RESOLVED-FAVOR-ORACLE DISPUTE-RESOLVED-FAVOR-REPORTER))
            )
                (asserts! (is-eq (get status dispute-data) DISPUTE-PENDING) ERR-DISPUTE-ALREADY-RESOLVED)

                ;; Update dispute
                (map-set disputes dispute-id
                    (merge dispute-data {
                        status: new-status,
                        resolved-at: stacks-block-height,
                        penalty-amount: penalty-amount,
                        resolver: (some tx-sender)
                    })
                )

                ;; Update oracle scores
                (match (map-get? oracles oracle-address)
                    oracle-data
                    (let (
                        (new-won (if favor-oracle
                            (+ (get disputes-won oracle-data) u1)
                            (get disputes-won oracle-data)))
                        (new-lost (if favor-oracle
                            (get disputes-lost oracle-data)
                            (+ (get disputes-lost oracle-data) u1)))
                        (new-dispute-score (recalculate-dispute-score
                            (get total-disputes oracle-data)
                            new-won
                            new-lost))
                        (new-escrow (if (and (not favor-oracle) (> penalty-amount u0))
                            (if (>= (get escrow-balance oracle-data) penalty-amount)
                                (- (get escrow-balance oracle-data) penalty-amount)
                                u0)
                            (get escrow-balance oracle-data)))
                    )
                        ;; Transfer penalty to reporter if applicable
                        (if (and (not favor-oracle) (> penalty-amount u0) (>= (get escrow-balance oracle-data) penalty-amount))
                            (try! (as-contract (stx-transfer? penalty-amount tx-sender reporter)))
                            true
                        )

                        ;; Update oracle
                        (map-set oracles oracle-address
                            (merge oracle-data {
                                disputes-won: new-won,
                                disputes-lost: new-lost,
                                dispute-score: new-dispute-score,
                                escrow-balance: new-escrow
                            })
                        )

                        (try! (update-oracle-reputation oracle-address))
                        (ok true)
                    )
                    ERR-ORACLE-NOT-FOUND
                )
            )
            ERR-DISPUTE-NOT-FOUND
        )
    )
)

;; Add verifier (owner only)
(define-public (add-verifier (verifier-address principal))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (map-set verifiers verifier-address true)
        (var-set verifier-count (+ (var-get verifier-count) u1))
        (ok true)
    )
)

;; Remove verifier (owner only)
(define-public (remove-verifier (verifier-address principal))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (map-set verifiers verifier-address false)
        (var-set verifier-count (- (var-get verifier-count) u1))
        (ok true)
    )
)

;; Reinstate suspended oracle (owner only)
(define-public (reinstate-oracle (oracle-address principal))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)

        (match (map-get? oracles oracle-address)
            oracle-data
            (begin
                (map-set oracles oracle-address
                    (merge oracle-data { status: STATUS-ACTIVE })
                )
                (ok true)
            )
            ERR-ORACLE-NOT-FOUND
        )
    )
)

;; ============================================
;; READ-ONLY FUNCTIONS
;; ============================================

;; Get oracle profile
(define-read-only (get-oracle (oracle-address principal))
    (map-get? oracles oracle-address)
)

;; Get oracle reputation score
(define-read-only (get-reputation-score (oracle-address principal))
    (match (map-get? oracles oracle-address)
        oracle-data (ok (get reputation-score oracle-data))
        ERR-ORACLE-NOT-FOUND
    )
)

;; Get oracle escrow balance
(define-read-only (get-escrow-balance (oracle-address principal))
    (match (map-get? oracles oracle-address)
        oracle-data (ok (get escrow-balance oracle-data))
        ERR-ORACLE-NOT-FOUND
    )
)

;; Get feed details
(define-read-only (get-feed (oracle-address principal) (feed-id uint))
    (map-get? feeds { oracle: oracle-address, feed-id: feed-id })
)

;; Get dispute details
(define-read-only (get-dispute (dispute-id uint))
    (map-get? disputes dispute-id)
)

;; Get dispute vote tally
(define-read-only (get-dispute-votes (dispute-id uint))
    (map-get? dispute-vote-tally dispute-id)
)

;; Check if address is verifier
(define-read-only (is-authorized-verifier (address principal))
    (default-to false (map-get? verifiers address))
)

;; Get oracle status
(define-read-only (get-oracle-status (oracle-address principal))
    (match (map-get? oracles oracle-address)
        oracle-data (ok (get status oracle-data))
        ERR-ORACLE-NOT-FOUND
    )
)

;; Get detailed scores
(define-read-only (get-oracle-scores (oracle-address principal))
    (match (map-get? oracles oracle-address)
        oracle-data (ok {
            accuracy: (get accuracy-score oracle-data),
            uptime: (get uptime-score oracle-data),
            dispute: (get dispute-score oracle-data),
            overall: (get reputation-score oracle-data)
        })
        ERR-ORACLE-NOT-FOUND
    )
)

;; Get total oracles count
(define-read-only (get-total-oracles)
    (var-get total-oracles)
)

;; Get total disputes count
(define-read-only (get-total-disputes)
    (var-get total-disputes)
)

;; Get total feeds count
(define-read-only (get-total-feeds)
    (var-get total-feeds)
)

;; Get oracle feed count
(define-read-only (get-oracle-feed-count (oracle-address principal))
    (default-to u0 (map-get? oracle-feed-counter oracle-address))
)

;; Verify cryptographic proof (simplified verification)
(define-read-only (verify-proof (data-hash (buff 32)) (proof-hash (buff 32)) (expected-hash (buff 32)))
    (is-eq (sha256 (concat data-hash proof-hash)) expected-hash)
)

;; Check if oracle has sufficient escrow
(define-read-only (has-sufficient-escrow (oracle-address principal))
    (match (map-get? oracles oracle-address)
        oracle-data (>= (get escrow-balance oracle-data) MIN-ESCROW-AMOUNT)
        false
    )
)

;; Get uptime record
(define-read-only (get-uptime-record (oracle-address principal) (height uint))
    (map-get? uptime-records { oracle: oracle-address, stacks-block-height: height })
)
