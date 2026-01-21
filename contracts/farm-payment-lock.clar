;; farm-payment-lock
;; Escrows buyer funds and distributes guaranteed minimum prices to farmers upon harvest verification.

;; ============================================
;; CONSTANTS
;; ============================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ORDER-NOT-FOUND (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-ORDER-ALREADY-EXISTS (err u103))
(define-constant ERR-ORDER-NOT-PENDING (err u104))
(define-constant ERR-ORDER-NOT-VERIFIED (err u105))
(define-constant ERR-INSUFFICIENT-FUNDS (err u106))
(define-constant ERR-TRANSFER-FAILED (err u107))
(define-constant ERR-INVALID-FARMER (err u108))
(define-constant ERR-ORDER-EXPIRED (err u109))
(define-constant ERR-INVALID-QUANTITY (err u110))

;; Order status constants
(define-constant STATUS-PENDING u1)
(define-constant STATUS-FUNDED u2)
(define-constant STATUS-VERIFIED u3)
(define-constant STATUS-COMPLETED u4)
(define-constant STATUS-CANCELLED u5)
(define-constant STATUS-REFUNDED u6)

;; Platform fee (2%)
(define-constant PLATFORM-FEE-PERCENT u2)

;; ============================================
;; DATA VARIABLES
;; ============================================

(define-data-var order-counter uint u0)
(define-data-var total-escrowed uint u0)
(define-data-var platform-balance uint u0)
(define-data-var min-order-amount uint u1000000) ;; 1 STX minimum

;; ============================================
;; DATA MAPS
;; ============================================

;; Order storage
(define-map orders
    { order-id: uint }
    {
        buyer: principal,
        farmer: principal,
        crop-type: (string-ascii 50),
        quantity: uint,
        price-per-unit: uint,
        total-amount: uint,
        min-guaranteed-price: uint,
        status: uint,
        created-at: uint,
        expires-at: uint,
        verified: bool
    }
)

;; Farmer profiles
(define-map farmers
    { farmer: principal }
    {
        name: (string-ascii 100),
        total-orders: uint,
        total-earned: uint,
        rating: uint,
        is-verified: bool
    }
)

;; Buyer order tracking
(define-map buyer-orders
    { buyer: principal }
    { order-count: uint, total-spent: uint }
)

;; Escrow balances per order
(define-map escrow-balances
    { order-id: uint }
    { amount: uint, released: bool }
)

;; ============================================
;; PRIVATE FUNCTIONS
;; ============================================

(define-private (calculate-platform-fee (amount uint))
    (/ (* amount PLATFORM-FEE-PERCENT) u100)
)

(define-private (calculate-farmer-payment (amount uint))
    (- amount (calculate-platform-fee amount))
)

(define-private (is-order-owner (order-id uint) (caller principal))
    (match (map-get? orders { order-id: order-id })
        order (is-eq (get buyer order) caller)
        false
    )
)

(define-private (is-order-farmer (order-id uint) (caller principal))
    (match (map-get? orders { order-id: order-id })
        order (is-eq (get farmer order) caller)
        false
    )
)

(define-private (get-next-order-id)
    (let ((current-id (var-get order-counter)))
        (var-set order-counter (+ current-id u1))
        (+ current-id u1)
    )
)

;; ============================================
;; PUBLIC FUNCTIONS
;; ============================================

;; Register as a farmer
(define-public (register-farmer (name (string-ascii 100)))
    (begin
        (asserts! (> (len name) u0) ERR-INVALID-FARMER)
        (map-set farmers
            { farmer: tx-sender }
            {
                name: name,
                total-orders: u0,
                total-earned: u0,
                rating: u0,
                is-verified: false
            }
        )
        (ok true)
    )
)

;; Create a new order
(define-public (create-order 
    (farmer principal)
    (crop-type (string-ascii 50))
    (quantity uint)
    (price-per-unit uint)
    (min-guaranteed-price uint)
    (duration-blocks uint))
    (let (
        (order-id (get-next-order-id))
        (total-amount (* quantity price-per-unit))
        (expires-at (+ stacks-block-height duration-blocks))
    )
        (asserts! (> quantity u0) ERR-INVALID-QUANTITY)
        (asserts! (>= total-amount (var-get min-order-amount)) ERR-INVALID-AMOUNT)
        (asserts! (is-some (map-get? farmers { farmer: farmer })) ERR-INVALID-FARMER)
        
        (map-set orders
            { order-id: order-id }
            {
                buyer: tx-sender,
                farmer: farmer,
                crop-type: crop-type,
                quantity: quantity,
                price-per-unit: price-per-unit,
                total-amount: total-amount,
                min-guaranteed-price: min-guaranteed-price,
                status: STATUS-PENDING,
                created-at: stacks-block-height,
                expires-at: expires-at,
                verified: false
            }
        )
        
        (map-set escrow-balances
            { order-id: order-id }
            { amount: u0, released: false }
        )
        
        (ok order-id)
    )
)

;; Fund an order (buyer deposits funds)
(define-public (fund-order (order-id uint))
    (let (
        (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
        (total-amount (get total-amount order))
    )
        (asserts! (is-eq (get buyer order) tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status order) STATUS-PENDING) ERR-ORDER-NOT-PENDING)
        
        ;; Transfer funds to contract
        (try! (stx-transfer? total-amount tx-sender (as-contract tx-sender)))
        
        ;; Update order status
        (map-set orders
            { order-id: order-id }
            (merge order { status: STATUS-FUNDED })
        )
        
        ;; Update escrow balance
        (map-set escrow-balances
            { order-id: order-id }
            { amount: total-amount, released: false }
        )
        
        ;; Update totals
        (var-set total-escrowed (+ (var-get total-escrowed) total-amount))
        
        (ok true)
    )
)

;; Mark order as verified (called after harvest-verifier confirms)
(define-public (mark-verified (order-id uint))
    (let (
        (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
    )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status order) STATUS-FUNDED) ERR-ORDER-NOT-PENDING)
        
        (map-set orders
            { order-id: order-id }
            (merge order { status: STATUS-VERIFIED, verified: true })
        )
        
        (ok true)
    )
)

;; Farmer claims payment after verification
(define-public (claim-payment (order-id uint))
    (let (
        (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
        (escrow (unwrap! (map-get? escrow-balances { order-id: order-id }) ERR-ORDER-NOT-FOUND))
        (farmer-address (get farmer order))
        (escrow-amount (get amount escrow))
        (platform-fee (calculate-platform-fee escrow-amount))
        (farmer-payment (calculate-farmer-payment escrow-amount))
    )
        (asserts! (is-eq tx-sender farmer-address) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status order) STATUS-VERIFIED) ERR-ORDER-NOT-VERIFIED)
        (asserts! (not (get released escrow)) ERR-ORDER-NOT-PENDING)
        
        ;; Transfer payment to farmer
        (try! (as-contract (stx-transfer? farmer-payment tx-sender farmer-address)))
        
        ;; Update platform balance
        (var-set platform-balance (+ (var-get platform-balance) platform-fee))
        
        ;; Update escrow
        (map-set escrow-balances
            { order-id: order-id }
            { amount: u0, released: true }
        )
        
        ;; Update order status
        (map-set orders
            { order-id: order-id }
            (merge order { status: STATUS-COMPLETED })
        )
        
        ;; Update farmer stats
        (match (map-get? farmers { farmer: farmer-address })
            farmer-data
            (map-set farmers
                { farmer: farmer-address }
                (merge farmer-data {
                    total-orders: (+ (get total-orders farmer-data) u1),
                    total-earned: (+ (get total-earned farmer-data) farmer-payment)
                })
            )
            false
        )
        
        ;; Update totals
        (var-set total-escrowed (- (var-get total-escrowed) escrow-amount))
        
        (ok farmer-payment)
    )
)

;; Buyer requests refund (only if order expired and not verified)
(define-public (request-refund (order-id uint))
    (let (
        (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
        (escrow (unwrap! (map-get? escrow-balances { order-id: order-id }) ERR-ORDER-NOT-FOUND))
        (buyer-address (get buyer order))
        (escrow-amount (get amount escrow))
    )
        (asserts! (is-eq tx-sender buyer-address) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status order) STATUS-FUNDED) ERR-ORDER-NOT-PENDING)
        (asserts! (> stacks-block-height (get expires-at order)) ERR-ORDER-NOT-PENDING)
        (asserts! (not (get verified order)) ERR-ORDER-NOT-PENDING)
        
        ;; Transfer refund to buyer
        (try! (as-contract (stx-transfer? escrow-amount tx-sender buyer-address)))
        
        ;; Update escrow
        (map-set escrow-balances
            { order-id: order-id }
            { amount: u0, released: true }
        )
        
        ;; Update order status
        (map-set orders
            { order-id: order-id }
            (merge order { status: STATUS-REFUNDED })
        )
        
        ;; Update totals
        (var-set total-escrowed (- (var-get total-escrowed) escrow-amount))
        
        (ok escrow-amount)
    )
)

;; Cancel order (only if pending, not funded)
(define-public (cancel-order (order-id uint))
    (let (
        (order (unwrap! (map-get? orders { order-id: order-id }) ERR-ORDER-NOT-FOUND))
    )
        (asserts! (is-eq (get buyer order) tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status order) STATUS-PENDING) ERR-ORDER-NOT-PENDING)
        
        (map-set orders
            { order-id: order-id }
            (merge order { status: STATUS-CANCELLED })
        )
        
        (ok true)
    )
)

;; Admin: Update minimum order amount
(define-public (set-min-order-amount (new-amount uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (> new-amount u0) ERR-INVALID-AMOUNT)
        (var-set min-order-amount new-amount)
        (ok true)
    )
)

;; Admin: Withdraw platform fees
(define-public (withdraw-platform-fees (amount uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (<= amount (var-get platform-balance)) ERR-INSUFFICIENT-FUNDS)
        (try! (as-contract (stx-transfer? amount tx-sender CONTRACT-OWNER)))
        (var-set platform-balance (- (var-get platform-balance) amount))
        (ok amount)
    )
)

;; ============================================
;; READ-ONLY FUNCTIONS
;; ============================================

(define-read-only (get-order (order-id uint))
    (map-get? orders { order-id: order-id })
)

(define-read-only (get-farmer (farmer principal))
    (map-get? farmers { farmer: farmer })
)

(define-read-only (get-escrow-balance (order-id uint))
    (map-get? escrow-balances { order-id: order-id })
)

(define-read-only (get-order-count)
    (var-get order-counter)
)

(define-read-only (get-total-escrowed)
    (var-get total-escrowed)
)

(define-read-only (get-platform-balance)
    (var-get platform-balance)
)

(define-read-only (get-min-order-amount)
    (var-get min-order-amount)
)

(define-read-only (is-order-expired (order-id uint))
    (match (map-get? orders { order-id: order-id })
        order (> stacks-block-height (get expires-at order))
        false
    )
)

(define-read-only (get-order-status (order-id uint))
    (match (map-get? orders { order-id: order-id })
        order (ok (get status order))
        ERR-ORDER-NOT-FOUND
    )
)
