;; Animal Welfare Monitor
;; Research ethics platform tracking animal care protocols, IACUC approvals, veterinary oversight, and facility inspections

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-already-approved (err u104))
(define-constant err-not-approved (err u105))
(define-constant err-expired (err u106))
(define-constant err-invalid-status (err u107))
(define-constant err-not-veterinarian (err u108))
(define-constant err-not-inspector (err u109))

;; Data Variables
(define-data-var next-protocol-id uint u1)
(define-data-var next-inspection-id uint u1)
(define-data-var next-care-record-id uint u1)
(define-data-var total-protocols uint u0)
(define-data-var total-inspections uint u0)

;; Data Maps
(define-map protocols
    uint
    {
        researcher: principal,
        title: (string-ascii 200),
        species: (string-ascii 50),
        animal-count: uint,
        procedures: (string-ascii 300),
        justification: (string-ascii 300),
        submission-date: uint,
        expiration-date: (optional uint),
        status: (string-ascii 20)
    }
)

(define-map iacuc-reviews
    uint
    {
        protocol-id: uint,
        reviewer: principal,
        review-date: uint,
        decision: (string-ascii 20),
        comments: (string-ascii 300),
        approval-date: (optional uint)
    }
)

(define-map veterinary-care-records
    uint
    {
        protocol-id: uint,
        veterinarian: principal,
        animal-id: (string-ascii 50),
        care-type: (string-ascii 100),
        care-date: uint,
        notes: (string-ascii 300),
        follow-up-required: bool
    }
)

(define-map facility-inspections
    uint
    {
        inspector: principal,
        inspection-date: uint,
        facility-area: (string-ascii 100),
        compliance-score: uint,
        deficiencies: (string-ascii 300),
        corrective-actions: (string-ascii 300),
        status: (string-ascii 20)
    }
)

(define-map veterinarians
    principal
    {
        name: (string-ascii 100),
        license-number: (string-ascii 50),
        is-active: bool
    }
)

(define-map inspectors
    principal
    {
        name: (string-ascii 100),
        certification: (string-ascii 50),
        is-active: bool
    }
)

(define-map iacuc-members
    principal
    {
        name: (string-ascii 100),
        role: (string-ascii 50),
        is-active: bool
    }
)

(define-map protocol-to-reviews
    uint
    (list 10 uint)
)

(define-map protocol-to-care-records
    uint
    (list 50 uint)
)

(define-map researcher-protocols
    principal
    (list 30 uint)
)

;; Private Functions
(define-private (is-contract-owner)
    (is-eq tx-sender contract-owner)
)

(define-private (is-active-veterinarian)
    (match (map-get? veterinarians tx-sender)
        vet (get is-active vet)
        false
    )
)

(define-private (is-active-inspector)
    (match (map-get? inspectors tx-sender)
        inspector (get is-active inspector)
        false
    )
)

(define-private (is-iacuc-member)
    (match (map-get? iacuc-members tx-sender)
        member (get is-active member)
        false
    )
)

(define-private (is-protocol-active (protocol-id uint))
    (match (map-get? protocols protocol-id)
        protocol (is-eq (get status protocol) "approved")
        false
    )
)

;; Public Functions - Personnel Management
(define-public (register-veterinarian (vet-principal principal)
                                      (name (string-ascii 100))
                                      (license-number (string-ascii 50)))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (asserts! (> (len name) u0) err-invalid-data)
        
        (map-set veterinarians vet-principal
            {
                name: name,
                license-number: license-number,
                is-active: true
            }
        )
        (ok true)
    )
)

(define-public (register-inspector (inspector-principal principal)
                                   (name (string-ascii 100))
                                   (certification (string-ascii 50)))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (asserts! (> (len name) u0) err-invalid-data)
        
        (map-set inspectors inspector-principal
            {
                name: name,
                certification: certification,
                is-active: true
            }
        )
        (ok true)
    )
)

(define-public (register-iacuc-member (member-principal principal)
                                      (name (string-ascii 100))
                                      (role (string-ascii 50)))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (asserts! (> (len name) u0) err-invalid-data)
        
        (map-set iacuc-members member-principal
            {
                name: name,
                role: role,
                is-active: true
            }
        )
        (ok true)
    )
)

;; Public Functions - Protocol Management
(define-public (submit-protocol (title (string-ascii 200))
                                (species (string-ascii 50))
                                (animal-count uint)
                                (procedures (string-ascii 300))
                                (justification (string-ascii 300)))
    (let
        (
            (protocol-id (var-get next-protocol-id))
        )
        (asserts! (> (len title) u0) err-invalid-data)
        (asserts! (> animal-count u0) err-invalid-data)
        (asserts! (> (len justification) u0) err-invalid-data)
        
        (map-set protocols protocol-id
            {
                researcher: tx-sender,
                title: title,
                species: species,
                animal-count: animal-count,
                procedures: procedures,
                justification: justification,
                submission-date: block-height,
                expiration-date: none,
                status: "pending"
            }
        )
        
        (map-set researcher-protocols tx-sender
            (unwrap-panic (as-max-len?
                (append (default-to (list) (map-get? researcher-protocols tx-sender)) protocol-id)
                u30))
        )
        
        (var-set total-protocols (+ (var-get total-protocols) u1))
        (var-set next-protocol-id (+ protocol-id u1))
        (ok protocol-id)
    )
)

(define-public (review-protocol (protocol-id uint)
                                (decision (string-ascii 20))
                                (comments (string-ascii 300)))
    (let
        (
            (protocol (unwrap! (map-get? protocols protocol-id) err-not-found))
            (review-id (var-get next-protocol-id))
        )
        (asserts! (is-iacuc-member) err-unauthorized)
        (asserts! (is-eq (get status protocol) "pending") err-invalid-status)
        
        (map-set iacuc-reviews review-id
            {
                protocol-id: protocol-id,
                reviewer: tx-sender,
                review-date: block-height,
                decision: decision,
                comments: comments,
                approval-date: none
            }
        )
        (ok true)
    )
)

(define-public (approve-protocol (protocol-id uint) (duration-blocks uint))
    (let
        (
            (protocol (unwrap! (map-get? protocols protocol-id) err-not-found))
        )
        (asserts! (is-contract-owner) err-owner-only)
        (asserts! (is-eq (get status protocol) "pending") err-already-approved)
        
        (map-set protocols protocol-id
            (merge protocol 
                {
                    status: "approved",
                    expiration-date: (some (+ block-height duration-blocks))
                }
            )
        )
        (ok true)
    )
)

;; Public Functions - Veterinary Care
(define-public (record-veterinary-care (protocol-id uint)
                                       (animal-id (string-ascii 50))
                                       (care-type (string-ascii 100))
                                       (notes (string-ascii 300))
                                       (follow-up-required bool))
    (let
        (
            (care-id (var-get next-care-record-id))
            (protocol (unwrap! (map-get? protocols protocol-id) err-not-found))
        )
        (asserts! (is-active-veterinarian) err-not-veterinarian)
        (asserts! (> (len animal-id) u0) err-invalid-data)
        
        (map-set veterinary-care-records care-id
            {
                protocol-id: protocol-id,
                veterinarian: tx-sender,
                animal-id: animal-id,
                care-type: care-type,
                care-date: block-height,
                notes: notes,
                follow-up-required: follow-up-required
            }
        )
        
        (map-set protocol-to-care-records protocol-id
            (unwrap-panic (as-max-len?
                (append (default-to (list) (map-get? protocol-to-care-records protocol-id)) care-id)
                u50))
        )
        
        (var-set next-care-record-id (+ care-id u1))
        (ok care-id)
    )
)

;; Public Functions - Facility Inspections
(define-public (conduct-inspection (facility-area (string-ascii 100))
                                   (compliance-score uint)
                                   (deficiencies (string-ascii 300))
                                   (corrective-actions (string-ascii 300)))
    (let
        (
            (inspection-id (var-get next-inspection-id))
        )
        (asserts! (is-active-inspector) err-not-inspector)
        (asserts! (<= compliance-score u100) err-invalid-data)
        
        (map-set facility-inspections inspection-id
            {
                inspector: tx-sender,
                inspection-date: block-height,
                facility-area: facility-area,
                compliance-score: compliance-score,
                deficiencies: deficiencies,
                corrective-actions: corrective-actions,
                status: "completed"
            }
        )
        
        (var-set total-inspections (+ (var-get total-inspections) u1))
        (var-set next-inspection-id (+ inspection-id u1))
        (ok inspection-id)
    )
)

;; Read-Only Functions
(define-read-only (get-protocol (protocol-id uint))
    (ok (map-get? protocols protocol-id))
)

(define-read-only (get-iacuc-review (review-id uint))
    (ok (map-get? iacuc-reviews review-id))
)

(define-read-only (get-veterinary-care-record (care-id uint))
    (ok (map-get? veterinary-care-records care-id))
)

(define-read-only (get-facility-inspection (inspection-id uint))
    (ok (map-get? facility-inspections inspection-id))
)

(define-read-only (get-protocol-care-records (protocol-id uint))
    (ok (map-get? protocol-to-care-records protocol-id))
)

(define-read-only (get-researcher-protocols (researcher principal))
    (ok (map-get? researcher-protocols researcher))
)

(define-read-only (check-protocol-status (protocol-id uint))
    (ok (is-protocol-active protocol-id))
)

(define-read-only (get-veterinarian (vet-principal principal))
    (ok (map-get? veterinarians vet-principal))
)

(define-read-only (get-inspector (inspector-principal principal))
    (ok (map-get? inspectors inspector-principal))
)

(define-read-only (get-iacuc-member (member-principal principal))
    (ok (map-get? iacuc-members member-principal))
)

(define-read-only (get-total-protocols)
    (ok (var-get total-protocols))
)

(define-read-only (get-total-inspections)
    (ok (var-get total-inspections))
)

