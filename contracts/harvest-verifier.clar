;; harvest-verifier
;; Confirms crop quality, quantity, and organic certification before releasing escrowed payments to farmers.

;; ============================================
;; CONSTANTS
;; ============================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-HARVEST-NOT-FOUND (err u201))
(define-constant ERR-ALREADY-VERIFIED (err u202))
(define-constant ERR-INVALID-GRADE (err u203))
(define-constant ERR-INVALID-QUANTITY (err u204))
(define-constant ERR-VERIFIER-NOT-FOUND (err u205))
(define-constant ERR-NOT-REGISTERED (err u206))
(define-constant ERR-ALREADY-REGISTERED (err u207))
(define-constant ERR-DISPUTE-EXISTS (err u208))
(define-constant ERR-NO-DISPUTE (err u209))
(define-constant ERR-INSUFFICIENT-STAKE (err u210))
(define-constant ERR-HARVEST-EXISTS (err u211))

;; Quality grades
(define-constant GRADE-A u1)
(define-constant GRADE-B u2)
(define-constant GRADE-C u3)
(define-constant GRADE-REJECTED u4)

;; Verification status
(define-constant STATUS-PENDING u1)
(define-constant STATUS-VERIFIED u2)
(define-constant STATUS-DISPUTED u3)
(define-constant STATUS-RESOLVED u4)

;; Minimum stake for verifiers (10 STX)
(define-constant MIN-VERIFIER-STAKE u10000000)

;; ============================================
;; DATA VARIABLES
;; ============================================

(define-data-var harvest-counter uint u0)
(define-data-var total-verifications uint u0)
(define-data-var total-disputes uint u0)
(define-data-var verification-fee uint u500000) ;; 0.5 STX

;; ============================================
;; DATA MAPS
;; ============================================

;; Harvest records
(define-map harvests
    { harvest-id: uint }
    {
        order-id: uint,
        farmer: principal,
        crop-type: (string-ascii 50),
        expected-quantity: uint,
        actual-quantity: uint,
        quality-grade: uint,
        is-organic: bool,
        verification-status: uint,
        verifier: (optional principal),
        created-at: uint,
        verified-at: uint,
        notes: (string-ascii 200)
    }
)

;; Verifier profiles
(define-map verifiers
    { verifier: principal }
    {
        name: (string-ascii 100),
        stake-amount: uint,
        total-verifications: uint,
        successful-verifications: uint,
        disputed-verifications: uint,
        reputation-score: uint,
        is-active: bool,
        registered-at: uint
    }
)

;; Organic certifications
(define-map organic-certifications
    { farmer: principal, crop-type: (string-ascii 50) }
    {
        certification-id: (string-ascii 50),
        issued-at: uint,
        expires-at: uint,
        issuing-authority: (string-ascii 100),
        is-valid: bool
    }
)

;; Disputes
(define-map disputes
    { harvest-id: uint }
    {
        disputer: principal,
        reason: (string-ascii 200),
        created-at: uint,
        resolved: bool,
        resolution: (string-ascii 200)
    }
)

;; Farmer harvest tracking
(define-map farmer-harvests
    { farmer: principal }
    { harvest-count: uint, verified-count: uint }
)

;; ============================================
;; PRIVATE FUNCTIONS
;; ============================================

(define-private (get-next-harvest-id)
    (let ((current-id (var-get harvest-counter)))
        (var-set harvest-counter (+ current-id u1))
        (+ current-id u1)
    )
)

(define-private (is-valid-grade (grade uint))
    (or (is-eq grade GRADE-A)
        (or (is-eq grade GRADE-B)
            (or (is-eq grade GRADE-C)
                (is-eq grade GRADE-REJECTED))))
)

(define-private (calculate-reputation-change (was-disputed bool) (current-score uint))
    (if was-disputed
        (if (> current-score u10)
            (- current-score u10)
            u0
        )
        (+ current-score u5)
    )
)

(define-private (is-registered-verifier (verifier principal))
    (match (map-get? verifiers { verifier: verifier })
        v (get is-active v)
        false
    )
)

;; ============================================
;; PUBLIC FUNCTIONS
;; ============================================

;; Register as a verifier with stake
(define-public (register-verifier (name (string-ascii 100)))
    (let (
        (existing (map-get? verifiers { verifier: tx-sender }))
    )
        (asserts! (is-none existing) ERR-ALREADY-REGISTERED)
        (asserts! (> (len name) u0) ERR-NOT-AUTHORIZED)
        
        ;; Transfer stake
        (try! (stx-transfer? MIN-VERIFIER-STAKE tx-sender (as-contract tx-sender)))
        
        (map-set verifiers
            { verifier: tx-sender }
            {
                name: name,
                stake-amount: MIN-VERIFIER-STAKE,
                total-verifications: u0,
                successful-verifications: u0,
                disputed-verifications: u0,
                reputation-score: u50,
                is-active: true,
                registered-at: stacks-block-height
            }
        )
        
        (ok true)
    )
)

;; Deactivate verifier and return stake
(define-public (deactivate-verifier)
    (let (
        (verifier-data (unwrap! (map-get? verifiers { verifier: tx-sender }) ERR-VERIFIER-NOT-FOUND))
        (stake (get stake-amount verifier-data))
    )
        (asserts! (get is-active verifier-data) ERR-NOT-AUTHORIZED)
        
        ;; Return stake
        (try! (as-contract (stx-transfer? stake tx-sender tx-sender)))
        
        (map-set verifiers
            { verifier: tx-sender }
            (merge verifier-data { is-active: false, stake-amount: u0 })
        )
        
        (ok true)
    )
)

;; Submit harvest for verification
(define-public (submit-harvest
    (order-id uint)
    (crop-type (string-ascii 50))
    (expected-quantity uint)
    (notes (string-ascii 200)))
    (let (
        (harvest-id (get-next-harvest-id))
    )
        (asserts! (> expected-quantity u0) ERR-INVALID-QUANTITY)
        
        (map-set harvests
            { harvest-id: harvest-id }
            {
                order-id: order-id,
                farmer: tx-sender,
                crop-type: crop-type,
                expected-quantity: expected-quantity,
                actual-quantity: u0,
                quality-grade: u0,
                is-organic: false,
                verification-status: STATUS-PENDING,
                verifier: none,
                created-at: stacks-block-height,
                verified-at: u0,
                notes: notes
            }
        )
        
        ;; Update farmer tracking
        (match (map-get? farmer-harvests { farmer: tx-sender })
            farmer-data
            (map-set farmer-harvests
                { farmer: tx-sender }
                (merge farmer-data { harvest-count: (+ (get harvest-count farmer-data) u1) })
            )
            (map-set farmer-harvests
                { farmer: tx-sender }
                { harvest-count: u1, verified-count: u0 }
            )
        )
        
        (ok harvest-id)
    )
)

;; Register organic certification for a farmer
(define-public (register-organic-certification
    (farmer principal)
    (crop-type (string-ascii 50))
    (certification-id (string-ascii 50))
    (validity-blocks uint)
    (issuing-authority (string-ascii 100)))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        (map-set organic-certifications
            { farmer: farmer, crop-type: crop-type }
            {
                certification-id: certification-id,
                issued-at: stacks-block-height,
                expires-at: (+ stacks-block-height validity-blocks),
                issuing-authority: issuing-authority,
                is-valid: true
            }
        )
        
        (ok true)
    )
)

;; Verify a harvest (verifier only)
(define-public (verify-harvest
    (harvest-id uint)
    (actual-quantity uint)
    (quality-grade uint)
    (is-organic bool))
    (let (
        (harvest (unwrap! (map-get? harvests { harvest-id: harvest-id }) ERR-HARVEST-NOT-FOUND))
        (verifier-data (unwrap! (map-get? verifiers { verifier: tx-sender }) ERR-VERIFIER-NOT-FOUND))
        (farmer-address (get farmer harvest))
    )
        (asserts! (get is-active verifier-data) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get verification-status harvest) STATUS-PENDING) ERR-ALREADY-VERIFIED)
        (asserts! (is-valid-grade quality-grade) ERR-INVALID-GRADE)
        (asserts! (> actual-quantity u0) ERR-INVALID-QUANTITY)
        
        ;; Check organic certification if claimed
        (if is-organic
            (match (map-get? organic-certifications { farmer: farmer-address, crop-type: (get crop-type harvest) })
                cert (asserts! (and (get is-valid cert) (< stacks-block-height (get expires-at cert))) ERR-NOT-AUTHORIZED)
                (asserts! false ERR-NOT-AUTHORIZED)
            )
            true
        )
        
        ;; Update harvest record
        (map-set harvests
            { harvest-id: harvest-id }
            (merge harvest {
                actual-quantity: actual-quantity,
                quality-grade: quality-grade,
                is-organic: is-organic,
                verification-status: STATUS-VERIFIED,
                verifier: (some tx-sender),
                verified-at: stacks-block-height
            })
        )
        
        ;; Update verifier stats
        (map-set verifiers
            { verifier: tx-sender }
            (merge verifier-data {
                total-verifications: (+ (get total-verifications verifier-data) u1),
                successful-verifications: (+ (get successful-verifications verifier-data) u1)
            })
        )
        
        ;; Update farmer tracking
        (match (map-get? farmer-harvests { farmer: farmer-address })
            farmer-data
            (map-set farmer-harvests
                { farmer: farmer-address }
                (merge farmer-data { verified-count: (+ (get verified-count farmer-data) u1) })
            )
            false
        )
        
        ;; Update global counter
        (var-set total-verifications (+ (var-get total-verifications) u1))
        
        (ok true)
    )
)

;; Raise a dispute on verification
(define-public (raise-dispute (harvest-id uint) (reason (string-ascii 200)))
    (let (
        (harvest (unwrap! (map-get? harvests { harvest-id: harvest-id }) ERR-HARVEST-NOT-FOUND))
    )
        (asserts! (is-eq (get farmer harvest) tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get verification-status harvest) STATUS-VERIFIED) ERR-NOT-AUTHORIZED)
        (asserts! (is-none (map-get? disputes { harvest-id: harvest-id })) ERR-DISPUTE-EXISTS)
        
        (map-set disputes
            { harvest-id: harvest-id }
            {
                disputer: tx-sender,
                reason: reason,
                created-at: stacks-block-height,
                resolved: false,
                resolution: ""
            }
        )
        
        ;; Update harvest status
        (map-set harvests
            { harvest-id: harvest-id }
            (merge harvest { verification-status: STATUS-DISPUTED })
        )
        
        ;; Update verifier disputed count
        (match (get verifier harvest)
            verifier-principal
            (match (map-get? verifiers { verifier: verifier-principal })
                v-data
                (map-set verifiers
                    { verifier: verifier-principal }
                    (merge v-data {
                        disputed-verifications: (+ (get disputed-verifications v-data) u1),
                        reputation-score: (calculate-reputation-change true (get reputation-score v-data))
                    })
                )
                false
            )
            false
        )
        
        (var-set total-disputes (+ (var-get total-disputes) u1))
        
        (ok true)
    )
)

;; Resolve a dispute (admin only)
(define-public (resolve-dispute (harvest-id uint) (resolution (string-ascii 200)) (in-favor-of-farmer bool))
    (let (
        (harvest (unwrap! (map-get? harvests { harvest-id: harvest-id }) ERR-HARVEST-NOT-FOUND))
        (dispute (unwrap! (map-get? disputes { harvest-id: harvest-id }) ERR-NO-DISPUTE))
    )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (not (get resolved dispute)) ERR-NOT-AUTHORIZED)
        
        ;; Update dispute
        (map-set disputes
            { harvest-id: harvest-id }
            (merge dispute { resolved: true, resolution: resolution })
        )
        
        ;; Update harvest status
        (map-set harvests
            { harvest-id: harvest-id }
            (merge harvest { verification-status: STATUS-RESOLVED })
        )
        
        ;; If in favor of farmer, penalize verifier
        (if in-favor-of-farmer
            (match (get verifier harvest)
                verifier-principal
                (match (map-get? verifiers { verifier: verifier-principal })
                    v-data
                    (map-set verifiers
                        { verifier: verifier-principal }
                        (merge v-data {
                            successful-verifications: (if (> (get successful-verifications v-data) u0)
                                (- (get successful-verifications v-data) u1)
                                u0
                            )
                        })
                    )
                    false
                )
                false
            )
            true
        )
        
        (ok true)
    )
)

;; Revoke organic certification
(define-public (revoke-organic-certification (farmer principal) (crop-type (string-ascii 50)))
    (let (
        (cert (unwrap! (map-get? organic-certifications { farmer: farmer, crop-type: crop-type }) ERR-NOT-REGISTERED))
    )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        (map-set organic-certifications
            { farmer: farmer, crop-type: crop-type }
            (merge cert { is-valid: false })
        )
        
        (ok true)
    )
)

;; Update verification fee
(define-public (set-verification-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set verification-fee new-fee)
        (ok true)
    )
)

;; ============================================
;; READ-ONLY FUNCTIONS
;; ============================================

(define-read-only (get-harvest (harvest-id uint))
    (map-get? harvests { harvest-id: harvest-id })
)

(define-read-only (get-verifier (verifier principal))
    (map-get? verifiers { verifier: verifier })
)

(define-read-only (get-organic-certification (farmer principal) (crop-type (string-ascii 50)))
    (map-get? organic-certifications { farmer: farmer, crop-type: crop-type })
)

(define-read-only (get-dispute (harvest-id uint))
    (map-get? disputes { harvest-id: harvest-id })
)

(define-read-only (get-farmer-harvests (farmer principal))
    (map-get? farmer-harvests { farmer: farmer })
)

(define-read-only (get-harvest-count)
    (var-get harvest-counter)
)

(define-read-only (get-total-verifications)
    (var-get total-verifications)
)

(define-read-only (get-total-disputes)
    (var-get total-disputes)
)

(define-read-only (get-verification-fee)
    (var-get verification-fee)
)

(define-read-only (is-harvest-verified (harvest-id uint))
    (match (map-get? harvests { harvest-id: harvest-id })
        harvest (is-eq (get verification-status harvest) STATUS-VERIFIED)
        false
    )
)

(define-read-only (get-verifier-reputation (verifier principal))
    (match (map-get? verifiers { verifier: verifier })
        v (ok (get reputation-score v))
        ERR-VERIFIER-NOT-FOUND
    )
)

(define-read-only (is-organic-certified (farmer principal) (crop-type (string-ascii 50)))
    (match (map-get? organic-certifications { farmer: farmer, crop-type: crop-type })
        cert (and (get is-valid cert) (< stacks-block-height (get expires-at cert)))
        false
    )
)
