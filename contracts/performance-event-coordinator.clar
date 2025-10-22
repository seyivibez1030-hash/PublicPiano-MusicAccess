;; Performance Event Coordinator Contract
;; Schedule community concerts, track usage patterns, and promote cultural events

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-unauthorized (err u302))
(define-constant err-invalid-data (err u303))
(define-constant err-time-conflict (err u304))
(define-constant err-already-registered (err u305))

;; Event status constants
(define-constant event-status-scheduled u1)
(define-constant event-status-ongoing u2)
(define-constant event-status-completed u3)
(define-constant event-status-cancelled u4)

;; Event type constants
(define-constant event-type-concert u1)
(define-constant event-type-open-mic u2)
(define-constant event-type-lesson u3)
(define-constant event-type-community u4)
(define-constant event-type-festival u5)

;; Data Variables
(define-data-var event-id-nonce uint u0)
(define-data-var total-events uint u0)
(define-data-var total-completed-events uint u0)
(define-data-var total-attendees uint u0)

;; Data Maps
(define-map events
  { event-id: uint }
  {
    piano-id: uint,
    event-type: uint,
    organizer: principal,
    performer: principal,
    event-name: (string-ascii 100),
    description: (string-ascii 500),
    start-time: uint,
    end-time: uint,
    status: uint,
    expected-attendees: uint,
    actual-attendees: uint,
    is-public: bool,
    requires-registration: bool,
    created-at: uint
  }
)

(define-map event-registrations
  { event-id: uint, attendee: principal }
  {
    registered-at: uint,
    attended: bool,
    feedback-rating: uint,
    feedback-comment: (string-ascii 300)
  }
)

(define-map piano-usage-stats
  { piano-id: uint }
  {
    total-events: uint,
    total-hours-used: uint,
    total-attendees: uint,
    last-event-date: uint,
    average-rating: uint,
    rating-count: uint
  }
)

(define-map organizer-stats
  { organizer: principal }
  {
    total-events-organized: uint,
    completed-events: uint,
    total-attendees-reached: uint,
    average-rating: uint,
    rating-count: uint
  }
)

(define-map performer-profile
  { performer: principal }
  {
    total-performances: uint,
    total-attendees: uint,
    average-rating: uint,
    rating-count: uint,
    bio: (string-ascii 500)
  }
)

(define-map attendee-participation
  { attendee: principal }
  { total-events-attended: uint }
)

;; Read-only functions
(define-read-only (get-event (event-id uint))
  (map-get? events { event-id: event-id })
)

(define-read-only (get-event-registration (event-id uint) (attendee principal))
  (map-get? event-registrations { event-id: event-id, attendee: attendee })
)

(define-read-only (get-piano-usage-stats (piano-id uint))
  (default-to
    {
      total-events: u0,
      total-hours-used: u0,
      total-attendees: u0,
      last-event-date: u0,
      average-rating: u0,
      rating-count: u0
    }
    (map-get? piano-usage-stats { piano-id: piano-id })
  )
)

(define-read-only (get-organizer-stats (organizer principal))
  (default-to
    {
      total-events-organized: u0,
      completed-events: u0,
      total-attendees-reached: u0,
      average-rating: u0,
      rating-count: u0
    }
    (map-get? organizer-stats { organizer: organizer })
  )
)

(define-read-only (get-performer-profile (performer principal))
  (default-to
    {
      total-performances: u0,
      total-attendees: u0,
      average-rating: u0,
      rating-count: u0,
      bio: ""
    }
    (map-get? performer-profile { performer: performer })
  )
)

(define-read-only (get-total-events)
  (var-get total-events)
)

(define-read-only (get-total-attendees)
  (var-get total-attendees)
)

(define-read-only (is-registered (event-id uint) (attendee principal))
  (is-some (map-get? event-registrations { event-id: event-id, attendee: attendee }))
)

;; Public functions
(define-public (create-event
  (piano-id uint)
  (event-type uint)
  (performer principal)
  (event-name (string-ascii 100))
  (description (string-ascii 500))
  (start-time uint)
  (end-time uint)
  (expected-attendees uint)
  (is-public bool)
  (requires-registration bool)
)
  (let
    (
      (new-event-id (+ (var-get event-id-nonce) u1))
      (org-stats (get-organizer-stats tx-sender))
    )
    ;; Validate event type
    (asserts! (and (>= event-type u1) (<= event-type u5)) err-invalid-data)
    ;; Validate time
    (asserts! (> end-time start-time) err-invalid-data)
    
    ;; Create event
    (map-set events
      { event-id: new-event-id }
      {
        piano-id: piano-id,
        event-type: event-type,
        organizer: tx-sender,
        performer: performer,
        event-name: event-name,
        description: description,
        start-time: start-time,
        end-time: end-time,
        status: event-status-scheduled,
        expected-attendees: expected-attendees,
        actual-attendees: u0,
        is-public: is-public,
        requires-registration: requires-registration,
        created-at: stacks-block-height
      }
    )
    
    ;; Update organizer stats
    (map-set organizer-stats
      { organizer: tx-sender }
      (merge org-stats {
        total-events-organized: (+ (get total-events-organized org-stats) u1)
      })
    )
    
    ;; Update counters
    (var-set event-id-nonce new-event-id)
    (var-set total-events (+ (var-get total-events) u1))
    
    (ok new-event-id)
  )
)

(define-public (register-for-event (event-id uint))
  (let
    (
      (event (unwrap! (map-get? events { event-id: event-id }) err-not-found))
      (attendee-stats (default-to { total-events-attended: u0 } 
                       (map-get? attendee-participation { attendee: tx-sender })))
    )
    ;; Check if event requires registration
    (asserts! (get requires-registration event) err-invalid-data)
    ;; Check if already registered
    (asserts! (is-none (map-get? event-registrations 
                        { event-id: event-id, attendee: tx-sender })) 
              err-already-registered)
    ;; Check if event is scheduled
    (asserts! (is-eq (get status event) event-status-scheduled) err-invalid-data)
    
    ;; Register attendee
    (map-set event-registrations
      { event-id: event-id, attendee: tx-sender }
      {
        registered-at: stacks-block-height,
        attended: false,
        feedback-rating: u0,
        feedback-comment: ""
      }
    )
    
    (ok true)
  )
)

(define-public (start-event (event-id uint))
  (let
    (
      (event (unwrap! (map-get? events { event-id: event-id }) err-not-found))
    )
    ;; Only organizer can start
    (asserts! (is-eq tx-sender (get organizer event)) err-unauthorized)
    (asserts! (is-eq (get status event) event-status-scheduled) err-invalid-data)
    
    (map-set events
      { event-id: event-id }
      (merge event { status: event-status-ongoing })
    )
    (ok true)
  )
)

(define-public (complete-event (event-id uint) (actual-attendees uint))
  (let
    (
      (event (unwrap! (map-get? events { event-id: event-id }) err-not-found))
      (piano-stats (get-piano-usage-stats (get piano-id event)))
      (org-stats (get-organizer-stats (get organizer event)))
      (perf-profile (get-performer-profile (get performer event)))
      (duration (- (get end-time event) (get start-time event)))
    )
    ;; Only organizer can complete
    (asserts! (is-eq tx-sender (get organizer event)) err-unauthorized)
    (asserts! (is-eq (get status event) event-status-ongoing) err-invalid-data)
    
    ;; Update event
    (map-set events
      { event-id: event-id }
      (merge event {
        status: event-status-completed,
        actual-attendees: actual-attendees
      })
    )
    
    ;; Update piano usage stats
    (map-set piano-usage-stats
      { piano-id: (get piano-id event) }
      (merge piano-stats {
        total-events: (+ (get total-events piano-stats) u1),
        total-hours-used: (+ (get total-hours-used piano-stats) duration),
        total-attendees: (+ (get total-attendees piano-stats) actual-attendees),
        last-event-date: stacks-block-height
      })
    )
    
    ;; Update organizer stats
    (map-set organizer-stats
      { organizer: (get organizer event) }
      (merge org-stats {
        completed-events: (+ (get completed-events org-stats) u1),
        total-attendees-reached: (+ (get total-attendees-reached org-stats) actual-attendees)
      })
    )
    
    ;; Update performer profile
    (map-set performer-profile
      { performer: (get performer event) }
      (merge perf-profile {
        total-performances: (+ (get total-performances perf-profile) u1),
        total-attendees: (+ (get total-attendees perf-profile) actual-attendees)
      })
    )
    
    ;; Update global counters
    (var-set total-completed-events (+ (var-get total-completed-events) u1))
    (var-set total-attendees (+ (var-get total-attendees) actual-attendees))
    
    (ok true)
  )
)

(define-public (cancel-event (event-id uint) (reason (string-ascii 300)))
  (let
    (
      (event (unwrap! (map-get? events { event-id: event-id }) err-not-found))
    )
    ;; Only organizer or contract owner can cancel
    (asserts! 
      (or
        (is-eq tx-sender (get organizer event))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    (asserts! (not (is-eq (get status event) event-status-completed)) err-invalid-data)
    
    (map-set events
      { event-id: event-id }
      (merge event { status: event-status-cancelled })
    )
    (ok true)
  )
)

(define-public (mark-attendance (event-id uint) (attendee principal))
  (let
    (
      (event (unwrap! (map-get? events { event-id: event-id }) err-not-found))
      (registration (unwrap! (map-get? event-registrations 
                             { event-id: event-id, attendee: attendee })
                            err-not-found))
      (attendee-stats (default-to { total-events-attended: u0 } 
                       (map-get? attendee-participation { attendee: attendee })))
    )
    ;; Only organizer can mark attendance
    (asserts! (is-eq tx-sender (get organizer event)) err-unauthorized)
    
    ;; Update registration
    (map-set event-registrations
      { event-id: event-id, attendee: attendee }
      (merge registration { attended: true })
    )
    
    ;; Update attendee participation
    (map-set attendee-participation
      { attendee: attendee }
      { total-events-attended: (+ (get total-events-attended attendee-stats) u1) }
    )
    
    (ok true)
  )
)

(define-public (submit-event-feedback 
  (event-id uint) 
  (rating uint) 
  (comment (string-ascii 300))
)
  (let
    (
      (event (unwrap! (map-get? events { event-id: event-id }) err-not-found))
      (registration (unwrap! (map-get? event-registrations 
                             { event-id: event-id, attendee: tx-sender })
                            err-not-found))
      (piano-stats (get-piano-usage-stats (get piano-id event)))
      (org-stats (get-organizer-stats (get organizer event)))
      (perf-profile (get-performer-profile (get performer event)))
    )
    ;; Validate rating (1-5)
    (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-data)
    ;; Must have attended
    (asserts! (get attended registration) err-unauthorized)
    ;; Event must be completed
    (asserts! (is-eq (get status event) event-status-completed) err-invalid-data)
    
    ;; Update registration with feedback
    (map-set event-registrations
      { event-id: event-id, attendee: tx-sender }
      (merge registration {
        feedback-rating: rating,
        feedback-comment: comment
      })
    )
    
    ;; Update piano stats rating
    (map-set piano-usage-stats
      { piano-id: (get piano-id event) }
      (merge piano-stats {
        average-rating: (/ (+ (* (get average-rating piano-stats) (get rating-count piano-stats)) rating)
                          (+ (get rating-count piano-stats) u1)),
        rating-count: (+ (get rating-count piano-stats) u1)
      })
    )
    
    ;; Update organizer rating
    (map-set organizer-stats
      { organizer: (get organizer event) }
      (merge org-stats {
        average-rating: (/ (+ (* (get average-rating org-stats) (get rating-count org-stats)) rating)
                          (+ (get rating-count org-stats) u1)),
        rating-count: (+ (get rating-count org-stats) u1)
      })
    )
    
    ;; Update performer rating
    (map-set performer-profile
      { performer: (get performer event) }
      (merge perf-profile {
        average-rating: (/ (+ (* (get average-rating perf-profile) (get rating-count perf-profile)) rating)
                          (+ (get rating-count perf-profile) u1)),
        rating-count: (+ (get rating-count perf-profile) u1)
      })
    )
    
    (ok true)
  )
)

(define-public (update-performer-bio (bio (string-ascii 500)))
  (let
    (
      (profile (get-performer-profile tx-sender))
    )
    (map-set performer-profile
      { performer: tx-sender }
      (merge profile { bio: bio })
    )
    (ok true)
  )
)

;; title: performance-event-coordinator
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

