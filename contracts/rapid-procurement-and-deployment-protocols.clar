;; Rapid Procurement and Deployment Protocols Smart Contract
;; Handles emergency procurement requests, resource allocation, deployment coordination,
;; response time optimization, and transparent tracking for emergency supply operations.

;; ========== CONSTANTS ==========

;; Error constants for comprehensive error handling
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-REQUEST-NOT-FOUND (err u201))
(define-constant ERR-REQUEST-ALREADY-EXISTS (err u202))
(define-constant ERR-INVALID-PRIORITY (err u203))
(define-constant ERR-INVALID-STATUS (err u204))
(define-constant ERR-INSUFFICIENT-QUANTITY (err u205))
(define-constant ERR-INVALID-LOCATION (err u206))
(define-constant ERR-CONTRACT-PAUSED (err u207))
(define-constant ERR-ALLOCATION-FAILED (err u208))
(define-constant ERR-INVALID-SUPPLIER (err u209))

;; Emergency priority levels
(define-constant PRIORITY-LOW u1)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-CRITICAL u4)
(define-constant PRIORITY-DISASTER u5)

;; Request status constants
(define-constant STATUS-PENDING u1)
(define-constant STATUS-APPROVED u2)
(define-constant STATUS-ALLOCATED u3)
(define-constant STATUS-IN-TRANSIT u4)
(define-constant STATUS-DELIVERED u5)
(define-constant STATUS-REJECTED u6)
(define-constant STATUS-CANCELLED u7)

;; Deployment stage constants
(define-constant STAGE-PLANNING u1)
(define-constant STAGE-PROCUREMENT u2)
(define-constant STAGE-DISPATCH u3)
(define-constant STAGE-IN-ROUTE u4)
(define-constant STAGE-ARRIVED u5)
(define-constant STAGE-DISTRIBUTED u6)

;; Maximum values for validation
(define-constant MAX-QUANTITY u10000000) ;; Maximum request quantity
(define-constant MAX-SUPPLIERS-PER-REQUEST u10) ;; Maximum suppliers per allocation

;; ========== DATA MAPS AND VARIABLES ==========

;; Contract owner for administrative functions
(define-data-var contract-owner principal tx-sender)

;; Emergency pause mechanism for critical situations
(define-data-var contract-paused bool false)

;; Global request counter for unique ID generation
(define-data-var request-counter uint u0)

;; Total number of active emergency requests
(define-data-var total-active-requests uint u0)

;; Total number of completed deployments
(define-data-var total-completed-deployments uint u0)

;; Core emergency request information
(define-map emergency-requests
  { request-id: uint }
  {
    requester: principal,
    title: (string-ascii 64),
    description: (string-ascii 256),
    priority-level: uint,
    status: uint,
    creation-block: uint,
    required-quantity: uint,
    allocated-quantity: uint,
    delivery-location: (string-ascii 64),
    contact-info: (string-ascii 128),
    deadline-block: uint,
    supply-category: (string-ascii 32),
    special-requirements: (list 5 (string-ascii 64))
  }
)

;; Resource allocation tracking for emergency requests
(define-map resource-allocations
  { request-id: uint }
  {
    allocated-suppliers: (list 10 uint), ;; List of supplier IDs
    allocation-quantities: (list 10 uint), ;; Corresponding quantities
    allocation-block: uint,
    allocation-coordinator: principal,
    estimated-delivery-time: uint, ;; in hours
    total-estimated-cost: uint,
    backup-suppliers: (list 5 uint)
  }
)

;; Deployment coordination and tracking
(define-map deployment-tracking
  { request-id: uint }
  {
    current-stage: uint,
    dispatch-block: uint,
    estimated-arrival-block: uint,
    actual-arrival-block: uint,
    delivery-confirmation: bool,
    delivery-notes: (string-ascii 256),
    deployment-coordinator: principal,
    tracking-updates: (list 20 { stage: uint, timestamp: uint, notes: (string-ascii 128) })
  }
)

;; Performance metrics for response optimization
(define-map response-metrics
  { request-id: uint }
  {
    request-to-approval-time: uint, ;; blocks
    approval-to-allocation-time: uint, ;; blocks
    allocation-to-dispatch-time: uint, ;; blocks
    dispatch-to-delivery-time: uint, ;; blocks
    total-response-time: uint, ;; blocks
    efficiency-score: uint, ;; 0-100 scale
    quality-rating: uint ;; 1-5 scale
  }
)

;; Emergency coordination logs for audit trail
(define-map coordination-logs
  { log-id: uint }
  {
    request-id: uint,
    action: (string-ascii 64),
    performed-by: principal,
    timestamp: uint,
    details: (string-ascii 256),
    affected-parties: (list 5 principal)
  }
)

;; Log counter for unique log ID generation
(define-data-var log-counter uint u0)

;; ========== PRIVATE FUNCTIONS ==========

;; Validate emergency priority level
(define-private (is-valid-priority (priority uint))
  (and (>= priority PRIORITY-LOW) (<= priority PRIORITY-DISASTER))
)

;; Validate request status
(define-private (is-valid-status (status uint))
  (and (>= status STATUS-PENDING) (<= status STATUS-CANCELLED))
)

;; Validate deployment stage
(define-private (is-valid-stage (stage uint))
  (and (>= stage STAGE-PLANNING) (<= stage STAGE-DISTRIBUTED))
)

;; Validate quantity constraints
(define-private (is-valid-quantity (quantity uint))
  (and (> quantity u0) (<= quantity MAX-QUANTITY))
)

;; Check if contract is not paused
(define-private (is-contract-active)
  (not (var-get contract-paused))
)

;; Check administrative privileges
(define-private (is-contract-owner)
  (is-eq tx-sender (var-get contract-owner))
)

;; Calculate priority multiplier for response time targets
(define-private (get-priority-multiplier (priority uint))
  (if (is-eq priority PRIORITY-DISASTER)
    u1 ;; Fastest response
    (if (is-eq priority PRIORITY-CRITICAL)
      u2
      (if (is-eq priority PRIORITY-HIGH)
        u4
        (if (is-eq priority PRIORITY-MEDIUM)
          u8
          (if (is-eq priority PRIORITY-LOW)
            u16 ;; Standard response
            u8 ;; Default multiplier
          )
        )
      )
    )
  )
)

;; Update active request count based on status change
(define-private (update-active-request-count (old-status uint) (new-status uint))
  (let ((current-count (var-get total-active-requests)))
    (if (and (or (is-eq old-status u0) (>= old-status STATUS-REJECTED)) 
             (and (>= new-status STATUS-PENDING) (< new-status STATUS-REJECTED)))
      ;; Activating a request (from creation or reactivation)
      (var-set total-active-requests (+ current-count u1))
      (if (and (and (>= old-status STATUS-PENDING) (< old-status STATUS-REJECTED))
               (or (>= new-status STATUS-REJECTED) (is-eq new-status STATUS-DELIVERED)))
        ;; Completing/closing a request
        (begin
          (var-set total-active-requests (- current-count u1))
          ;; Increment completed deployments if delivered
          (if (is-eq new-status STATUS-DELIVERED)
            (var-set total-completed-deployments (+ (var-get total-completed-deployments) u1))
            true
          )
        )
        ;; No change needed
        true
      )
    )
  )
)

;; Create coordination log entry
(define-private (create-log (request-id uint) (action (string-ascii 64)) (details (string-ascii 256)))
  (let ((log-id (+ (var-get log-counter) u1)))
    (var-set log-counter log-id)
    (map-set coordination-logs
      { log-id: log-id }
      {
        request-id: request-id,
        action: action,
        performed-by: tx-sender,
        timestamp: block-height,
        details: details,
        affected-parties: (list tx-sender)
      }
    )
    true
  )
)

;; ========== PUBLIC FUNCTIONS ==========

;; Submit new emergency supply request
(define-public (submit-emergency-request
    (title (string-ascii 64))
    (description (string-ascii 256))
    (priority-level uint)
    (required-quantity uint)
    (delivery-location (string-ascii 64))
    (contact-info (string-ascii 128))
    (deadline-hours uint)
    (supply-category (string-ascii 32))
    (special-requirements (list 5 (string-ascii 64)))
  )
  (begin
    ;; Validate contract state and parameters
    (asserts! (is-contract-active) ERR-CONTRACT-PAUSED)
    (asserts! (is-valid-priority priority-level) ERR-INVALID-PRIORITY)
    (asserts! (is-valid-quantity required-quantity) ERR-INSUFFICIENT-QUANTITY)
    
    ;; Generate new request ID and increment counter
    (let ((new-request-id (+ (var-get request-counter) u1))
          (deadline-block (+ block-height (* deadline-hours u6)))) ;; Approximate blocks per hour
      (var-set request-counter new-request-id)
      
      ;; Create emergency request record
      (map-set emergency-requests
        { request-id: new-request-id }
        {
          requester: tx-sender,
          title: title,
          description: description,
          priority-level: priority-level,
          status: STATUS-PENDING,
          creation-block: block-height,
          required-quantity: required-quantity,
          allocated-quantity: u0,
          delivery-location: delivery-location,
          contact-info: contact-info,
          deadline-block: deadline-block,
          supply-category: supply-category,
          special-requirements: special-requirements
        }
      )
      
      ;; Initialize deployment tracking
      (map-set deployment-tracking
        { request-id: new-request-id }
        {
          current-stage: STAGE-PLANNING,
          dispatch-block: u0,
          estimated-arrival-block: u0,
          actual-arrival-block: u0,
          delivery-confirmation: false,
          delivery-notes: "",
          deployment-coordinator: tx-sender,
          tracking-updates: (list)
        }
      )
      
      ;; Update active request count
      (update-active-request-count u0 STATUS-PENDING)
      
      ;; Create coordination log
      (create-log new-request-id "REQUEST_SUBMITTED" description)
      
      (ok new-request-id)
    )
  )
)

;; Allocate resources to emergency request
(define-public (allocate-resources
    (request-id uint)
    (supplier-ids (list 10 uint))
    (allocation-quantities (list 10 uint))
    (estimated-delivery-hours uint)
    (estimated-cost uint)
  )
  (let ((request (unwrap! (map-get? emergency-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND)))
    ;; Validate authorization and parameters
    (asserts! (is-contract-active) ERR-CONTRACT-PAUSED)
    (asserts! (or (is-eq tx-sender (get requester request)) (is-contract-owner)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status request) STATUS-PENDING) ERR-INVALID-STATUS)
    (asserts! (is-eq (len supplier-ids) (len allocation-quantities)) ERR-ALLOCATION-FAILED)
    
    ;; Calculate total allocated quantity
    (let ((total-allocated (fold + allocation-quantities u0)))
      (asserts! (>= total-allocated (get required-quantity request)) ERR-INSUFFICIENT-QUANTITY)
      
      ;; Create resource allocation record
      (map-set resource-allocations
        { request-id: request-id }
        {
          allocated-suppliers: supplier-ids,
          allocation-quantities: allocation-quantities,
          allocation-block: block-height,
          allocation-coordinator: tx-sender,
          estimated-delivery-time: estimated-delivery-hours,
          total-estimated-cost: estimated-cost,
          backup-suppliers: (list)
        }
      )
      
      ;; Update request status and allocated quantity
      (map-set emergency-requests
        { request-id: request-id }
        (merge request {
          status: STATUS-ALLOCATED,
          allocated-quantity: total-allocated
        })
      )
      
      ;; Update deployment tracking
      (map-set deployment-tracking
        { request-id: request-id }
        (merge
          (default-to 
            {
              current-stage: STAGE-PLANNING,
              dispatch-block: u0,
              estimated-arrival-block: u0,
              actual-arrival-block: u0,
              delivery-confirmation: false,
              delivery-notes: "",
              deployment-coordinator: tx-sender,
              tracking-updates: (list)
            }
            (map-get? deployment-tracking { request-id: request-id })
          )
          {
            current-stage: STAGE-PROCUREMENT,
            estimated-arrival-block: (+ block-height (* estimated-delivery-hours u6))
          }
        )
      )
      
      ;; Create coordination log
      (create-log request-id "RESOURCES_ALLOCATED" "Emergency resources allocated to qualified suppliers")
      
      (ok true)
    )
  )
)

;; Update deployment tracking status
(define-public (track-deployment
    (request-id uint)
    (new-stage uint)
    (notes (string-ascii 256))
    (estimated-arrival-update uint)
  )
  (let ((request (unwrap! (map-get? emergency-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND))
        (tracking (unwrap! (map-get? deployment-tracking { request-id: request-id }) ERR-REQUEST-NOT-FOUND)))
    ;; Validate authorization and parameters
    (asserts! (is-contract-active) ERR-CONTRACT-PAUSED)
    (asserts! (or (is-eq tx-sender (get requester request)) 
                  (is-eq tx-sender (get deployment-coordinator tracking))
                  (is-contract-owner)) ERR-UNAUTHORIZED)
    (asserts! (is-valid-stage new-stage) ERR-INVALID-STATUS)
    
    ;; Update deployment tracking
    (let ((current-updates (get tracking-updates tracking))
          (new-update { stage: new-stage, timestamp: block-height, notes: (unwrap-panic (as-max-len? notes u128)) }))
      (map-set deployment-tracking
        { request-id: request-id }
        (merge tracking {
          current-stage: new-stage,
          estimated-arrival-block: (if (> estimated-arrival-update u0) estimated-arrival-update (get estimated-arrival-block tracking)),
          actual-arrival-block: (if (>= new-stage STAGE-ARRIVED) block-height (get actual-arrival-block tracking)),
          tracking-updates: (unwrap-panic (as-max-len? (append current-updates new-update) u20))
        })
      )
    )
    
    ;; Update request status if necessary
    (let ((new-request-status 
            (if (is-eq new-stage STAGE-DISPATCH)
              STATUS-IN-TRANSIT
              (if (is-eq new-stage STAGE-DISTRIBUTED)
                STATUS-DELIVERED
                (get status request) ;; Keep current status
              )
            )))
      (if (not (is-eq new-request-status (get status request)))
        (begin
          (map-set emergency-requests
            { request-id: request-id }
            (merge request { status: new-request-status })
          )
          ;; Update active request count if status changed significantly
          (update-active-request-count (get status request) new-request-status)
        )
        true
      )
    )
    
    ;; Create coordination log
    (create-log request-id "DEPLOYMENT_UPDATED" notes)
    
    (ok true)
  )
)

;; Update emergency request status
(define-public (update-request-status (request-id uint) (new-status uint))
  (let ((request (unwrap! (map-get? emergency-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND)))
    ;; Validate authorization and parameters
    (asserts! (is-contract-active) ERR-CONTRACT-PAUSED)
    (asserts! (or (is-eq tx-sender (get requester request)) (is-contract-owner)) ERR-UNAUTHORIZED)
    (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)
    
    ;; Update request status
    (let ((old-status (get status request)))
      (map-set emergency-requests
        { request-id: request-id }
        (merge request { status: new-status })
      )
      
      ;; Update active request count
      (update-active-request-count old-status new-status)
      
      ;; Create coordination log
      (create-log request-id "STATUS_UPDATED" "Emergency request status updated by coordinator")
      
      (ok true)
    )
  )
)

;; Generate emergency response performance report (simplified version)
(define-public (generate-response-report (request-id uint))
  (let ((request (unwrap! (map-get? emergency-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND)))
    ;; Validate authorization
    (asserts! (is-contract-active) ERR-CONTRACT-PAUSED)
    (asserts! (or (is-eq tx-sender (get requester request)) (is-contract-owner)) ERR-UNAUTHORIZED)
    
    ;; Store basic performance metrics
    (map-set response-metrics
      { request-id: request-id }
      {
        request-to-approval-time: u0,
        approval-to-allocation-time: u0,
        allocation-to-dispatch-time: u0,
        dispatch-to-delivery-time: u0,
        total-response-time: (- block-height (get creation-block request)),
        efficiency-score: u75, ;; Default efficiency score
        quality-rating: u3 ;; Default quality rating
      }
    )
    
    ;; Create coordination log and return success
    (begin
      (create-log request-id "REPORT_GENERATED" "Performance report generated for emergency response")
      (ok true)
    )
  )
)

;; ========== READ-ONLY FUNCTIONS ==========

;; Get comprehensive emergency request information
(define-read-only (get-request-info (request-id uint))
  (let ((request (map-get? emergency-requests { request-id: request-id }))
        (allocation (map-get? resource-allocations { request-id: request-id }))
        (tracking (map-get? deployment-tracking { request-id: request-id }))
        (metrics (map-get? response-metrics { request-id: request-id })))
    {
      request: request,
      allocation: allocation,
      tracking: tracking,
      metrics: metrics
    }
  )
)

;; Get contract statistics and status
(define-read-only (get-contract-stats)
  {
    total-requests: (var-get request-counter),
    active-requests: (var-get total-active-requests),
    completed-deployments: (var-get total-completed-deployments),
    contract-paused: (var-get contract-paused),
    contract-owner: (var-get contract-owner)
  }
)

;; Get coordination logs for audit trail
(define-read-only (get-coordination-logs (request-id uint))
  ;; This would typically return filtered logs, but Clarity doesn't have built-in filtering
  ;; In a real implementation, you might maintain separate maps or use indexing
  (ok "Coordination logs available through separate queries")
)

;; Get emergency requests by priority level
(define-read-only (get-requests-by-priority (priority uint))
  ;; Similar limitation - would need separate indexing in real implementation
  (ok "Priority-based request filtering requires separate indexing")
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
