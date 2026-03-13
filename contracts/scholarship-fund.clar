;; Decentralized Scholarship Fund Smart Contract
;; Community-funded scholarships with milestone-based vesting

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-invalid-milestone (err u107))
(define-constant err-already-disbursed (err u108))
(define-constant err-scholarship-inactive (err u109))
(define-constant err-invalid-params (err u110))

;; Data Variables
(define-data-var scholarship-id-nonce uint u0)
(define-data-var application-id-nonce uint u0)
(define-data-var total-pool-balance uint u0)

;; Data Maps
(define-map donors principal uint)

(define-map scholarships
  uint
  {
    creator: principal,
    name: (string-ascii 100),
    description: (string-ascii 500),
    total-amount: uint,
    amount-per-milestone: uint,
    total-milestones: uint,
    funded-amount: uint,
    disbursed-amount: uint,
    active: bool,
    created-at: uint
  }
)

(define-map applications
  uint
  {
    scholarship-id: uint,
    applicant: principal,
    statement: (string-ascii 500),
    status: (string-ascii 20),
    approved-at: uint,
    milestones-completed: uint,
    total-received: uint,
    created-at: uint
  }
)

(define-map milestone-records
  { application-id: uint, milestone-number: uint }
  {
    verified: bool,
    verified-at: uint,
    verified-by: principal,
    disbursed: bool,
    disbursed-amount: uint
  }
)

(define-map scholarship-recipients
  { scholarship-id: uint, recipient: principal }
  { application-id: uint, active: bool }
)

(define-map applicant-scholarships
  { applicant: principal, scholarship-id: uint }
  { application-id: uint, exists: bool }
)

;; Read-only functions
(define-read-only (get-scholarship (scholarship-id uint))
  (map-get? scholarships scholarship-id)
)

(define-read-only (get-application (application-id uint))
  (map-get? applications application-id)
)

(define-read-only (get-milestone-record (application-id uint) (milestone-number uint))
  (map-get? milestone-records { application-id: application-id, milestone-number: milestone-number })
)

(define-read-only (get-donor-contribution (donor principal))
  (default-to u0 (map-get? donors donor))
)

(define-read-only (get-total-pool-balance)
  (var-get total-pool-balance)
)

(define-read-only (get-scholarship-count)
  (var-get scholarship-id-nonce)
)

(define-read-only (get-application-count)
  (var-get application-id-nonce)
)

(define-read-only (has-applied (applicant principal) (scholarship-id uint))
  (default-to false 
    (get exists (map-get? applicant-scholarships { applicant: applicant, scholarship-id: scholarship-id }))
  )
)

(define-read-only (get-recipient-application (scholarship-id uint) (recipient principal))
  (map-get? scholarship-recipients { scholarship-id: scholarship-id, recipient: recipient })
)

;; Public functions

;; Donate to the scholarship pool
(define-public (donate (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set donors tx-sender 
      (+ (get-donor-contribution tx-sender) amount)
    )
    (var-set total-pool-balance (+ (var-get total-pool-balance) amount))
    (ok amount)
  )
)

;; Create a new scholarship
(define-public (create-scholarship 
  (name (string-ascii 100))
  (description (string-ascii 500))
  (total-amount uint)
  (total-milestones uint)
)
  (let
    (
      (new-scholarship-id (+ (var-get scholarship-id-nonce) u1))
      (amount-per-milestone (/ total-amount total-milestones))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> total-amount u0) err-invalid-amount)
    (asserts! (> total-milestones u0) err-invalid-params)
    (asserts! (<= total-amount (var-get total-pool-balance)) err-insufficient-balance)
    
    (map-set scholarships new-scholarship-id
      {
        creator: tx-sender,
        name: name,
        description: description,
        total-amount: total-amount,
        amount-per-milestone: amount-per-milestone,
        total-milestones: total-milestones,
        funded-amount: total-amount,
        disbursed-amount: u0,
        active: true,
        created-at: stacks-block-height
      }
    )
    
    (var-set total-pool-balance (- (var-get total-pool-balance) total-amount))
    (var-set scholarship-id-nonce new-scholarship-id)
    (ok new-scholarship-id)
  )
)

;; Submit scholarship application
(define-public (submit-application
  (scholarship-id uint)
  (statement (string-ascii 500))
)
  (let
    (
      (new-application-id (+ (var-get application-id-nonce) u1))
      (scholarship (unwrap! (get-scholarship scholarship-id) err-not-found))
    )
    (asserts! (get active scholarship) err-scholarship-inactive)
    (asserts! (not (has-applied tx-sender scholarship-id)) err-already-exists)
    
    (map-set applications new-application-id
      {
        scholarship-id: scholarship-id,
        applicant: tx-sender,
        statement: statement,
        status: "pending",
        approved-at: u0,
        milestones-completed: u0,
        total-received: u0,
        created-at: stacks-block-height
      }
    )
    
    (map-set applicant-scholarships 
      { applicant: tx-sender, scholarship-id: scholarship-id }
      { application-id: new-application-id, exists: true }
    )
    
    (var-set application-id-nonce new-application-id)
    (ok new-application-id)
  )
)

;; Approve application
(define-public (approve-application (application-id uint))
  (let
    (
      (application (unwrap! (get-application application-id) err-not-found))
      (scholarship-id (get scholarship-id application))
      (applicant (get applicant application))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status application) "pending") err-invalid-status)
    
    (map-set applications application-id
      (merge application {
        status: "approved",
        approved-at: stacks-block-height
      })
    )
    
    (map-set scholarship-recipients
      { scholarship-id: scholarship-id, recipient: applicant }
      { application-id: application-id, active: true }
    )
    
    (ok true)
  )
)

;; Reject application
(define-public (reject-application (application-id uint))
  (let
    (
      (application (unwrap! (get-application application-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status application) "pending") err-invalid-status)
    
    (map-set applications application-id
      (merge application { status: "rejected" })
    )
    
    (ok true)
  )
)

;; Verify milestone completion
(define-public (verify-milestone (application-id uint) (milestone-number uint))
  (let
    (
      (application (unwrap! (get-application application-id) err-not-found))
      (scholarship (unwrap! (get-scholarship (get scholarship-id application)) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status application) "approved") err-invalid-status)
    (asserts! (<= milestone-number (get total-milestones scholarship)) err-invalid-milestone)
    (asserts! (is-eq milestone-number (+ (get milestones-completed application) u1)) err-invalid-milestone)
    
    (map-set milestone-records
      { application-id: application-id, milestone-number: milestone-number }
      {
        verified: true,
        verified-at: stacks-block-height,
        verified-by: tx-sender,
        disbursed: false,
        disbursed-amount: u0
      }
    )
    
    (map-set applications application-id
      (merge application {
        milestones-completed: milestone-number
      })
    )
    
    (ok true)
  )
)

;; Disburse funds for completed milestone
(define-public (disburse-milestone-funds (application-id uint) (milestone-number uint))
  (let
    (
      (application (unwrap! (get-application application-id) err-not-found))
      (scholarship (unwrap! (get-scholarship (get scholarship-id application)) err-not-found))
      (milestone (unwrap! (get-milestone-record application-id milestone-number) err-not-found))
      (disbursement-amount (get amount-per-milestone scholarship))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get verified milestone) err-invalid-status)
    (asserts! (not (get disbursed milestone)) err-already-disbursed)
    
    (try! (as-contract (stx-transfer? disbursement-amount tx-sender (get applicant application))))
    
    (map-set milestone-records
      { application-id: application-id, milestone-number: milestone-number }
      (merge milestone {
        disbursed: true,
        disbursed-amount: disbursement-amount
      })
    )
    
    (map-set applications application-id
      (merge application {
        total-received: (+ (get total-received application) disbursement-amount)
      })
    )
    
    (map-set scholarships (get scholarship-id application)
      (merge scholarship {
        disbursed-amount: (+ (get disbursed-amount scholarship) disbursement-amount)
      })
    )
    
    (ok disbursement-amount)
  )
)

;; Deactivate scholarship
(define-public (deactivate-scholarship (scholarship-id uint))
  (let
    (
      (scholarship (unwrap! (get-scholarship scholarship-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get active scholarship) err-invalid-status)
    
    (map-set scholarships scholarship-id
      (merge scholarship { active: false })
    )
    
    (ok true)
  )
)

;; Reactivate scholarship
(define-public (reactivate-scholarship (scholarship-id uint))
  (let
    (
      (scholarship (unwrap! (get-scholarship scholarship-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (get active scholarship)) err-invalid-status)
    
    (map-set scholarships scholarship-id
      (merge scholarship { active: true })
    )
    
    (ok true)
  )
)

;; Withdraw remaining funds (owner only, emergency use)
(define-public (emergency-withdraw (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (var-get total-pool-balance)) err-insufficient-balance)
    (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
    (var-set total-pool-balance (- (var-get total-pool-balance) amount))
    (ok amount)
  )
)

;; Update application status to completed
(define-public (mark-application-complete (application-id uint))
  (let
    (
      (application (unwrap! (get-application application-id) err-not-found))
      (scholarship (unwrap! (get-scholarship (get scholarship-id application)) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status application) "approved") err-invalid-status)
    (asserts! (is-eq (get milestones-completed application) (get total-milestones scholarship)) err-invalid-milestone)
    
    (map-set applications application-id
      (merge application { status: "completed" })
    )
    
    (ok true)
  )
)

;; title: scholarship-fund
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

