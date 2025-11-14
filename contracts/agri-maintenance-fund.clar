;; Agricultural Equipment Maintenance Fund Contract
;; A decentralized collective funding system for agricultural equipment maintenance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-campaign-closed (err u105))
(define-constant err-campaign-active (err u106))
(define-constant err-goal-not-met (err u107))
(define-constant err-deadline-passed (err u108))
(define-constant err-deadline-not-passed (err u109))
(define-constant err-insufficient-funds (err u110))
(define-constant err-already-disbursed (err u111))
(define-constant err-invalid-status (err u112))
(define-constant err-equipment-in-use (err u113))

;; Data Variables
(define-data-var admin principal contract-owner)
(define-data-var equipment-nonce uint u0)
(define-data-var campaign-nonce uint u0)
(define-data-var maintenance-nonce uint u0)
(define-data-var total-equipment-registered uint u0)
(define-data-var total-campaigns-created uint u0)
(define-data-var total-funds-raised uint u0)
(define-data-var total-funds-disbursed uint u0)
(define-data-var minimum-contribution uint u1000000) ;; 1 STX in micro-STX
(define-data-var platform-fee-percentage uint u2) ;; 2% platform fee

;; Equipment status types
(define-constant status-active u1)
(define-constant status-maintenance u2)
(define-constant status-retired u3)

;; Campaign status types
(define-constant campaign-active u1)
(define-constant campaign-funded u2)
(define-constant campaign-completed u3)
(define-constant campaign-cancelled u4)

;; Data Maps

;; Equipment Registry
(define-map equipment
  { equipment-id: uint }
  {
    owner: principal,
    equipment-type: (string-ascii 50),
    equipment-name: (string-ascii 100),
    registration-date: uint,
    last-maintenance-date: uint,
    next-maintenance-due: uint,
    total-maintenance-cost: uint,
    status: uint,
    active-campaigns: uint
  }
)

;; Maintenance Campaigns
(define-map campaigns
  { campaign-id: uint }
  {
    equipment-id: uint,
    creator: principal,
    funding-goal: uint,
    current-funding: uint,
    deadline: uint,
    created-at: uint,
    status: uint,
    disbursed: bool,
    disbursement-recipient: (optional principal),
    total-contributors: uint,
    description: (string-ascii 200)
  }
)

;; Individual Contributions
(define-map contributions
  { campaign-id: uint, contributor: principal }
  {
    amount: uint,
    timestamp: uint,
    refunded: bool
  }
)

;; Maintenance History
(define-map maintenance-records
  { maintenance-id: uint }
  {
    equipment-id: uint,
    campaign-id: uint,
    performed-by: principal,
    completion-date: uint,
    actual-cost: uint,
    description: (string-ascii 200),
    verified: bool
  }
)

;; Equipment owner lookup
(define-map owner-equipment-count
  { owner: principal }
  { count: uint }
)

;; Contributor statistics
(define-map contributor-stats
  { contributor: principal }
  {
    total-contributed: uint,
    campaigns-supported: uint,
    last-contribution: uint
  }
)

;; Campaign contributors list (for refunds)
(define-map campaign-contributors
  { campaign-id: uint, index: uint }
  { contributor: principal }
)

;; Read-Only Functions

(define-read-only (get-admin)
  (ok (var-get admin))
)

(define-read-only (get-equipment-details (equipment-id uint))
  (ok (map-get? equipment { equipment-id: equipment-id }))
)

(define-read-only (get-campaign-details (campaign-id uint))
  (ok (map-get? campaigns { campaign-id: campaign-id }))
)

(define-read-only (get-contribution (campaign-id uint) (contributor principal))
  (ok (map-get? contributions { campaign-id: campaign-id, contributor: contributor }))
)

(define-read-only (get-maintenance-record (maintenance-id uint))
  (ok (map-get? maintenance-records { maintenance-id: maintenance-id }))
)

(define-read-only (get-contributor-statistics (contributor principal))
  (ok (map-get? contributor-stats { contributor: contributor }))
)

(define-read-only (get-system-statistics)
  (ok {
    total-equipment: (var-get total-equipment-registered),
    total-campaigns: (var-get total-campaigns-created),
    total-raised: (var-get total-funds-raised),
    total-disbursed: (var-get total-funds-disbursed),
    minimum-contribution: (var-get minimum-contribution),
    platform-fee: (var-get platform-fee-percentage)
  })
)

(define-read-only (get-owner-equipment-count (owner principal))
  (ok (default-to { count: u0 } (map-get? owner-equipment-count { owner: owner })))
)

(define-read-only (calculate-platform-fee (amount uint))
  (ok (/ (* amount (var-get platform-fee-percentage)) u100))
)

(define-read-only (is-campaign-deadline-passed (campaign-id uint) (current-block uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    campaign (ok (>= current-block (get deadline campaign)))
    (err err-not-found)
  )
)

;; Public Functions

;; Administrative Functions

(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) err-owner-only)
    (var-set admin new-admin)
    (ok true)
  )
)

(define-public (update-minimum-contribution (new-minimum uint))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) err-owner-only)
    (asserts! (> new-minimum u0) err-invalid-amount)
    (var-set minimum-contribution new-minimum)
    (ok true)
  )
)

(define-public (update-platform-fee (new-fee-percentage uint))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) err-owner-only)
    (asserts! (<= new-fee-percentage u10) err-invalid-amount) ;; Max 10%
    (var-set platform-fee-percentage new-fee-percentage)
    (ok true)
  )
)

;; Equipment Management Functions

(define-public (register-equipment 
    (equipment-type (string-ascii 50))
    (equipment-name (string-ascii 100))
    (next-maintenance-blocks uint))
  (let
    (
      (new-equipment-id (+ (var-get equipment-nonce) u1))
      (owner-count (default-to { count: u0 } (map-get? owner-equipment-count { owner: tx-sender })))
    )
    (map-set equipment
      { equipment-id: new-equipment-id }
      {
        owner: tx-sender,
        equipment-type: equipment-type,
        equipment-name: equipment-name,
        registration-date: stacks-block-height,
        last-maintenance-date: stacks-block-height,
        next-maintenance-due: (+ stacks-block-height next-maintenance-blocks),
        total-maintenance-cost: u0,
        status: status-active,
        active-campaigns: u0
      }
    )
    (map-set owner-equipment-count
      { owner: tx-sender }
      { count: (+ (get count owner-count) u1) }
    )
    (var-set equipment-nonce new-equipment-id)
    (var-set total-equipment-registered (+ (var-get total-equipment-registered) u1))
    (ok new-equipment-id)
  )
)

(define-public (update-equipment-status (equipment-id uint) (new-status uint))
  (let
    (
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner equipment-data)) err-unauthorized)
    (asserts! (or (is-eq new-status status-active) 
                   (is-eq new-status status-maintenance) 
                   (is-eq new-status status-retired)) 
              err-invalid-status)
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { status: new-status })
    )
    (ok true)
  )
)

(define-public (update-next-maintenance (equipment-id uint) (blocks-until-due uint))
  (let
    (
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner equipment-data)) err-unauthorized)
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { next-maintenance-due: (+ stacks-block-height blocks-until-due) })
    )
    (ok true)
  )
)

;; Campaign Management Functions

(define-public (create-maintenance-campaign
    (equipment-id uint)
    (funding-goal uint)
    (deadline-blocks uint)
    (description (string-ascii 200)))
  (let
    (
      (new-campaign-id (+ (var-get campaign-nonce) u1))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner equipment-data)) err-unauthorized)
    (asserts! (> funding-goal u0) err-invalid-amount)
    (asserts! (> deadline-blocks u0) err-invalid-amount)
    (map-set campaigns
      { campaign-id: new-campaign-id }
      {
        equipment-id: equipment-id,
        creator: tx-sender,
        funding-goal: funding-goal,
        current-funding: u0,
        deadline: (+ stacks-block-height deadline-blocks),
        created-at: stacks-block-height,
        status: campaign-active,
        disbursed: false,
        disbursement-recipient: none,
        total-contributors: u0,
        description: description
      }
    )
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { active-campaigns: (+ (get active-campaigns equipment-data) u1) })
    )
    (var-set campaign-nonce new-campaign-id)
    (var-set total-campaigns-created (+ (var-get total-campaigns-created) u1))
    (ok new-campaign-id)
  )
)

(define-public (contribute-to-campaign (campaign-id uint) (amount uint))
  (let
    (
      (campaign-data (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (existing-contribution (map-get? contributions { campaign-id: campaign-id, contributor: tx-sender }))
      (contributor-data (default-to 
        { total-contributed: u0, campaigns-supported: u0, last-contribution: u0 }
        (map-get? contributor-stats { contributor: tx-sender })))
    )
    (asserts! (is-eq (get status campaign-data) campaign-active) err-campaign-closed)
    (asserts! (< stacks-block-height (get deadline campaign-data)) err-deadline-passed)
    (asserts! (>= amount (var-get minimum-contribution)) err-invalid-amount)
    
    ;; Transfer funds to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update or create contribution record
    (match existing-contribution
      existing-contrib
      (map-set contributions
        { campaign-id: campaign-id, contributor: tx-sender }
        {
          amount: (+ (get amount existing-contrib) amount),
          timestamp: stacks-block-height,
          refunded: false
        }
      )
      (begin
        (map-set contributions
          { campaign-id: campaign-id, contributor: tx-sender }
          {
            amount: amount,
            timestamp: stacks-block-height,
            refunded: false
          }
        )
        (map-set campaign-contributors
          { campaign-id: campaign-id, index: (get total-contributors campaign-data) }
          { contributor: tx-sender }
        )
        (map-set campaigns
          { campaign-id: campaign-id }
          (merge campaign-data { total-contributors: (+ (get total-contributors campaign-data) u1) })
        )
      )
    )
    
    ;; Update campaign funding
    (let
      (
        (updated-campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
        (new-funding (+ (get current-funding updated-campaign) amount))
      )
      (map-set campaigns
        { campaign-id: campaign-id }
        (merge updated-campaign { 
          current-funding: new-funding,
          status: (if (>= new-funding (get funding-goal updated-campaign)) campaign-funded campaign-active)
        })
      )
    )
    
    ;; Update contributor statistics
    (map-set contributor-stats
      { contributor: tx-sender }
      {
        total-contributed: (+ (get total-contributed contributor-data) amount),
        campaigns-supported: (if (is-none existing-contribution) 
                                 (+ (get campaigns-supported contributor-data) u1)
                                 (get campaigns-supported contributor-data)),
        last-contribution: stacks-block-height
      }
    )
    
    (var-set total-funds-raised (+ (var-get total-funds-raised) amount))
    (ok true)
  )
)

(define-public (close-campaign (campaign-id uint))
  (let
    (
      (campaign-data (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: (get equipment-id campaign-data) }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator campaign-data)) err-unauthorized)
    (asserts! (or (is-eq (get status campaign-data) campaign-active)
                   (is-eq (get status campaign-data) campaign-funded)) err-campaign-closed)
    (asserts! (>= stacks-block-height (get deadline campaign-data)) err-deadline-not-passed)
    (asserts! (>= (get current-funding campaign-data) (get funding-goal campaign-data)) err-goal-not-met)
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign-data { status: campaign-funded })
    )
    (ok true)
  )
)

(define-public (cancel-campaign (campaign-id uint))
  (let
    (
      (campaign-data (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: (get equipment-id campaign-data) }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator campaign-data)) err-unauthorized)
    (asserts! (is-eq (get status campaign-data) campaign-active) err-campaign-closed)
    (asserts! (>= stacks-block-height (get deadline campaign-data)) err-deadline-not-passed)
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign-data { status: campaign-cancelled })
    )
    
    (map-set equipment
      { equipment-id: (get equipment-id campaign-data) }
      (merge equipment-data { active-campaigns: (- (get active-campaigns equipment-data) u1) })
    )
    
    (ok true)
  )
)

(define-public (request-refund (campaign-id uint))
  (let
    (
      (campaign-data (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (contribution-data (unwrap! (map-get? contributions { campaign-id: campaign-id, contributor: tx-sender }) err-not-found))
    )
    (asserts! (is-eq (get status campaign-data) campaign-cancelled) err-campaign-active)
    (asserts! (not (get refunded contribution-data)) err-already-disbursed)
    
    ;; Transfer refund to contributor
    (try! (as-contract (stx-transfer? (get amount contribution-data) tx-sender tx-sender)))
    
    (map-set contributions
      { campaign-id: campaign-id, contributor: tx-sender }
      (merge contribution-data { refunded: true })
    )
    
    (ok true)
  )
)

;; Maintenance and Disbursement Functions

(define-public (request-disbursement (campaign-id uint) (recipient principal))
  (let
    (
      (campaign-data (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: (get equipment-id campaign-data) }) err-not-found))
      (platform-fee (/ (* (get current-funding campaign-data) (var-get platform-fee-percentage)) u100))
      (disbursement-amount (- (get current-funding campaign-data) platform-fee))
    )
    (asserts! (is-eq tx-sender (get creator campaign-data)) err-unauthorized)
    (asserts! (is-eq (get status campaign-data) campaign-funded) err-invalid-status)
    (asserts! (not (get disbursed campaign-data)) err-already-disbursed)
    
    ;; Transfer funds to recipient
    (try! (as-contract (stx-transfer? disbursement-amount tx-sender recipient)))
    
    ;; Transfer platform fee to admin
    (try! (as-contract (stx-transfer? platform-fee tx-sender (var-get admin))))
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign-data { 
        disbursed: true,
        disbursement-recipient: (some recipient),
        status: campaign-completed
      })
    )
    
    (map-set equipment
      { equipment-id: (get equipment-id campaign-data) }
      (merge equipment-data { 
        active-campaigns: (- (get active-campaigns equipment-data) u1),
        total-maintenance-cost: (+ (get total-maintenance-cost equipment-data) disbursement-amount)
      })
    )
    
    (var-set total-funds-disbursed (+ (var-get total-funds-disbursed) disbursement-amount))
    (ok true)
  )
)

(define-public (record-maintenance-completion
    (equipment-id uint)
    (campaign-id uint)
    (actual-cost uint)
    (description (string-ascii 200)))
  (let
    (
      (new-maintenance-id (+ (var-get maintenance-nonce) u1))
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
      (campaign-data (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner equipment-data)) err-unauthorized)
    (asserts! (is-eq (get status campaign-data) campaign-completed) err-invalid-status)
    
    (map-set maintenance-records
      { maintenance-id: new-maintenance-id }
      {
        equipment-id: equipment-id,
        campaign-id: campaign-id,
        performed-by: tx-sender,
        completion-date: stacks-block-height,
        actual-cost: actual-cost,
        description: description,
        verified: false
      }
    )
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { 
        last-maintenance-date: stacks-block-height,
        status: status-active
      })
    )
    
    (var-set maintenance-nonce new-maintenance-id)
    (ok new-maintenance-id)
  )
)

(define-public (verify-maintenance (maintenance-id uint))
  (let
    (
      (maintenance-data (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (var-get admin)) err-owner-only)
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge maintenance-data { verified: true })
    )
    (ok true)
  )
)

;; Emergency withdrawal (admin only)
(define-public (emergency-withdraw (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) err-owner-only)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (ok true)
  )
)

;; title: agri-maintenance-fund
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

