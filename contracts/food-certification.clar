;; Food Certification Platform
;; Issues food certifications, tracks compliance with standards, manages audits, and enables verification

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-expired (err u105))
(define-constant err-not-active (err u106))

;; Data Variables
(define-data-var producer-id-nonce uint u0)
(define-data-var certificate-id-nonce uint u0)
(define-data-var audit-id-nonce uint u0)
(define-data-var total-certificates-issued uint u0)
(define-data-var total-audits-completed uint u0)

;; Data Maps
(define-map producers
    uint
    {
        owner: principal,
        name: (string-ascii 100),
        location: (string-utf8 200),
        category: (string-ascii 50),
        active: bool,
        registered-at: uint,
        total-products: uint
    }
)

(define-map certifications
    (string-ascii 50)
    {
        producer-id: uint,
        certificate-id: uint,
        standard: (string-ascii 50),
        issued-at: uint,
        expires-at: uint,
        active: bool,
        revoked: bool,
        batch-info: (string-utf8 200)
    }
)

(define-map auditors
    principal
    {
        name: (string-ascii 100),
        authorized: bool,
        audits-completed: uint,
        registered-at: uint
    }
)

(define-map audit-records
    uint
    {
        certificate-id: uint,
        auditor: principal,
        product-id: (string-ascii 50),
        result: bool,
        report-hash: (string-ascii 64),
        audit-date: uint,
        notes: (string-utf8 300)
    }
)

(define-map product-certificates
    { producer-id: uint, product-index: uint }
    {
        product-id: (string-ascii 50),
        certificate-ids: (list 10 uint),
        verified: bool
    }
)

(define-map certification-standards
    (string-ascii 50)
    {
        name: (string-utf8 100),
        active: bool,
        min-audit-frequency: uint
    }
)

;; Private Functions
(define-private (is-producer-owner (producer-id uint) (user principal))
    (match (map-get? producers producer-id)
        producer (is-eq (get owner producer) user)
        false
    )
)

(define-private (is-authorized-auditor (auditor principal))
    (match (map-get? auditors auditor)
        auditor-data (get authorized auditor-data)
        false
    )
)

(define-private (is-certificate-valid (product-id (string-ascii 50)))
    (match (map-get? certifications product-id)
        cert (and 
            (get active cert)
            (not (get revoked cert))
            (> (get expires-at cert) block-height)
        )
        false
    )
)

;; Public Functions - Producer Management

(define-public (register-producer (name (string-ascii 100))
                                  (location (string-utf8 200))
                                  (category (string-ascii 50)))
    (let
        (
            (new-producer-id (+ (var-get producer-id-nonce) u1))
        )
        (asserts! (> (len name) u0) err-invalid-data)
        (asserts! (> (len location) u0) err-invalid-data)
        
        (map-set producers new-producer-id
            {
                owner: tx-sender,
                name: name,
                location: location,
                category: category,
                active: true,
                registered-at: block-height,
                total-products: u0
            }
        )
        
        (var-set producer-id-nonce new-producer-id)
        (ok new-producer-id)
    )
)

(define-public (update-producer-status (producer-id uint) (active bool))
    (let
        (
            (producer (unwrap! (map-get? producers producer-id) err-not-found))
        )
        (asserts! (is-producer-owner producer-id tx-sender) err-unauthorized)
        
        (map-set producers producer-id
            (merge producer { active: active })
        )
        (ok true)
    )
)

;; Public Functions - Auditor Management

(define-public (register-auditor (auditor principal) (name (string-ascii 100)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-none (map-get? auditors auditor)) err-already-exists)
        
        (map-set auditors auditor
            {
                name: name,
                authorized: true,
                audits-completed: u0,
                registered-at: block-height
            }
        )
        (ok true)
    )
)

(define-public (revoke-auditor (auditor principal))
    (let
        (
            (auditor-data (unwrap! (map-get? auditors auditor) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set auditors auditor
            (merge auditor-data { authorized: false })
        )
        (ok true)
    )
)

;; Public Functions - Certification Standards

(define-public (add-certification-standard (standard-code (string-ascii 50))
                                          (name (string-utf8 100))
                                          (min-audit-frequency uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-none (map-get? certification-standards standard-code)) err-already-exists)
        
        (map-set certification-standards standard-code
            {
                name: name,
                active: true,
                min-audit-frequency: min-audit-frequency
            }
        )
        (ok true)
    )
)

;; Public Functions - Certificate Issuance

(define-public (issue-certificate (producer-id uint)
                                 (product-id (string-ascii 50))
                                 (standard (string-ascii 50))
                                 (validity-blocks uint)
                                 (batch-info (string-utf8 200)))
    (let
        (
            (producer (unwrap! (map-get? producers producer-id) err-not-found))
            (new-cert-id (+ (var-get certificate-id-nonce) u1))
            (expiry-block (+ block-height validity-blocks))
        )
        (asserts! (is-producer-owner producer-id tx-sender) err-unauthorized)
        (asserts! (get active producer) err-not-active)
        (asserts! (is-some (map-get? certification-standards standard)) err-not-found)
        (asserts! (is-none (map-get? certifications product-id)) err-already-exists)
        (asserts! (> validity-blocks u0) err-invalid-data)
        
        (map-set certifications product-id
            {
                producer-id: producer-id,
                certificate-id: new-cert-id,
                standard: standard,
                issued-at: block-height,
                expires-at: expiry-block,
                active: false,
                revoked: false,
                batch-info: batch-info
            }
        )
        
        (var-set certificate-id-nonce new-cert-id)
        (var-set total-certificates-issued (+ (var-get total-certificates-issued) u1))
        (ok new-cert-id)
    )
)

(define-public (activate-certificate (product-id (string-ascii 50)))
    (let
        (
            (cert (unwrap! (map-get? certifications product-id) err-not-found))
        )
        (asserts! (is-authorized-auditor tx-sender) err-unauthorized)
        (asserts! (not (get active cert)) err-already-exists)
        (asserts! (not (get revoked cert)) err-not-active)
        
        (map-set certifications product-id
            (merge cert { active: true })
        )
        (ok true)
    )
)

(define-public (revoke-certificate (product-id (string-ascii 50)))
    (let
        (
            (cert (unwrap! (map-get? certifications product-id) err-not-found))
        )
        (asserts! (or 
            (is-eq tx-sender contract-owner)
            (is-authorized-auditor tx-sender)
        ) err-unauthorized)
        
        (map-set certifications product-id
            (merge cert { revoked: true, active: false })
        )
        (ok true)
    )
)

(define-public (renew-certificate (product-id (string-ascii 50)) (validity-blocks uint))
    (let
        (
            (cert (unwrap! (map-get? certifications product-id) err-not-found))
            (new-expiry (+ block-height validity-blocks))
        )
        (asserts! (is-producer-owner (get producer-id cert) tx-sender) err-unauthorized)
        (asserts! (not (get revoked cert)) err-not-active)
        (asserts! (> validity-blocks u0) err-invalid-data)
        
        (map-set certifications product-id
            (merge cert { expires-at: new-expiry, active: false })
        )
        (ok true)
    )
)

;; Public Functions - Audit Management

(define-public (submit-audit (product-id (string-ascii 50))
                            (report-hash (string-ascii 64))
                            (result bool)
                            (notes (string-utf8 300)))
    (let
        (
            (cert (unwrap! (map-get? certifications product-id) err-not-found))
            (new-audit-id (+ (var-get audit-id-nonce) u1))
            (auditor-data (unwrap! (map-get? auditors tx-sender) err-unauthorized))
        )
        (asserts! (is-authorized-auditor tx-sender) err-unauthorized)
        (asserts! (not (get revoked cert)) err-not-active)
        
        (map-set audit-records new-audit-id
            {
                certificate-id: (get certificate-id cert),
                auditor: tx-sender,
                product-id: product-id,
                result: result,
                report-hash: report-hash,
                audit-date: block-height,
                notes: notes
            }
        )
        
        (map-set auditors tx-sender
            (merge auditor-data { audits-completed: (+ (get audits-completed auditor-data) u1) })
        )
        
        (var-set audit-id-nonce new-audit-id)
        (var-set total-audits-completed (+ (var-get total-audits-completed) u1))
        (ok new-audit-id)
    )
)

;; Read-only Functions

(define-read-only (get-producer (producer-id uint))
    (ok (map-get? producers producer-id))
)

(define-read-only (get-certificate (product-id (string-ascii 50)))
    (ok (map-get? certifications product-id))
)

(define-read-only (verify-product (product-id (string-ascii 50)))
    (ok (is-certificate-valid product-id))
)

(define-read-only (get-auditor (auditor principal))
    (ok (map-get? auditors auditor))
)

(define-read-only (get-audit-record (audit-id uint))
    (ok (map-get? audit-records audit-id))
)

(define-read-only (get-certification-standard (standard-code (string-ascii 50)))
    (ok (map-get? certification-standards standard-code))
)

(define-read-only (get-total-certificates)
    (ok (var-get total-certificates-issued))
)

(define-read-only (get-total-audits)
    (ok (var-get total-audits-completed))
)

