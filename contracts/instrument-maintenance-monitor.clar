;; Instrument Maintenance Monitor Contract
;; Track tuning schedules, key repairs, and coordinate vandalism prevention

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-status (err u203))
(define-constant err-already-scheduled (err u204))

;; Maintenance status constants
(define-constant status-pending u1)
(define-constant status-in-progress u2)
(define-constant status-completed u3)
(define-constant status-cancelled u4)

;; Maintenance type constants
(define-constant type-tuning u1)
(define-constant type-key-repair u2)
(define-constant type-string-replacement u3)
(define-constant type-cleaning u4)
(define-constant type-vandalism-repair u5)
(define-constant type-inspection u6)

;; Data Variables
(define-data-var maintenance-id-nonce uint u0)
(define-data-var total-maintenance-records uint u0)
(define-data-var total-completed-maintenance uint u0)

;; Data Maps
(define-map maintenance-records
  { maintenance-id: uint }
  {
    piano-id: uint,
    maintenance-type: uint,
    scheduled-date: uint,
    completed-date: uint,
    technician: principal,
    status: uint,
    priority: uint,
    cost: uint,
    description: (string-ascii 300),
    notes: (string-ascii 500),
    parts-replaced: (string-ascii 200),
    created-by: principal,
    created-at: uint
  }
)

(define-map piano-maintenance-history
  { piano-id: uint }
  { 
    total-maintenance: uint,
    last-maintenance-date: uint,
    last-tuning-date: uint,
    total-repairs: uint
  }
)

(define-map technician-records
  { technician: principal }
  {
    total-jobs: uint,
    completed-jobs: uint,
    total-earnings: uint,
    rating-sum: uint,
    rating-count: uint
  }
)

(define-map vandalism-reports
  { report-id: uint }
  {
    piano-id: uint,
    reported-by: principal,
    report-date: uint,
    severity: uint,
    description: (string-ascii 500),
    is-resolved: bool,
    resolution-date: uint
  }
)

(define-data-var vandalism-report-nonce uint u0)

;; Read-only functions
(define-read-only (get-maintenance-record (maintenance-id uint))
  (map-get? maintenance-records { maintenance-id: maintenance-id })
)

(define-read-only (get-piano-maintenance-history (piano-id uint))
  (default-to
    {
      total-maintenance: u0,
      last-maintenance-date: u0,
      last-tuning-date: u0,
      total-repairs: u0
    }
    (map-get? piano-maintenance-history { piano-id: piano-id })
  )
)

(define-read-only (get-technician-stats (technician principal))
  (default-to
    {
      total-jobs: u0,
      completed-jobs: u0,
      total-earnings: u0,
      rating-sum: u0,
      rating-count: u0
    }
    (map-get? technician-records { technician: technician })
  )
)

(define-read-only (get-technician-rating (technician principal))
  (let
    (
      (stats (get-technician-stats technician))
      (rating-count (get rating-count stats))
    )
    (if (> rating-count u0)
      (ok (/ (get rating-sum stats) rating-count))
      (ok u0)
    )
  )
)

(define-read-only (get-total-maintenance-records)
  (var-get total-maintenance-records)
)

(define-read-only (get-vandalism-report (report-id uint))
  (map-get? vandalism-reports { report-id: report-id })
)

;; Public functions
(define-public (schedule-maintenance
  (piano-id uint)
  (maintenance-type uint)
  (scheduled-date uint)
  (technician principal)
  (priority uint)
  (description (string-ascii 300))
)
  (let
    (
      (new-maintenance-id (+ (var-get maintenance-id-nonce) u1))
      (tech-stats (get-technician-stats technician))
    )
    ;; Validate maintenance type
    (asserts! (and (>= maintenance-type u1) (<= maintenance-type u6)) err-invalid-status)
    ;; Validate priority (1-5)
    (asserts! (and (>= priority u1) (<= priority u5)) err-invalid-status)
    
    ;; Create maintenance record
    (map-set maintenance-records
      { maintenance-id: new-maintenance-id }
      {
        piano-id: piano-id,
        maintenance-type: maintenance-type,
        scheduled-date: scheduled-date,
        completed-date: u0,
        technician: technician,
        status: status-pending,
        priority: priority,
        cost: u0,
        description: description,
        notes: "",
        parts-replaced: "",
        created-by: tx-sender,
        created-at: stacks-block-height
      }
    )
    
    ;; Update technician stats
    (map-set technician-records
      { technician: technician }
      (merge tech-stats { total-jobs: (+ (get total-jobs tech-stats) u1) })
    )
    
    ;; Update counters
    (var-set maintenance-id-nonce new-maintenance-id)
    (var-set total-maintenance-records (+ (var-get total-maintenance-records) u1))
    
    (ok new-maintenance-id)
  )
)

(define-public (start-maintenance (maintenance-id uint))
  (let
    (
      (record (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) err-not-found))
    )
    ;; Only assigned technician can start
    (asserts! (is-eq tx-sender (get technician record)) err-unauthorized)
    (asserts! (is-eq (get status record) status-pending) err-invalid-status)
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge record { status: status-in-progress })
    )
    (ok true)
  )
)

(define-public (complete-maintenance
  (maintenance-id uint)
  (cost uint)
  (notes (string-ascii 500))
  (parts-replaced (string-ascii 200))
)
  (let
    (
      (record (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) err-not-found))
      (piano-history (get-piano-maintenance-history (get piano-id record)))
      (tech-stats (get-technician-stats (get technician record)))
    )
    ;; Only assigned technician can complete
    (asserts! (is-eq tx-sender (get technician record)) err-unauthorized)
    (asserts! (is-eq (get status record) status-in-progress) err-invalid-status)
    
    ;; Update maintenance record
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge record {
        status: status-completed,
        completed-date: stacks-block-height,
        cost: cost,
        notes: notes,
        parts-replaced: parts-replaced
      })
    )
    
    ;; Update piano maintenance history
    (map-set piano-maintenance-history
      { piano-id: (get piano-id record) }
      (merge piano-history {
        total-maintenance: (+ (get total-maintenance piano-history) u1),
        last-maintenance-date: stacks-block-height,
        last-tuning-date: (if (is-eq (get maintenance-type record) type-tuning)
                            stacks-block-height
                            (get last-tuning-date piano-history)),
        total-repairs: (if (or 
                          (is-eq (get maintenance-type record) type-key-repair)
                          (is-eq (get maintenance-type record) type-vandalism-repair))
                        (+ (get total-repairs piano-history) u1)
                        (get total-repairs piano-history))
      })
    )
    
    ;; Update technician stats
    (map-set technician-records
      { technician: (get technician record) }
      (merge tech-stats {
        completed-jobs: (+ (get completed-jobs tech-stats) u1),
        total-earnings: (+ (get total-earnings tech-stats) cost)
      })
    )
    
    ;; Update global counter
    (var-set total-completed-maintenance (+ (var-get total-completed-maintenance) u1))
    
    (ok true)
  )
)

(define-public (cancel-maintenance (maintenance-id uint) (reason (string-ascii 300)))
  (let
    (
      (record (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) err-not-found))
    )
    ;; Only creator or contract owner can cancel
    (asserts! 
      (or
        (is-eq tx-sender (get created-by record))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    (asserts! (not (is-eq (get status record) status-completed)) err-invalid-status)
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge record { 
        status: status-cancelled,
        notes: reason
      })
    )
    (ok true)
  )
)

(define-public (rate-technician (technician principal) (rating uint))
  (let
    (
      (tech-stats (get-technician-stats technician))
    )
    ;; Validate rating (1-5)
    (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-status)
    
    (map-set technician-records
      { technician: technician }
      (merge tech-stats {
        rating-sum: (+ (get rating-sum tech-stats) rating),
        rating-count: (+ (get rating-count tech-stats) u1)
      })
    )
    (ok true)
  )
)

(define-public (report-vandalism
  (piano-id uint)
  (severity uint)
  (description (string-ascii 500))
)
  (let
    (
      (new-report-id (+ (var-get vandalism-report-nonce) u1))
    )
    ;; Validate severity (1-5)
    (asserts! (and (>= severity u1) (<= severity u5)) err-invalid-status)
    
    (map-set vandalism-reports
      { report-id: new-report-id }
      {
        piano-id: piano-id,
        reported-by: tx-sender,
        report-date: stacks-block-height,
        severity: severity,
        description: description,
        is-resolved: false,
        resolution-date: u0
      }
    )
    
    (var-set vandalism-report-nonce new-report-id)
    (ok new-report-id)
  )
)

(define-public (resolve-vandalism-report (report-id uint) (maintenance-id uint))
  (let
    (
      (report (unwrap! (map-get? vandalism-reports { report-id: report-id }) err-not-found))
    )
    ;; Only contract owner can resolve
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    
    (map-set vandalism-reports
      { report-id: report-id }
      (merge report {
        is-resolved: true,
        resolution-date: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (update-maintenance-notes (maintenance-id uint) (notes (string-ascii 500)))
  (let
    (
      (record (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) err-not-found))
    )
    (asserts! 
      (or
        (is-eq tx-sender (get technician record))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge record { notes: notes })
    )
    (ok true)
  )
)

;; title: instrument-maintenance-monitor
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

