;; Medical Record Management Smart Contract
;; Secure medical record storage and access control system

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u300))
(define-constant ERR_RECORD_NOT_FOUND (err u301))
(define-constant ERR_INVALID_PATIENT (err u302))
(define-constant ERR_ACCESS_DENIED (err u303))
(define-constant ERR_PROVIDER_NOT_VERIFIED (err u304))
(define-constant ERR_EMERGENCY_ACCESS_DENIED (err u305))
(define-constant ERR_RECORD_ALREADY_EXISTS (err u306))
(define-constant ERR_INVALID_PERMISSIONS (err u307))
(define-constant ERR_AUDIT_FAILED (err u308))
(define-constant ERR_ENCRYPTION_FAILED (err u309))

;; Data Variables
(define-data-var record-id-nonce uint u0)
(define-data-var emergency-access-period uint u8760) ;; ~1 year in blocks
(define-data-var contract-paused bool false)
(define-data-var minimum-provider-stake uint u1000000) ;; 1 STX

;; Data Structures
(define-map medical-records
  { record-id: uint }
  {
    patient: principal,
    record-hash: (buff 32),
    record-type: (string-ascii 50),
    created-date: uint,
    last-updated: uint,
    provider: principal,
    encrypted-data: (buff 1024),
    version: uint,
    is-active: bool,
    confidentiality-level: (string-ascii 20)
  }
)

(define-map patient-profiles
  { patient: principal }
  {
    first-name-hash: (buff 32),
    last-name-hash: (buff 32),
    date-of-birth-hash: (buff 32),
    emergency-contact: (optional principal),
    insurance-provider: (optional principal),
    medical-conditions: (list 20 (string-ascii 50)),
    allergies: (list 10 (string-ascii 50)),
    medications: (list 30 (string-ascii 100)),
    registration-date: uint,
    last-activity: uint
  }
)

(define-map healthcare-providers
  { provider: principal }
  {
    license-number-hash: (buff 32),
    specialty: (string-ascii 50),
    verification-status: (string-ascii 20),
    verification-date: uint,
    stake-amount: uint,
    reputation-score: uint,
    total-records-managed: uint,
    institution: (optional (string-utf8 128))
  }
)

(define-map access-permissions
  { record-id: uint, accessor: principal }
  {
    permission-level: (string-ascii 20),
    granted-by: principal,
    granted-date: uint,
    expiry-date: (optional uint),
    access-purpose: (string-utf8 256),
    conditions: (optional (string-utf8 512))
  }
)

(define-map audit-trail
  { record-id: uint, access-id: uint }
  {
    accessor: principal,
    access-type: (string-ascii 30),
    access-date: uint,
    ip-hash: (optional (buff 32)),
    device-fingerprint: (optional (buff 32)),
    purpose: (string-utf8 256),
    duration: (optional uint)
  }
)

(define-map emergency-access-logs
  { patient: principal, emergency-id: uint }
  {
    accessor: principal,
    access-date: uint,
    emergency-type: (string-ascii 50),
    justification: (string-utf8 512),
    hospital: (optional principal),
    verified: bool,
    verification-date: (optional uint)
  }
)

(define-map patient-record-index
  { patient: principal }
  { record-ids: (list 100 uint) }
)

(define-map record-sharing-consents
  { patient: principal, consent-id: uint }
  {
    authorized-parties: (list 20 principal),
    data-categories: (list 10 (string-ascii 30)),
    purpose: (string-utf8 256),
    consent-date: uint,
    expiry-date: (optional uint),
    revocable: bool,
    status: (string-ascii 20)
  }
)

;; Read-only functions
(define-read-only (get-medical-record (record-id uint))
  (map-get? medical-records { record-id: record-id })
)

(define-read-only (get-patient-profile (patient principal))
  (map-get? patient-profiles { patient: patient })
)

(define-read-only (get-healthcare-provider (provider principal))
  (map-get? healthcare-providers { provider: provider })
)

(define-read-only (get-access-permission (record-id uint) (accessor principal))
  (map-get? access-permissions { record-id: record-id, accessor: accessor })
)

(define-read-only (get-patient-records (patient principal))
  (default-to
    { record-ids: (list) }
    (map-get? patient-record-index { patient: patient })
  )
)

(define-read-only (can-access-record (record-id uint) (accessor principal))
  (let (
    (record-info (get-medical-record record-id))
    (permission (get-access-permission record-id accessor))
  )
  (match record-info
    record
      (or
        ;; Patient can always access their own records
        (is-eq accessor (get patient record))
        ;; Provider who created the record can access
        (is-eq accessor (get provider record))
        ;; Check explicit permissions
        (match permission
          perm
            (and
              (is-eq (get permission-level perm) "read")
              (or
                (is-none (get expiry-date perm))
                (< block-height (unwrap-panic (get expiry-date perm)))
              )
            )
          false
        )
      )
    false
  )
  )
)

(define-read-only (is-provider-verified (provider principal))
  (match (get-healthcare-provider provider)
    provider-info
      (is-eq (get verification-status provider-info) "verified")
    false
  )
)

(define-read-only (get-current-record-id)
  (var-get record-id-nonce)
)

;; Private functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (increment-record-id)
  (let (
    (current-id (var-get record-id-nonce))
    (new-id (+ current-id u1))
  )
  (var-set record-id-nonce new-id)
  new-id
  )
)

(define-private (add-to-patient-index (patient principal) (record-id uint))
  (let (
    (current-records (get record-ids (get-patient-records patient)))
    (updated-records (unwrap-panic (as-max-len? (append current-records record-id) u100)))
  )
  (map-set patient-record-index
    { patient: patient }
    { record-ids: updated-records }
  )
  )
)

(define-private (log-access (record-id uint) (access-type (string-ascii 30)) (purpose (string-utf8 256)))
  (let (
    (access-id (+ (get-current-record-id) u1000000)) ;; Simple access ID generation
  )
  (map-set audit-trail
    { record-id: record-id, access-id: access-id }
    {
      accessor: tx-sender,
      access-type: access-type,
      access-date: block-height,
      ip-hash: none,
      device-fingerprint: none,
      purpose: purpose,
      duration: none
    }
  )
  true
  )
)

;; Public functions
(define-public (register-patient
  (first-name-hash (buff 32))
  (last-name-hash (buff 32))
  (date-of-birth-hash (buff 32))
  (emergency-contact (optional principal))
  (insurance-provider (optional principal))
  )
  (begin
  (asserts! (not (var-get contract-paused)) (err u999))
  (asserts! (is-none (get-patient-profile tx-sender)) (err u310))
  
  (map-set patient-profiles
    { patient: tx-sender }
    {
      first-name-hash: first-name-hash,
      last-name-hash: last-name-hash,
      date-of-birth-hash: date-of-birth-hash,
      emergency-contact: emergency-contact,
      insurance-provider: insurance-provider,
      medical-conditions: (list),
      allergies: (list),
      medications: (list),
      registration-date: block-height,
      last-activity: block-height
    }
  )
  
  (ok true)
  )
)

(define-public (register-healthcare-provider
  (license-number-hash (buff 32))
  (specialty (string-ascii 50))
  (institution (optional (string-utf8 128)))
  )
  (let (
    (stake-amount (var-get minimum-provider-stake))
  )
  (asserts! (not (var-get contract-paused)) (err u999))
  (asserts! (>= (stx-get-balance tx-sender) stake-amount) (err u311))
  
  ;; Transfer stake
  (try! (stx-transfer? stake-amount tx-sender CONTRACT_OWNER))
  
  (map-set healthcare-providers
    { provider: tx-sender }
    {
      license-number-hash: license-number-hash,
      specialty: specialty,
      verification-status: "pending",
      verification-date: u0,
      stake-amount: stake-amount,
      reputation-score: u100,
      total-records-managed: u0,
      institution: institution
    }
  )
  
  (ok true)
  )
)

(define-public (create-medical-record
  (patient principal)
  (record-hash (buff 32))
  (record-type (string-ascii 50))
  (encrypted-data (buff 1024))
  (confidentiality-level (string-ascii 20))
  )
  (let (
    (record-id (increment-record-id))
  )
  (asserts! (not (var-get contract-paused)) (err u999))
  (asserts! (is-provider-verified tx-sender) ERR_PROVIDER_NOT_VERIFIED)
  (asserts! (is-some (get-patient-profile patient)) ERR_INVALID_PATIENT)
  
  ;; Create the medical record
  (map-set medical-records
    { record-id: record-id }
    {
      patient: patient,
      record-hash: record-hash,
      record-type: record-type,
      created-date: block-height,
      last-updated: block-height,
      provider: tx-sender,
      encrypted-data: encrypted-data,
      version: u1,
      is-active: true,
      confidentiality-level: confidentiality-level
    }
  )
  
  ;; Add to patient index
  (add-to-patient-index patient record-id)
  
  ;; Log the creation
  (log-access record-id "create" u"Medical record created")
  
  ;; Update provider stats
  (match (get-healthcare-provider tx-sender)
    provider-info
      (map-set healthcare-providers
        { provider: tx-sender }
        (merge provider-info {
          total-records-managed: (+ (get total-records-managed provider-info) u1)
        })
      )
    false
  )
  
  (ok record-id)
  )
)

(define-public (grant-access
  (record-id uint)
  (accessor principal)
  (permission-level (string-ascii 20))
  (expiry-blocks (optional uint))
  (access-purpose (string-utf8 256))
  )
  (let (
    (record-info (unwrap! (get-medical-record record-id) ERR_RECORD_NOT_FOUND))
    (expiry-date (match expiry-blocks
      blocks (some (+ block-height blocks))
      none
    ))
  )
  (asserts! (is-eq tx-sender (get patient record-info)) ERR_NOT_AUTHORIZED)
  (asserts! (is-provider-verified accessor) ERR_PROVIDER_NOT_VERIFIED)
  
  (map-set access-permissions
    { record-id: record-id, accessor: accessor }
    {
      permission-level: permission-level,
      granted-by: tx-sender,
      granted-date: block-height,
      expiry-date: expiry-date,
      access-purpose: access-purpose,
      conditions: none
    }
  )
  
  (log-access record-id "grant-access" access-purpose)
  
  (ok true)
  )
)

(define-public (access-medical-record
  (record-id uint)
  (access-purpose (string-utf8 256))
  )
  (let (
    (record-info (unwrap! (get-medical-record record-id) ERR_RECORD_NOT_FOUND))
  )
  (asserts! (can-access-record record-id tx-sender) ERR_ACCESS_DENIED)
  
  ;; Log the access
  (log-access record-id "read" access-purpose)
  
  ;; Return the record (in a real implementation, this would return decrypted data)
  (ok record-info)
  )
)

(define-public (update-medical-record
  (record-id uint)
  (new-record-hash (buff 32))
  (new-encrypted-data (buff 1024))
  (update-reason (string-utf8 256))
  )
  (let (
    (record-info (unwrap! (get-medical-record record-id) ERR_RECORD_NOT_FOUND))
  )
  (asserts! (is-eq tx-sender (get provider record-info)) ERR_NOT_AUTHORIZED)
  (asserts! (get is-active record-info) (err u312))
  
  ;; Update the record
  (map-set medical-records
    { record-id: record-id }
    (merge record-info {
      record-hash: new-record-hash,
      encrypted-data: new-encrypted-data,
      last-updated: block-height,
      version: (+ (get version record-info) u1)
    })
  )
  
  ;; Log the update
  (log-access record-id "update" update-reason)
  
  (ok true)
  )
)

(define-public (emergency-access
  (patient principal)
  (emergency-type (string-ascii 50))
  (justification (string-utf8 512))
  (hospital (optional principal))
  )
  (let (
    (emergency-id (get-current-record-id)) ;; Simple emergency ID
  )
  (asserts! (is-provider-verified tx-sender) ERR_PROVIDER_NOT_VERIFIED)
  (asserts! (is-some (get-patient-profile patient)) ERR_INVALID_PATIENT)
  
  ;; Log emergency access
  (map-set emergency-access-logs
    { patient: patient, emergency-id: emergency-id }
    {
      accessor: tx-sender,
      access-date: block-height,
      emergency-type: emergency-type,
      justification: justification,
      hospital: hospital,
      verified: false,
      verification-date: none
    }
  )
  
  ;; Return patient records for emergency access
  (ok (get-patient-records patient))
  )
)

(define-public (revoke-access (record-id uint) (accessor principal))
  (let (
    (record-info (unwrap! (get-medical-record record-id) ERR_RECORD_NOT_FOUND))
  )
  (asserts! (is-eq tx-sender (get patient record-info)) ERR_NOT_AUTHORIZED)
  
  ;; Remove access permission
  (map-delete access-permissions { record-id: record-id, accessor: accessor })
  
  ;; Log the revocation
  (log-access record-id "revoke-access" u"Access revoked by patient")
  
  (ok true)
  )
)

;; Admin functions
(define-public (verify-healthcare-provider (provider principal))
  (begin
  (asserts! (is-contract-owner) ERR_NOT_AUTHORIZED)
  
  (match (get-healthcare-provider provider)
    provider-info
      (map-set healthcare-providers
        { provider: provider }
        (merge provider-info {
          verification-status: "verified",
          verification-date: block-height
        })
      )
    false
  )
  
  (ok true)
  )
)

(define-public (pause-contract)
  (begin
  (asserts! (is-contract-owner) ERR_NOT_AUTHORIZED)
  (var-set contract-paused true)
  (ok true)
  )
)

(define-public (resume-contract)
  (begin
  (asserts! (is-contract-owner) ERR_NOT_AUTHORIZED)
  (var-set contract-paused false)
  (ok true)
  )
)


;; title: medical-record-management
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

