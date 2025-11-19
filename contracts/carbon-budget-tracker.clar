;; Carbon Budget Tracker Smart Contract
;; A decentralized system for tracking personal carbon emissions and trading allowances

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-registered (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-insufficient-allowance (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-listing-not-found (err u105))
(define-constant err-insufficient-payment (err u106))
(define-constant err-cannot-buy-own-listing (err u107))
(define-constant err-listing-expired (err u108))
(define-constant err-invalid-category (err u109))
(define-constant err-transfer-failed (err u110))

;; Annual carbon allowance per user (10,000 kg CO2e)
(define-constant default-annual-allowance u10000000)

;; Emission categories
(define-constant category-transportation u1)
(define-constant category-energy u2)
(define-constant category-food u3)
(define-constant category-other u4)

;; Data Variables
(define-data-var next-listing-id uint u1)
(define-data-var total-users uint u0)
(define-data-var total-emissions uint u0)
(define-data-var total-trades uint u0)

;; Data Maps

;; User carbon account information
(define-map user-accounts
  principal
  {
    total-allowance: uint,
    used-emissions: uint,
    available-allowance: uint,
    registration-block: uint,
    last-renewal-block: uint,
    total-purchased: uint,
    total-sold: uint,
    is-active: bool
  }
)

;; Emission records for tracking history
(define-map emission-records
  { user: principal, record-id: uint }
  {
    amount: uint,
    category: uint,
    description: (string-ascii 256),
    timestamp: uint,
    block-height: uint
  }
)

;; Counter for emission records per user
(define-map user-emission-count
  principal
  uint
)

;; Allowance marketplace listings
(define-map allowance-listings
  uint
  {
    seller: principal,
    amount: uint,
    price-per-unit: uint,
    total-price: uint,
    created-at: uint,
    expires-at: uint,
    is-active: bool
  }
)

;; Trade history
(define-map trade-records
  uint
  {
    listing-id: uint,
    seller: principal,
    buyer: principal,
    amount: uint,
    price-paid: uint,
    timestamp: uint
  }
)

;; User statistics
(define-map user-stats
  principal
  {
    total-emission-records: uint,
    average-daily-emissions: uint,
    highest-single-emission: uint,
    total-trades-completed: uint
  }
)

;; Read-only functions

(define-read-only (get-user-account (user principal))
  (ok (map-get? user-accounts user))
)

(define-read-only (get-available-allowance (user principal))
  (let (
    (account (unwrap! (map-get? user-accounts user) err-not-registered))
  )
    (ok (get available-allowance account))
  )
)

(define-read-only (get-emission-record (user principal) (record-id uint))
  (ok (map-get? emission-records { user: user, record-id: record-id }))
)

(define-read-only (get-user-emission-count (user principal))
  (ok (default-to u0 (map-get? user-emission-count user)))
)

(define-read-only (get-listing (listing-id uint))
  (ok (map-get? allowance-listings listing-id))
)

(define-read-only (get-trade-record (trade-id uint))
  (ok (map-get? trade-records trade-id))
)

(define-read-only (get-user-stats (user principal))
  (ok (map-get? user-stats user))
)

(define-read-only (get-contract-stats)
  (ok {
    total-users: (var-get total-users),
    total-emissions: (var-get total-emissions),
    total-trades: (var-get total-trades),
    next-listing-id: (var-get next-listing-id)
  })
)

(define-read-only (is-user-registered (user principal))
  (ok (is-some (map-get? user-accounts user)))
)

(define-read-only (calculate-remaining-allowance (user principal))
  (let (
    (account (unwrap! (map-get? user-accounts user) err-not-registered))
    (total (get total-allowance account))
    (used (get used-emissions account))
  )
    (ok (if (>= total used) (- total used) u0))
  )
)

(define-read-only (get-listing-details-with-seller-info (listing-id uint))
  (let (
    (listing (unwrap! (map-get? allowance-listings listing-id) err-listing-not-found))
    (seller-account (unwrap! (map-get? user-accounts (get seller listing)) err-not-registered))
  )
    (ok {
      listing: listing,
      seller-total-sold: (get total-sold seller-account)
    })
  )
)

;; Private functions

(define-private (validate-category (category uint))
  (or 
    (is-eq category category-transportation)
    (or
      (is-eq category category-energy)
      (or
        (is-eq category category-food)
        (is-eq category category-other)
      )
    )
  )
)

(define-private (update-user-stats-on-emission (user principal) (amount uint))
  (let (
    (current-stats (default-to 
      { total-emission-records: u0, average-daily-emissions: u0, 
        highest-single-emission: u0, total-trades-completed: u0 }
      (map-get? user-stats user)
    ))
    (new-record-count (+ (get total-emission-records current-stats) u1))
    (new-highest (if (> amount (get highest-single-emission current-stats)) 
                     amount 
                     (get highest-single-emission current-stats)))
  )
    (map-set user-stats user {
      total-emission-records: new-record-count,
      average-daily-emissions: (get average-daily-emissions current-stats),
      highest-single-emission: new-highest,
      total-trades-completed: (get total-trades-completed current-stats)
    })
  )
)

;; Public functions

(define-public (register-user)
  (let (
    (caller tx-sender)
  )
    (asserts! (is-none (map-get? user-accounts caller)) err-already-registered)
    
    (map-set user-accounts caller {
      total-allowance: default-annual-allowance,
      used-emissions: u0,
      available-allowance: default-annual-allowance,
      registration-block: stacks-block-height,
      last-renewal-block: stacks-block-height,
      total-purchased: u0,
      total-sold: u0,
      is-active: true
    })
    
    (map-set user-emission-count caller u0)
    
    (map-set user-stats caller {
      total-emission-records: u0,
      average-daily-emissions: u0,
      highest-single-emission: u0,
      total-trades-completed: u0
    })
    
    (var-set total-users (+ (var-get total-users) u1))
    (ok true)
  )
)

(define-public (record-emission (amount uint) (category uint) (description (string-ascii 256)))
  (let (
    (caller tx-sender)
    (account (unwrap! (map-get? user-accounts caller) err-not-registered))
    (current-count (default-to u0 (map-get? user-emission-count caller)))
    (new-count (+ current-count u1))
    (new-used (+ (get used-emissions account) amount))
    (new-available (if (>= (get available-allowance account) amount)
                      (- (get available-allowance account) amount)
                      u0))
  )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (validate-category category) err-invalid-category)
    (asserts! (>= (get available-allowance account) amount) err-insufficient-allowance)
    
    (map-set emission-records
      { user: caller, record-id: new-count }
      {
        amount: amount,
        category: category,
        description: description,
        timestamp: burn-block-height,
        block-height: stacks-block-height
      }
    )
    
    (map-set user-emission-count caller new-count)
    
    (map-set user-accounts caller
      (merge account {
        used-emissions: new-used,
        available-allowance: new-available
      })
    )
    
    (update-user-stats-on-emission caller amount)
    (var-set total-emissions (+ (var-get total-emissions) amount))
    
    (ok new-count)
  )
)

(define-public (create-listing (amount uint) (price-per-unit uint) (expiry-blocks uint))
  (let (
    (caller tx-sender)
    (account (unwrap! (map-get? user-accounts caller) err-not-registered))
    (listing-id (var-get next-listing-id))
    (total-price (* amount price-per-unit))
  )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> price-per-unit u0) err-invalid-amount)
    (asserts! (>= (get available-allowance account) amount) err-insufficient-allowance)
    
    ;; Lock the allowance by reducing available amount
    (map-set user-accounts caller
      (merge account {
        available-allowance: (- (get available-allowance account) amount)
      })
    )
    
    (map-set allowance-listings listing-id {
      seller: caller,
      amount: amount,
      price-per-unit: price-per-unit,
      total-price: total-price,
      created-at: stacks-block-height,
      expires-at: (+ stacks-block-height expiry-blocks),
      is-active: true
    })
    
    (var-set next-listing-id (+ listing-id u1))
    (ok listing-id)
  )
)

(define-public (cancel-listing (listing-id uint))
  (let (
    (caller tx-sender)
    (listing (unwrap! (map-get? allowance-listings listing-id) err-listing-not-found))
    (seller-account (unwrap! (map-get? user-accounts caller) err-not-registered))
  )
    (asserts! (is-eq caller (get seller listing)) err-owner-only)
    (asserts! (get is-active listing) err-listing-not-found)
    
    ;; Return allowance to seller
    (map-set user-accounts caller
      (merge seller-account {
        available-allowance: (+ (get available-allowance seller-account) (get amount listing))
      })
    )
    
    ;; Deactivate listing
    (map-set allowance-listings listing-id
      (merge listing { is-active: false })
    )
    
    (ok true)
  )
)

(define-public (purchase-allowance (listing-id uint))
  (let (
    (caller tx-sender)
    (listing (unwrap! (map-get? allowance-listings listing-id) err-listing-not-found))
    (buyer-account (unwrap! (map-get? user-accounts caller) err-not-registered))
    (seller-account (unwrap! (map-get? user-accounts (get seller listing)) err-not-registered))
    (trade-id (var-get total-trades))
  )
    (asserts! (get is-active listing) err-listing-not-found)
    (asserts! (not (is-eq caller (get seller listing))) err-cannot-buy-own-listing)
    (asserts! (< stacks-block-height (get expires-at listing)) err-listing-expired)
    
    ;; Transfer payment (in real implementation, would use STX transfer)
    ;; For this version, we'll just update the records
    
    ;; Update buyer account
    (map-set user-accounts caller
      (merge buyer-account {
        available-allowance: (+ (get available-allowance buyer-account) (get amount listing)),
        total-allowance: (+ (get total-allowance buyer-account) (get amount listing)),
        total-purchased: (+ (get total-purchased buyer-account) (get amount listing))
      })
    )
    
    ;; Update seller account
    (map-set user-accounts (get seller listing)
      (merge seller-account {
        total-sold: (+ (get total-sold seller-account) (get amount listing))
      })
    )
    
    ;; Deactivate listing
    (map-set allowance-listings listing-id
      (merge listing { is-active: false })
    )
    
    ;; Record trade
    (map-set trade-records trade-id {
      listing-id: listing-id,
      seller: (get seller listing),
      buyer: caller,
      amount: (get amount listing),
      price-paid: (get total-price listing),
      timestamp: stacks-block-height
    })
    
    ;; Update stats
    (var-set total-trades (+ trade-id u1))
    
    (ok trade-id)
  )
)

(define-public (renew-annual-allowance)
  (let (
    (caller tx-sender)
    (account (unwrap! (map-get? user-accounts caller) err-not-registered))
    (blocks-per-year u52560) ;; Approximate blocks in a year
    (blocks-since-renewal (- stacks-block-height (get last-renewal-block account)))
  )
    ;; Check if at least a year has passed
    (asserts! (>= blocks-since-renewal blocks-per-year) err-invalid-amount)
    
    (map-set user-accounts caller
      (merge account {
        total-allowance: (+ (get total-allowance account) default-annual-allowance),
        available-allowance: (+ (get available-allowance account) default-annual-allowance),
        last-renewal-block: stacks-block-height
      })
    )
    
    (ok true)
  )
)

(define-public (transfer-allowance (recipient principal) (amount uint))
  (let (
    (caller tx-sender)
    (sender-account (unwrap! (map-get? user-accounts caller) err-not-registered))
    (recipient-account (unwrap! (map-get? user-accounts recipient) err-not-registered))
  )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= (get available-allowance sender-account) amount) err-insufficient-allowance)
    
    (map-set user-accounts caller
      (merge sender-account {
        available-allowance: (- (get available-allowance sender-account) amount),
        total-allowance: (- (get total-allowance sender-account) amount)
      })
    )
    
    (map-set user-accounts recipient
      (merge recipient-account {
        available-allowance: (+ (get available-allowance recipient-account) amount),
        total-allowance: (+ (get total-allowance recipient-account) amount)
      })
    )
    
    (ok true)
  )
)

(define-public (update-user-status (active bool))
  (let (
    (caller tx-sender)
    (account (unwrap! (map-get? user-accounts caller) err-not-registered))
  )
    (map-set user-accounts caller
      (merge account { is-active: active })
    )
    (ok true)
  )
)

;; title: carbon-budget-tracker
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

