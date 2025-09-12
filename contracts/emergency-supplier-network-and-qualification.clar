;; Emergency Supplier Network and Qualification Smart Contract
;; Manages emergency supplier registration, verification, qualification tracking,
;; capacity management, reputation system, and geographic coverage mapping
;; for coordinated emergency supply chain response.

;; ========== CONSTANTS ==========

;; Error constants for comprehensive error handling
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-SUPPLIER-NOT-FOUND (err u101))
(define-constant ERR-SUPPLIER-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-QUALIFICATION (err u103))
(define-constant ERR-INSUFFICIENT-CAPACITY (err u104))
(define-constant ERR-INVALID-LOCATION (err u105))
(define-constant ERR-INVALID-RATING (err u106))
(define-constant ERR-CONTRACT-PAUSED (err u107))

;; Status constants for supplier states
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-INACTIVE u2)
(define-constant STATUS-SUSPENDED u3)
(define-constant STATUS-UNDER-REVIEW u4)

;; Qualification level constants
(define-constant QUAL-BASIC u1)
(define-constant QUAL-STANDARD u2)
(define-constant QUAL-PREMIUM u3)
(define-constant QUAL-ENTERPRISE u4)

;; Maximum values for validation
(define-constant MAX-CAPACITY u1000000) ;; Maximum supplier capacity
(define-constant MAX-RATING u5) ;; 5-star rating system
(define-constant MIN-RATING u1) ;; Minimum rating

;; ========== DATA MAPS AND VARIABLES ==========

;; Contract owner for administrative functions
(define-data-var contract-owner principal tx-sender)

;; Emergency pause mechanism for critical situations
(define-data-var contract-paused bool false)

;; Global supplier counter for unique ID generation
(define-data-var supplier-counter uint u0)

;; Total number of active suppliers for quick reference
(define-data-var total-active-suppliers uint u0)

;; Core supplier information mapping
(define-map suppliers
  { supplier-id: uint }
  {
    owner: principal,
    name: (string-ascii 64),
    status: uint,
    registration-block: uint,
    qualification-level: uint,
    capacity: uint,
    available-capacity: uint,
    location-code: (string-ascii 16),
    contact-info: (string-ascii 128),
    specializations: (list 10 (string-ascii 32))
  }
)

;; Supplier performance and reputation tracking
(define-map supplier-performance
  { supplier-id: uint }
  {
    total-orders: uint,
    completed-orders: uint,
    failed-orders: uint,
    average-response-time: uint, ;; in hours
    current-rating: uint, ;; 1-5 scale
    total-rating-points: uint,
    rating-count: uint,
    last-activity-block: uint
  }
)

;; Supplier qualifications and certifications
(define-map supplier-qualifications
  { supplier-id: uint }
  {
    certifications: (list 20 (string-ascii 64)),
    qualification-expiry: uint, ;; block height
    verified-by: (optional principal),
    verification-date: uint,
    compliance-score: uint, ;; 0-100 scale
    audit-history: (list 5 uint) ;; block heights of audits
  }
)

;; Geographic coverage and service areas
(define-map supplier-coverage
  { supplier-id: uint }
  {
    service-regions: (list 20 (string-ascii 16)),
    max-delivery-radius: uint, ;; in kilometers
    emergency-response-zones: (list 10 (string-ascii 16)),
    logistics-capabilities: (list 10 (string-ascii 32)),
    transport-methods: (list 5 (string-ascii 32))
  }
)

;; Principal-to-supplier-ID mapping for quick lookups
(define-map supplier-by-principal
  { owner: principal }
  { supplier-id: uint }
)

;; ========== PRIVATE FUNCTIONS ==========

;; Validate supplier qualification level
(define-private (is-valid-qualification (level uint))
  (and (>= level QUAL-BASIC) (<= level QUAL-ENTERPRISE))
)

;; Validate supplier status
(define-private (is-valid-status (status uint))
  (and (>= status STATUS-ACTIVE) (<= status STATUS-UNDER-REVIEW))
)

;; Validate capacity constraints
(define-private (is-valid-capacity (capacity uint))
  (and (> capacity u0) (<= capacity MAX-CAPACITY))
)

;; Validate rating range
(define-private (is-valid-rating (rating uint))
  (and (>= rating MIN-RATING) (<= rating MAX-RATING))
)

;; Check if contract is not paused
(define-private (is-contract-active)
  (not (var-get contract-paused))
)

;; Check administrative privileges
(define-private (is-contract-owner)
  (is-eq tx-sender (var-get contract-owner))
)

;; Calculate average rating from total points and count
(define-private (calculate-average-rating (total-points uint) (count uint))
  (if (is-eq count u0)
    u0
    (/ total-points count)
  )
)

;; Update supplier active count based on status change
(define-private (update-active-supplier-count (old-status uint) (new-status uint))
  (let ((current-count (var-get total-active-suppliers)))
    (if (and (not (is-eq old-status STATUS-ACTIVE)) (is-eq new-status STATUS-ACTIVE))
      ;; Activating a supplier
      (var-set total-active-suppliers (+ current-count u1))
      (if (and (is-eq old-status STATUS-ACTIVE) (not (is-eq new-status STATUS-ACTIVE)))
        ;; Deactivating a supplier
        (var-set total-active-suppliers (- current-count u1))
        ;; No change needed
        true
      )
    )
  )
)

;; ========== PUBLIC FUNCTIONS ==========

;; Register a new emergency supplier with comprehensive information
(define-public (register-supplier 
    (name (string-ascii 64))
    (qualification-level uint)
    (capacity uint)
    (location-code (string-ascii 16))
    (contact-info (string-ascii 128))
    (specializations (list 10 (string-ascii 32)))
  )
  (begin
    ;; Validate contract state and parameters
    (asserts! (is-contract-active) ERR-CONTRACT-PAUSED)
    (asserts! (is-none (map-get? supplier-by-principal { owner: tx-sender })) ERR-SUPPLIER-ALREADY-EXISTS)
    (asserts! (is-valid-qualification qualification-level) ERR-INVALID-QUALIFICATION)
    (asserts! (is-valid-capacity capacity) ERR-INSUFFICIENT-CAPACITY)
    
    ;; Generate new supplier ID and increment counter
    (let ((new-supplier-id (+ (var-get supplier-counter) u1)))
      (var-set supplier-counter new-supplier-id)
      
      ;; Create supplier record
      (map-set suppliers
        { supplier-id: new-supplier-id }
        {
          owner: tx-sender,
          name: name,
          status: STATUS-ACTIVE,
          registration-block: block-height,
          qualification-level: qualification-level,
          capacity: capacity,
          available-capacity: capacity,
          location-code: location-code,
          contact-info: contact-info,
          specializations: specializations
        }
      )
      
      ;; Initialize performance tracking
      (map-set supplier-performance
        { supplier-id: new-supplier-id }
        {
          total-orders: u0,
          completed-orders: u0,
          failed-orders: u0,
          average-response-time: u24, ;; 24 hours default
          current-rating: u3, ;; 3-star default rating
          total-rating-points: u3,
          rating-count: u1,
          last-activity-block: block-height
        }
      )
      
      ;; Initialize qualifications (empty initially)
      (map-set supplier-qualifications
        { supplier-id: new-supplier-id }
        {
          certifications: (list),
          qualification-expiry: (+ block-height u52560), ;; ~1 year
          verified-by: none,
          verification-date: u0,
          compliance-score: u50, ;; 50% default
          audit-history: (list)
        }
      )
      
      ;; Create principal mapping
      (map-set supplier-by-principal
        { owner: tx-sender }
        { supplier-id: new-supplier-id }
      )
      
      ;; Update active supplier count
      (var-set total-active-suppliers (+ (var-get total-active-suppliers) u1))
      
      (ok new-supplier-id)
    )
  )
)

;; Update supplier qualifications and certifications
(define-public (update-qualifications
    (supplier-id uint)
    (certifications (list 20 (string-ascii 64)))
    (compliance-score uint)
  )
  (let ((supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR-SUPPLIER-NOT-FOUND)))
    ;; Verify authorization
    (asserts! (is-contract-active) ERR-CONTRACT-PAUSED)
    (asserts! (or (is-eq tx-sender (get owner supplier)) (is-contract-owner)) ERR-UNAUTHORIZED)
    (asserts! (<= compliance-score u100) ERR-INVALID-QUALIFICATION)
    
    ;; Update qualifications
    (map-set supplier-qualifications
      { supplier-id: supplier-id }
      (merge
        (default-to 
          {
            certifications: (list),
            qualification-expiry: (+ block-height u52560),
            verified-by: none,
            verification-date: u0,
            compliance-score: u50,
            audit-history: (list)
          }
          (map-get? supplier-qualifications { supplier-id: supplier-id })
        )
        {
          certifications: certifications,
          compliance-score: compliance-score,
          verification-date: block-height,
          verified-by: (some tx-sender)
        }
      )
    )
    
    (ok true)
  )
)

;; Set supplier availability status
(define-public (set-availability (supplier-id uint) (status uint) (available-capacity uint))
  (let ((supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR-SUPPLIER-NOT-FOUND)))
    ;; Validate parameters and authorization
    (asserts! (is-contract-active) ERR-CONTRACT-PAUSED)
    (asserts! (or (is-eq tx-sender (get owner supplier)) (is-contract-owner)) ERR-UNAUTHORIZED)
    (asserts! (is-valid-status status) ERR-INVALID-QUALIFICATION)
    (asserts! (<= available-capacity (get capacity supplier)) ERR-INSUFFICIENT-CAPACITY)
    
    ;; Update supplier status and capacity
    (let ((old-status (get status supplier)))
      (map-set suppliers
        { supplier-id: supplier-id }
        (merge supplier {
          status: status,
          available-capacity: available-capacity
        })
      )
      
      ;; Update active supplier count if status changed
      (update-active-supplier-count old-status status)
      
      ;; Update last activity
      (map-set supplier-performance
        { supplier-id: supplier-id }
        (merge
          (default-to 
            {
              total-orders: u0,
              completed-orders: u0,
              failed-orders: u0,
              average-response-time: u24,
              current-rating: u3,
              total-rating-points: u3,
              rating-count: u1,
              last-activity-block: block-height
            }
            (map-get? supplier-performance { supplier-id: supplier-id })
          )
          { last-activity-block: block-height }
        )
      )
      
      (ok true)
    )
  )
)

;; Add supplier rating (1-5 stars)
(define-public (rate-supplier (supplier-id uint) (rating uint))
  (begin
    ;; Validate parameters
    (asserts! (is-contract-active) ERR-CONTRACT-PAUSED)
    (asserts! (is-some (map-get? suppliers { supplier-id: supplier-id })) ERR-SUPPLIER-NOT-FOUND)
    (asserts! (is-valid-rating rating) ERR-INVALID-RATING)
    
    ;; Update performance with new rating
    (let ((performance (default-to 
            {
              total-orders: u0,
              completed-orders: u0,
              failed-orders: u0,
              average-response-time: u24,
              current-rating: u3,
              total-rating-points: u3,
              rating-count: u1,
              last-activity-block: block-height
            }
            (map-get? supplier-performance { supplier-id: supplier-id })
          )))
      (let ((new-total-points (+ (get total-rating-points performance) rating))
            (new-count (+ (get rating-count performance) u1)))
        (map-set supplier-performance
          { supplier-id: supplier-id }
          (merge performance {
            total-rating-points: new-total-points,
            rating-count: new-count,
            current-rating: (calculate-average-rating new-total-points new-count),
            last-activity-block: block-height
          })
        )
      )
    )
    
    (ok true)
  )
)

;; Update supplier geographic coverage
(define-public (update-coverage
    (supplier-id uint)
    (service-regions (list 20 (string-ascii 16)))
    (max-delivery-radius uint)
    (emergency-zones (list 10 (string-ascii 16)))
  )
  (let ((supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR-SUPPLIER-NOT-FOUND)))
    ;; Verify authorization
    (asserts! (is-contract-active) ERR-CONTRACT-PAUSED)
    (asserts! (or (is-eq tx-sender (get owner supplier)) (is-contract-owner)) ERR-UNAUTHORIZED)
    
    ;; Update coverage information
    (map-set supplier-coverage
      { supplier-id: supplier-id }
      (merge
        (default-to 
          {
            service-regions: (list),
            max-delivery-radius: u50, ;; 50km default
            emergency-response-zones: (list),
            logistics-capabilities: (list),
            transport-methods: (list)
          }
          (map-get? supplier-coverage { supplier-id: supplier-id })
        )
        {
          service-regions: service-regions,
          max-delivery-radius: max-delivery-radius,
          emergency-response-zones: emergency-zones
        }
      )
    )
    
    (ok true)
  )
)

;; ========== READ-ONLY FUNCTIONS ==========

;; Get comprehensive supplier information
(define-read-only (get-supplier-info (supplier-id uint))
  (let ((supplier (map-get? suppliers { supplier-id: supplier-id }))
        (performance (map-get? supplier-performance { supplier-id: supplier-id }))
        (qualifications (map-get? supplier-qualifications { supplier-id: supplier-id }))
        (coverage (map-get? supplier-coverage { supplier-id: supplier-id })))
    {
      supplier: supplier,
      performance: performance,
      qualifications: qualifications,
      coverage: coverage
    }
  )
)

;; Get supplier ID by principal
(define-read-only (get-supplier-by-principal (owner principal))
  (map-get? supplier-by-principal { owner: owner })
)

;; Get total number of active suppliers
(define-read-only (get-total-active-suppliers)
  (var-get total-active-suppliers)
)

;; Get contract status and statistics
(define-read-only (get-contract-stats)
  {
    total-suppliers: (var-get supplier-counter),
    active-suppliers: (var-get total-active-suppliers),
    contract-paused: (var-get contract-paused),
    contract-owner: (var-get contract-owner)
  }
)

;; Verify supplier qualifications
(define-read-only (verify-qualifications (supplier-id uint))
  (let ((supplier (map-get? suppliers { supplier-id: supplier-id }))
        (qualifications (map-get? supplier-qualifications { supplier-id: supplier-id })))
    (match supplier
      supplier-data
      (match qualifications
        qual-data
        {
          is-active: (is-eq (get status supplier-data) STATUS-ACTIVE),
          qualification-valid: (> (get qualification-expiry qual-data) block-height),
          compliance-score: (get compliance-score qual-data),
          has-certifications: (> (len (get certifications qual-data)) u0),
          verified: (is-some (get verified-by qual-data))
        }
        { is-active: false, qualification-valid: false, compliance-score: u0, has-certifications: false, verified: false }
      )
      { is-active: false, qualification-valid: false, compliance-score: u0, has-certifications: false, verified: false }
    )
  )
)

;; ========== ADMIN FUNCTIONS ==========

;; Emergency pause/unpause contract
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-contract-owner) ERR-UNAUTHORIZED)
    (var-set contract-paused paused)
    (ok paused)
  )
)

;; Transfer contract ownership
(define-public (transfer-ownership (new-owner principal))
  (begin
    (asserts! (is-contract-owner) ERR-UNAUTHORIZED)
    (var-set contract-owner new-owner)
    (ok new-owner)
  )
)
