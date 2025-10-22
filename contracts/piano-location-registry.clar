;; Piano Location Registry Contract
;; Map public pianos with tuning status, weather protection, and accessibility features

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))

;; Data Variables
(define-data-var piano-id-nonce uint u0)
(define-data-var total-pianos uint u0)

;; Data Maps
(define-map pianos
  { piano-id: uint }
  {
    owner: principal,
    location-name: (string-ascii 100),
    latitude: int,
    longitude: int,
    is-tuned: bool,
    last-tuning-date: uint,
    weather-protected: bool,
    protection-type: (string-ascii 50),
    is-accessible: bool,
    accessibility-features: (string-ascii 200),
    piano-type: (string-ascii 50),
    condition-rating: uint,
    installation-date: uint,
    is-active: bool,
    notes: (string-ascii 500)
  }
)

(define-map piano-owners
  { owner: principal }
  { piano-count: uint }
)

(define-map location-index
  { location-name: (string-ascii 100) }
  { piano-id: uint }
)

;; Read-only functions
(define-read-only (get-piano (piano-id uint))
  (map-get? pianos { piano-id: piano-id })
)

(define-read-only (get-total-pianos)
  (var-get total-pianos)
)

(define-read-only (get-piano-by-location (location-name (string-ascii 100)))
  (match (map-get? location-index { location-name: location-name })
    location-data (map-get? pianos { piano-id: (get piano-id location-data) })
    none
  )
)

(define-read-only (get-owner-piano-count (owner principal))
  (default-to 
    { piano-count: u0 }
    (map-get? piano-owners { owner: owner })
  )
)

(define-read-only (is-piano-tuned (piano-id uint))
  (match (map-get? pianos { piano-id: piano-id })
    piano (ok (get is-tuned piano))
    err-not-found
  )
)

(define-read-only (get-piano-condition (piano-id uint))
  (match (map-get? pianos { piano-id: piano-id })
    piano (ok (get condition-rating piano))
    err-not-found
  )
)

(define-read-only (is-weather-protected (piano-id uint))
  (match (map-get? pianos { piano-id: piano-id })
    piano (ok (get weather-protected piano))
    err-not-found
  )
)

(define-read-only (get-accessibility (piano-id uint))
  (match (map-get? pianos { piano-id: piano-id })
    piano (ok (get is-accessible piano))
    err-not-found
  )
)

;; Public functions
(define-public (register-piano
  (location-name (string-ascii 100))
  (latitude int)
  (longitude int)
  (weather-protected bool)
  (protection-type (string-ascii 50))
  (is-accessible bool)
  (accessibility-features (string-ascii 200))
  (piano-type (string-ascii 50))
  (notes (string-ascii 500))
)
  (let
    (
      (new-piano-id (+ (var-get piano-id-nonce) u1))
      (owner-data (get-owner-piano-count tx-sender))
      (current-count (get piano-count owner-data))
    )
    ;; Check if location already exists
    (asserts! (is-none (map-get? location-index { location-name: location-name })) err-already-exists)
    
    ;; Register the piano
    (map-set pianos
      { piano-id: new-piano-id }
      {
        owner: tx-sender,
        location-name: location-name,
        latitude: latitude,
        longitude: longitude,
        is-tuned: false,
        last-tuning-date: u0,
        weather-protected: weather-protected,
        protection-type: protection-type,
        is-accessible: is-accessible,
        accessibility-features: accessibility-features,
        piano-type: piano-type,
        condition-rating: u5,
        installation-date: stacks-block-height,
        is-active: true,
        notes: notes
      }
    )
    
    ;; Update location index
    (map-set location-index
      { location-name: location-name }
      { piano-id: new-piano-id }
    )
    
    ;; Update owner piano count
    (map-set piano-owners
      { owner: tx-sender }
      { piano-count: (+ current-count u1) }
    )
    
    ;; Update counters
    (var-set piano-id-nonce new-piano-id)
    (var-set total-pianos (+ (var-get total-pianos) u1))
    
    (ok new-piano-id)
  )
)

(define-public (update-tuning-status (piano-id uint) (is-tuned bool))
  (let
    (
      (piano (unwrap! (map-get? pianos { piano-id: piano-id }) err-not-found))
    )
    ;; Only owner or contract owner can update
    (asserts! 
      (or 
        (is-eq tx-sender (get owner piano))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    (map-set pianos
      { piano-id: piano-id }
      (merge piano {
        is-tuned: is-tuned,
        last-tuning-date: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (update-condition-rating (piano-id uint) (new-rating uint))
  (let
    (
      (piano (unwrap! (map-get? pianos { piano-id: piano-id }) err-not-found))
    )
    ;; Validate rating (1-10)
    (asserts! (and (>= new-rating u1) (<= new-rating u10)) err-invalid-input)
    
    ;; Only owner or contract owner can update
    (asserts! 
      (or 
        (is-eq tx-sender (get owner piano))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    (map-set pianos
      { piano-id: piano-id }
      (merge piano { condition-rating: new-rating })
    )
    (ok true)
  )
)

(define-public (update-accessibility (piano-id uint) (is-accessible bool) (features (string-ascii 200)))
  (let
    (
      (piano (unwrap! (map-get? pianos { piano-id: piano-id }) err-not-found))
    )
    (asserts! 
      (or 
        (is-eq tx-sender (get owner piano))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    (map-set pianos
      { piano-id: piano-id }
      (merge piano {
        is-accessible: is-accessible,
        accessibility-features: features
      })
    )
    (ok true)
  )
)

(define-public (deactivate-piano (piano-id uint))
  (let
    (
      (piano (unwrap! (map-get? pianos { piano-id: piano-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner piano)) err-unauthorized)
    
    (map-set pianos
      { piano-id: piano-id }
      (merge piano { is-active: false })
    )
    (ok true)
  )
)

(define-public (reactivate-piano (piano-id uint))
  (let
    (
      (piano (unwrap! (map-get? pianos { piano-id: piano-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner piano)) err-unauthorized)
    
    (map-set pianos
      { piano-id: piano-id }
      (merge piano { is-active: true })
    )
    (ok true)
  )
)

(define-public (update-weather-protection (piano-id uint) (protected bool) (protection-type (string-ascii 50)))
  (let
    (
      (piano (unwrap! (map-get? pianos { piano-id: piano-id }) err-not-found))
    )
    (asserts! 
      (or 
        (is-eq tx-sender (get owner piano))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    (map-set pianos
      { piano-id: piano-id }
      (merge piano {
        weather-protected: protected,
        protection-type: protection-type
      })
    )
    (ok true)
  )
)

(define-public (update-notes (piano-id uint) (new-notes (string-ascii 500)))
  (let
    (
      (piano (unwrap! (map-get? pianos { piano-id: piano-id }) err-not-found))
    )
    (asserts! 
      (or 
        (is-eq tx-sender (get owner piano))
        (is-eq tx-sender contract-owner)
      )
      err-unauthorized
    )
    
    (map-set pianos
      { piano-id: piano-id }
      (merge piano { notes: new-notes })
    )
    (ok true)
  )
)

;; title: piano-location-registry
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

