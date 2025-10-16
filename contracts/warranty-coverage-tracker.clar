;; Warranty Coverage Tracker Contract
;; Tracks product warranties, coverage terms, and warranty transfers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-data (err u102))
(define-constant err-warranty-expired (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-already-exists (err u105))

;; Data Variables
(define-data-var platform-active bool true)
(define-data-var total-warranties uint u0)
(define-data-var total-products uint u0)
(define-data-var next-warranty-id uint u1)

;; Data Maps
;; Product registry with detailed information
(define-map product-registry
  { product-id: (string-ascii 50) }
  {
    manufacturer: principal,
    product-name: (string-ascii 100),
    product-category: (string-ascii 50),
    model-number: (string-ascii 50),
    serial-number: (string-ascii 50),
    manufacture-date: uint,
    registration-date: uint,
    active: bool
  }
)

;; Warranty coverage records
(define-map warranty-records
  { warranty-id: uint }
  {
    product-id: (string-ascii 50),
    owner: principal,
    manufacturer: principal,
    coverage-type: (string-ascii 30),
    warranty-terms: (string-ascii 200),
    start-date: uint,
    end-date: uint,
    coverage-period-months: uint,
    transferable: bool,
    active: bool,
    registration-block: uint
  }
)

;; Warranty terms and conditions
(define-map warranty-terms
  { product-category: (string-ascii 50), manufacturer: principal }
  {
    standard-period: uint,
    extended-available: bool,
    transferable: bool,
    coverage-details: (string-ascii 300),
    exclusions: (string-ascii 200),
    terms-active: bool
  }
)

;; Warranty ownership history
(define-map ownership-history
  { warranty-id: uint, transfer-id: uint }
  {
    previous-owner: principal,
    new-owner: principal,
    transfer-date: uint,
    transfer-reason: (string-ascii 100),
    verified: bool
  }
)

;; Coverage validation and authenticity
(define-map coverage-validation
  { warranty-id: uint }
  {
    validation-hash: (buff 32),
    validator: principal,
    validation-date: uint,
    authenticity-confirmed: bool,
    validation-notes: (string-ascii 150)
  }
)

;; Warranty alerts and notifications
(define-map warranty-alerts
  { owner: principal }
  {
    expiring-soon: (list 10 uint),
    recently-expired: (list 10 uint),
    transfer-pending: (list 10 uint),
    last-updated: uint
  }
)

;; Public Functions

;; Register new product with warranty
(define-public (register-product
    (product-id (string-ascii 50))
    (product-name (string-ascii 100))
    (product-category (string-ascii 50))
    (model-number (string-ascii 50))
    (serial-number (string-ascii 50))
    (manufacture-date uint)
  )
  (begin
    (asserts! (is-none (map-get? product-registry { product-id: product-id })) err-already-exists)
    (asserts! (> (len product-name) u0) err-invalid-data)
    (asserts! (> (len product-category) u0) err-invalid-data)
    
    (map-set product-registry
      { product-id: product-id }
      {
        manufacturer: tx-sender,
        product-name: product-name,
        product-category: product-category,
        model-number: model-number,
        serial-number: serial-number,
        manufacture-date: manufacture-date,
        registration-date: block-height,
        active: true
      }
    )
    
    (var-set total-products (+ (var-get total-products) u1))
    (ok product-id)
  )
)

;; Create warranty coverage for product
(define-public (create-warranty-coverage
    (product-id (string-ascii 50))
    (owner principal)
    (coverage-type (string-ascii 30))
    (warranty-description (string-ascii 200))
    (coverage-period-months uint)
    (transferable bool)
  )
  (let (
    (warranty-id (var-get next-warranty-id))
    (product-data (unwrap! (map-get? product-registry { product-id: product-id }) err-not-found))
    (start-date block-height)
    (end-date (+ block-height (* coverage-period-months u30 u24 u6))) ;; Approximate blocks per month
  )
    (asserts! (is-eq (get manufacturer product-data) tx-sender) err-unauthorized)
    (asserts! (> coverage-period-months u0) err-invalid-data)
    (asserts! (<= coverage-period-months u120) err-invalid-data) ;; Max 10 years
    
    (map-set warranty-records
      { warranty-id: warranty-id }
      {
        product-id: product-id,
        owner: owner,
        manufacturer: tx-sender,
        coverage-type: coverage-type,
        warranty-terms: warranty-description,
        start-date: start-date,
        end-date: end-date,
        coverage-period-months: coverage-period-months,
        transferable: transferable,
        active: true,
        registration-block: block-height
      }
    )
    
    (var-set next-warranty-id (+ warranty-id u1))
    (var-set total-warranties (+ (var-get total-warranties) u1))
    
    (ok warranty-id)
  )
)

;; Transfer warranty to new owner
(define-public (transfer-warranty
    (warranty-id uint)
    (new-owner principal)
    (transfer-reason (string-ascii 100))
  )
  (let (
    (warranty-data (unwrap! (map-get? warranty-records { warranty-id: warranty-id }) err-not-found))
    (current-owner (get owner warranty-data))
  )
    (asserts! (is-eq current-owner tx-sender) err-unauthorized)
    (asserts! (get transferable warranty-data) err-unauthorized)
    (asserts! (get active warranty-data) err-warranty-expired)
    (asserts! (< block-height (get end-date warranty-data)) err-warranty-expired)
    
    ;; Record transfer history
    (map-set ownership-history
      { warranty-id: warranty-id, transfer-id: block-height }
      {
        previous-owner: current-owner,
        new-owner: new-owner,
        transfer-date: block-height,
        transfer-reason: transfer-reason,
        verified: false
      }
    )
    
    ;; Update warranty record
    (map-set warranty-records
      { warranty-id: warranty-id }
      (merge warranty-data { owner: new-owner })
    )
    
    (ok warranty-id)
  )
)

;; Verify warranty transfer
(define-public (verify-transfer
    (warranty-id uint)
    (transfer-id uint)
  )
  (let (
    (transfer-data (unwrap! (map-get? ownership-history { warranty-id: warranty-id, transfer-id: transfer-id }) err-not-found))
    (warranty-data (unwrap! (map-get? warranty-records { warranty-id: warranty-id }) err-not-found))
  )
    (asserts! (is-eq (get manufacturer warranty-data) tx-sender) err-unauthorized)
    
    (map-set ownership-history
      { warranty-id: warranty-id, transfer-id: transfer-id }
      (merge transfer-data { verified: true })
    )
    
    (ok true)
  )
)

;; Set warranty terms for product category
(define-public (set-warranty-terms
    (product-category (string-ascii 50))
    (standard-period uint)
    (extended-available bool)
    (transferable bool)
    (coverage-details (string-ascii 300))
    (exclusions (string-ascii 200))
  )
  (begin
    (asserts! (> standard-period u0) err-invalid-data)
    (asserts! (<= standard-period u120) err-invalid-data)
    
    (map-set warranty-terms
      { product-category: product-category, manufacturer: tx-sender }
      {
        standard-period: standard-period,
        extended-available: extended-available,
        transferable: transferable,
        coverage-details: coverage-details,
        exclusions: exclusions,
        terms-active: true
      }
    )
    
    (ok true)
  )
)

;; Validate warranty authenticity
(define-public (validate-warranty
    (warranty-id uint)
    (validation-hash (buff 32))
    (validation-notes (string-ascii 150))
  )
  (let (
    (warranty-data (unwrap! (map-get? warranty-records { warranty-id: warranty-id }) err-not-found))
  )
    (asserts! (is-eq (get manufacturer warranty-data) tx-sender) err-unauthorized)
    
    (map-set coverage-validation
      { warranty-id: warranty-id }
      {
        validation-hash: validation-hash,
        validator: tx-sender,
        validation-date: block-height,
        authenticity-confirmed: true,
        validation-notes: validation-notes
      }
    )
    
    (ok true)
  )
)

;; Update warranty alerts
(define-public (update-warranty-alerts
    (owner principal)
    (expiring-soon (list 10 uint))
    (recently-expired (list 10 uint))
    (transfer-pending (list 10 uint))
  )
  (begin
    (asserts! (is-eq contract-owner tx-sender) err-owner-only)
    
    (map-set warranty-alerts
      { owner: owner }
      {
        expiring-soon: expiring-soon,
        recently-expired: recently-expired,
        transfer-pending: transfer-pending,
        last-updated: block-height
      }
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get product information
(define-read-only (get-product-info (product-id (string-ascii 50)))
  (map-get? product-registry { product-id: product-id })
)

;; Get warranty record
(define-read-only (get-warranty-record (warranty-id uint))
  (map-get? warranty-records { warranty-id: warranty-id })
)

;; Check if warranty is active and valid
(define-read-only (is-warranty-valid (warranty-id uint))
  (match (map-get? warranty-records { warranty-id: warranty-id })
    warranty-data
    (and (get active warranty-data)
         (< block-height (get end-date warranty-data)))
    false
  )
)

;; Get warranty terms for category
(define-read-only (get-warranty-terms (product-category (string-ascii 50)) (manufacturer principal))
  (map-get? warranty-terms { product-category: product-category, manufacturer: manufacturer })
)

;; Get ownership history
(define-read-only (get-ownership-history (warranty-id uint) (transfer-id uint))
  (map-get? ownership-history { warranty-id: warranty-id, transfer-id: transfer-id })
)

;; Get coverage validation
(define-read-only (get-coverage-validation (warranty-id uint))
  (map-get? coverage-validation { warranty-id: warranty-id })
)

;; Check warranty coverage remaining
(define-read-only (get-coverage-remaining (warranty-id uint))
  (match (map-get? warranty-records { warranty-id: warranty-id })
    warranty-data
    (if (< block-height (get end-date warranty-data))
        (some (- (get end-date warranty-data) block-height))
        none)
    none
  )
)

;; Get warranties by owner
(define-read-only (get-warranty-alerts (owner principal))
  (map-get? warranty-alerts { owner: owner })
)

;; Check if warranty is transferable
(define-read-only (is-warranty-transferable (warranty-id uint))
  (match (map-get? warranty-records { warranty-id: warranty-id })
    warranty-data (get transferable warranty-data)
    false
  )
)

;; Verify warranty authenticity
(define-read-only (is-warranty-authentic (warranty-id uint))
  (match (map-get? coverage-validation { warranty-id: warranty-id })
    validation-data (get authenticity-confirmed validation-data)
    false
  )
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-warranties: (var-get total-warranties),
    total-products: (var-get total-products),
    next-warranty-id: (var-get next-warranty-id),
    platform-active: (var-get platform-active)
  }
)


;; title: warranty-coverage-tracker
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

