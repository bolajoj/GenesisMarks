;; GenesisMarks - Decentralized Invention Patent Registry on Stacks
;; A smart contract for establishing prior art and invention timestamps

;; Constants
(define-constant REGISTRY_STEWARD tx-sender)
(define-constant ERR_PERMISSION_DENIED (err u600))
(define-constant ERR_INVENTION_RECORDED (err u601))
(define-constant ERR_INVENTION_UNAVAILABLE (err u602))
(define-constant ERR_INVALID_IDENTIFIER (err u603))
(define-constant ERR_FEE_MISCONFIGURATION (err u604))
(define-constant ERR_TRANSFER_MALFUNCTION (err u605))

;; Data Variables
(define-data-var recording-fee uint u5000000) ;; 5 STX in microSTX
(define-data-var total-inventions uint u0)
(define-data-var registry-enabled bool true)

;; Data Maps
(define-map invention-records 
  { invention-identifier: (buff 32) }
  {
    inventor: principal,
    recorded-moment: uint,
    ledger-altitude: uint,
    invention-summary: (string-ascii 256),
    fee-collected: uint
  }
)

(define-map inventor-portfolio
  { inventor: principal }
  { inventions: uint }
)

(define-map invention-originator
  { invention-identifier: (buff 32) }
  { originator: principal }
)

;; Public Functions

;; Record invention with identifier and summary
(define-public (record-invention (invention-identifier (buff 32)) (invention-summary (string-ascii 256)))
  (let
    (
      (fee-amount (var-get recording-fee))
      (ledger-altitude block-height)
      (recorded-moment (unwrap! (get-block-info? time ledger-altitude) ERR_INVALID_IDENTIFIER))
    )
    (asserts! (var-get registry-enabled) ERR_PERMISSION_DENIED)
    (asserts! (> (len invention-identifier) u0) ERR_INVALID_IDENTIFIER)
    (asserts! (is-none (map-get? invention-records { invention-identifier: invention-identifier })) ERR_INVENTION_RECORDED)
    
    ;; Collect recording fee
    (try! (stx-transfer? fee-amount tx-sender (as-contract tx-sender)))
    
    ;; Store invention record
    (map-set invention-records
      { invention-identifier: invention-identifier }
      {
        inventor: tx-sender,
        recorded-moment: recorded-moment,
        ledger-altitude: ledger-altitude,
        invention-summary: invention-summary,
        fee-collected: fee-amount
      }
    )
    
    ;; Establish originator
    (map-set invention-originator
      { invention-identifier: invention-identifier }
      { originator: tx-sender }
    )
    
    ;; Update inventor portfolio
    (map-set inventor-portfolio
      { inventor: tx-sender }
      { inventions: (+ (get-inventor-count tx-sender) u1) }
    )
    
    ;; Increment global tally
    (var-set total-inventions (+ (var-get total-inventions) u1))
    
    (ok { 
      invention-identifier: invention-identifier,
      inventor: tx-sender,
      recorded-moment: recorded-moment,
      ledger-altitude: ledger-altitude
    })
  )
)

;; Validate invention record
(define-public (validate-invention (invention-identifier (buff 32)))
  (match (map-get? invention-records { invention-identifier: invention-identifier })
    invention-data (ok invention-data)
    ERR_INVENTION_UNAVAILABLE
  )
)

;; Amend invention summary
(define-public (amend-summary (invention-identifier (buff 32)) (updated-summary (string-ascii 256)))
  (let
    (
      (current-record (unwrap! (map-get? invention-records { invention-identifier: invention-identifier }) ERR_INVENTION_UNAVAILABLE))
      (originator-data (unwrap! (map-get? invention-originator { invention-identifier: invention-identifier }) ERR_INVENTION_UNAVAILABLE))
    )
    (asserts! (is-eq tx-sender (get originator originator-data)) ERR_PERMISSION_DENIED)
    
    (map-set invention-records
      { invention-identifier: invention-identifier }
      (merge current-record { invention-summary: updated-summary })
    )
    
    (ok true)
  )
)

;; Batch record inventions
(define-public (batch-record (identifiers (list 10 (buff 32))) (summaries (list 10 (string-ascii 256))))
  (let
    (
      (total-fee (* (var-get recording-fee) (len identifiers)))
    )
    (asserts! (var-get registry-enabled) ERR_PERMISSION_DENIED)
    (asserts! (is-eq (len identifiers) (len summaries)) ERR_INVALID_IDENTIFIER)
    
    ;; Collect batch fee
    (try! (stx-transfer? total-fee tx-sender (as-contract tx-sender)))
    
    ;; Process batch
    (ok (map register-single-invention identifiers summaries))
  )
)

;; Admin Functions

;; Adjust recording fee (registry steward only)
(define-public (adjust-recording-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender REGISTRY_STEWARD) ERR_PERMISSION_DENIED)
    (asserts! (> new-fee u0) ERR_FEE_MISCONFIGURATION)
    (var-set recording-fee new-fee)
    (ok new-fee)
  )
)

;; Toggle registry operations
(define-public (toggle-registry (enabled bool))
  (begin
    (asserts! (is-eq tx-sender REGISTRY_STEWARD) ERR_PERMISSION_DENIED)
    (var-set registry-enabled enabled)
    (ok enabled)
  )
)

;; Retrieve accumulated fees (registry steward only)
(define-public (retrieve-fees (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender REGISTRY_STEWARD) ERR_PERMISSION_DENIED)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (ok amount)
  )
)

;; Read-only Functions

;; Fetch invention details
(define-read-only (fetch-invention-details (invention-identifier (buff 32)))
  (map-get? invention-records { invention-identifier: invention-identifier })
)

;; Identify invention originator
(define-read-only (identify-originator (invention-identifier (buff 32)))
  (map-get? invention-originator { invention-identifier: invention-identifier })
)

;; Confirm invention recording
(define-read-only (is-invention-recorded (invention-identifier (buff 32)))
  (is-some (map-get? invention-records { invention-identifier: invention-identifier }))
)

;; Count inventor's inventions
(define-read-only (get-inventor-count (inventor principal))
  (default-to u0 (get inventions (map-get? inventor-portfolio { inventor: inventor })))
)

;; Retrieve current recording fee
(define-read-only (get-recording-fee)
  (var-get recording-fee)
)

;; Count total inventions
(define-read-only (get-total-inventions)
  (var-get total-inventions)
)

;; Verify registry status
(define-read-only (is-registry-enabled)
  (var-get registry-enabled)
)

;; Retrieve registry overview
(define-read-only (get-registry-overview)
  {
    steward: REGISTRY_STEWARD,
    total-inventions: (var-get total-inventions),
    current-fee: (var-get recording-fee),
    enabled: (var-get registry-enabled)
  }
)

;; Private Functions

;; Helper for batch registration
(define-private (register-single-invention (invention-identifier (buff 32)) (invention-summary (string-ascii 256)))
  (let
    (
      (ledger-altitude block-height)
      (recorded-moment (unwrap-panic (get-block-info? time ledger-altitude)))
    )
    (if (is-none (map-get? invention-records { invention-identifier: invention-identifier }))
      (begin
        (map-set invention-records
          { invention-identifier: invention-identifier }
          {
            inventor: tx-sender,
            recorded-moment: recorded-moment,
            ledger-altitude: ledger-altitude,
            invention-summary: invention-summary,
            fee-collected: (var-get recording-fee)
          }
        )
        (map-set invention-originator
          { invention-identifier: invention-identifier }
          { originator: tx-sender }
        )
        (map-set inventor-portfolio
          { inventor: tx-sender }
          { inventions: (+ (get-inventor-count tx-sender) u1) }
        )
        (var-set total-inventions (+ (var-get total-inventions) u1))
        { registered: true, identifier: invention-identifier }
      )
      { registered: false, identifier: invention-identifier }
    )
  )
)

;; Validation Functions

;; Validate identifier format
(define-read-only (is-valid-identifier (invention-identifier (buff 32)))
  (and 
    (> (len invention-identifier) u0)
    (is-eq (len invention-identifier) u32)
  )
)

;; Calculate inventor statistics
(define-read-only (calculate-inventor-stats (inventor principal))
  {
    total-inventions: (get-inventor-count inventor),
    total-invested: (* (get-inventor-count inventor) (var-get recording-fee))
  }
)