;; Siding and Exterior Work Certification Contract
;; Manages licenses for exterior home improvement contractors

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-CONTRACTOR-EXISTS (err u201))
(define-constant ERR-CONTRACTOR-NOT-FOUND (err u202))
(define-constant ERR-INVALID-CERTIFICATION-TYPE (err u203))
(define-constant ERR-EXPIRED-CERTIFICATION (err u204))
(define-constant ERR-INSUFFICIENT-EXPERIENCE (err u205))

;; Data Variables
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var certification-fee uint u750000) ;; 0.75 STX in microSTX

;; Data Maps
(define-map certified-contractors
  principal
  {
    business-name: (string-ascii 100),
    certification-level: (string-ascii 20),
    specialties: (list 10 (string-ascii 30)),
    issue-date: uint,
    expiration-date: uint,
    years-experience: uint,
    completed-projects: uint,
    customer-satisfaction: uint,
    active: bool,
    certifications: (list 5 (string-ascii 50))
  }
)

(define-map certification-applications
  principal
  {
    business-name: (string-ascii 100),
    requested-level: (string-ascii 20),
    specialties: (list 10 (string-ascii 30)),
    years-experience: uint,
    previous-projects: uint,
    references: (list 3 (string-ascii 100)),
    application-date: uint,
    status: (string-ascii 20)
  }
)

(define-map exterior-projects
  {contractor: principal, project-id: uint}
  {
    property-address: (string-ascii 200),
    work-type: (string-ascii 50),
    materials-used: (list 5 (string-ascii 50)),
    start-date: uint,
    completion-date: (optional uint),
    square-footage: uint,
    project-value: uint,
    warranty-years: uint,
    quality-rating: (optional uint)
  }
)

(define-map material-certifications
  {material-type: (string-ascii 50), batch-id: (string-ascii 30)}
  {
    manufacturer: (string-ascii 100),
    certification-date: uint,
    expiration-date: uint,
    quality-grade: (string-ascii 10),
    weather-rating: uint,
    fire-rating: (string-ascii 10),
    approved: bool
  }
)

;; Private Functions
(define-private (is-admin (caller principal))
  (is-eq caller (var-get contract-admin))
)

(define-private (is-valid-certification-level (level (string-ascii 20)))
  (or
    (is-eq level "apprentice")
    (is-eq level "journeyman")
    (is-eq level "master")
    (is-eq level "specialty")
  )
)

(define-private (is-certification-current (expiration uint))
  (> expiration block-height)
)

(define-private (calculate-satisfaction-score (completed uint) (ratings-sum uint))
  (if (is-eq completed u0)
    u0
    (/ ratings-sum completed)
  )
)

;; Public Functions

;; Apply for exterior work certification
(define-public (apply-for-certification
  (business-name (string-ascii 100))
  (requested-level (string-ascii 20))
  (specialties (list 10 (string-ascii 30)))
  (years-experience uint)
  (previous-projects uint)
  (references (list 3 (string-ascii 100)))
)
  (begin
    (asserts! (is-valid-certification-level requested-level) ERR-INVALID-CERTIFICATION-TYPE)
    (asserts! (>= years-experience u2) ERR-INSUFFICIENT-EXPERIENCE)
    (asserts! (is-none (map-get? certified-contractors tx-sender)) ERR-CONTRACTOR-EXISTS)

    (map-set certification-applications tx-sender {
      business-name: business-name,
      requested-level: requested-level,
      specialties: specialties,
      years-experience: years-experience,
      previous-projects: previous-projects,
      references: references,
      application-date: block-height,
      status: "pending"
    })

    (ok true)
  )
)

;; Approve certification (admin only)
(define-public (approve-certification (contractor principal))
  (let ((application (unwrap! (map-get? certification-applications contractor) ERR-CONTRACTOR-NOT-FOUND)))
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status application) "pending") ERR-NOT-AUTHORIZED)

    (map-set certified-contractors contractor {
      business-name: (get business-name application),
      certification-level: (get requested-level application),
      specialties: (get specialties application),
      issue-date: block-height,
      expiration-date: (+ block-height u78840), ;; ~1.5 years in blocks
      years-experience: (get years-experience application),
      completed-projects: u0,
      customer-satisfaction: u0,
      active: true,
      certifications: (list)
    })

    (map-set certification-applications contractor
      (merge application {status: "approved"})
    )

    (ok true)
  )
)

;; Add exterior project
(define-public (add-exterior-project
  (project-id uint)
  (property-address (string-ascii 200))
  (work-type (string-ascii 50))
  (materials-used (list 5 (string-ascii 50)))
  (square-footage uint)
  (project-value uint)
  (warranty-years uint)
)
  (let ((contractor-info (unwrap! (map-get? certified-contractors tx-sender) ERR-CONTRACTOR-NOT-FOUND)))
    (asserts! (get active contractor-info) ERR-NOT-AUTHORIZED)
    (asserts! (is-certification-current (get expiration-date contractor-info)) ERR-EXPIRED-CERTIFICATION)

    (map-set exterior-projects {contractor: tx-sender, project-id: project-id} {
      property-address: property-address,
      work-type: work-type,
      materials-used: materials-used,
      start-date: block-height,
      completion-date: none,
      square-footage: square-footage,
      project-value: project-value,
      warranty-years: warranty-years,
      quality-rating: none
    })

    (ok true)
  )
)

;; Complete exterior project
(define-public (complete-exterior-project (project-id uint) (quality-rating uint))
  (let ((project-key {contractor: tx-sender, project-id: project-id}))
    (let ((project-info (unwrap! (map-get? exterior-projects project-key) ERR-CONTRACTOR-NOT-FOUND)))
      (let ((contractor-info (unwrap! (map-get? certified-contractors tx-sender) ERR-CONTRACTOR-NOT-FOUND)))
        (asserts! (<= quality-rating u10) ERR-NOT-AUTHORIZED)

        ;; Update project
        (map-set exterior-projects project-key
          (merge project-info {
            completion-date: (some block-height),
            quality-rating: (some quality-rating)
          })
        )

        ;; Update contractor stats
        (let ((new-completed (+ (get completed-projects contractor-info) u1)))
          (map-set certified-contractors tx-sender
            (merge contractor-info {
              completed-projects: new-completed,
              customer-satisfaction: (calculate-satisfaction-score new-completed
                (+ (* (get customer-satisfaction contractor-info) (get completed-projects contractor-info)) quality-rating))
            })
          )
        )

        (ok true)
      )
    )
  )
)

;; Certify material batch (admin only)
(define-public (certify-material
  (material-type (string-ascii 50))
  (batch-id (string-ascii 30))
  (manufacturer (string-ascii 100))
  (quality-grade (string-ascii 10))
  (weather-rating uint)
  (fire-rating (string-ascii 10))
)
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= weather-rating u10) ERR-NOT-AUTHORIZED)

    (map-set material-certifications {material-type: material-type, batch-id: batch-id} {
      manufacturer: manufacturer,
      certification-date: block-height,
      expiration-date: (+ block-height u131400), ;; ~2.5 years in blocks
      quality-grade: quality-grade,
      weather-rating: weather-rating,
      fire-rating: fire-rating,
      approved: true
    })

    (ok true)
  )
)

;; Upgrade certification level
(define-public (upgrade-certification (new-level (string-ascii 20)))
  (let ((contractor-info (unwrap! (map-get? certified-contractors tx-sender) ERR-CONTRACTOR-NOT-FOUND)))
    (asserts! (is-valid-certification-level new-level) ERR-INVALID-CERTIFICATION-TYPE)
    (asserts! (get active contractor-info) ERR-NOT-AUTHORIZED)
    (asserts! (>= (get completed-projects contractor-info) u10) ERR-INSUFFICIENT-EXPERIENCE)
    (asserts! (>= (get customer-satisfaction contractor-info) u7) ERR-INSUFFICIENT-EXPERIENCE)

    (map-set certified-contractors tx-sender
      (merge contractor-info {
        certification-level: new-level,
        issue-date: block-height,
        expiration-date: (+ block-height u78840)
      })
    )

    (ok true)
  )
)

;; Suspend certification (admin only)
(define-public (suspend-certification (contractor principal))
  (let ((contractor-info (unwrap! (map-get? certified-contractors contractor) ERR-CONTRACTOR-NOT-FOUND)))
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)

    (map-set certified-contractors contractor
      (merge contractor-info {active: false})
    )

    (ok true)
  )
)

;; Read-only Functions

;; Get certified contractor information
(define-read-only (get-certified-contractor (contractor principal))
  (map-get? certified-contractors contractor)
)

;; Get certification application
(define-read-only (get-certification-application (contractor principal))
  (map-get? certification-applications contractor)
)

;; Get exterior project information
(define-read-only (get-exterior-project (contractor principal) (project-id uint))
  (map-get? exterior-projects {contractor: contractor, project-id: project-id})
)

;; Get material certification
(define-read-only (get-material-certification (material-type (string-ascii 50)) (batch-id (string-ascii 30)))
  (map-get? material-certifications {material-type: material-type, batch-id: batch-id})
)

;; Check if contractor is certified and current
(define-read-only (is-contractor-certified (contractor principal))
  (match (map-get? certified-contractors contractor)
    contractor-info
      (and
        (get active contractor-info)
        (is-certification-current (get expiration-date contractor-info))
      )
    false
  )
)

;; Get contractor satisfaction rating
(define-read-only (get-satisfaction-rating (contractor principal))
  (match (map-get? certified-contractors contractor)
    contractor-info (some (get customer-satisfaction contractor-info))
    none
  )
)

;; Check if material is approved
(define-read-only (is-material-approved (material-type (string-ascii 50)) (batch-id (string-ascii 30)))
  (match (map-get? material-certifications {material-type: material-type, batch-id: batch-id})
    material-info
      (and
        (get approved material-info)
        (> (get expiration-date material-info) block-height)
      )
    false
  )
)
