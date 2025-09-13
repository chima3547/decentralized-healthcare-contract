;; Telemedicine Consultation Platform Smart Contract
;; Decentralized telemedicine consultation and payment system

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u400))
(define-constant ERR_APPOINTMENT_NOT_FOUND (err u401))
(define-constant ERR_INVALID_DOCTOR (err u402))
(define-constant ERR_INVALID_PATIENT (err u403))
(define-constant ERR_APPOINTMENT_CONFLICT (err u404))
(define-constant ERR_INSUFFICIENT_PAYMENT (err u405))
(define-constant ERR_CONSULTATION_NOT_STARTED (err u406))
(define-constant ERR_CONSULTATION_ALREADY_ENDED (err u407))
(define-constant ERR_INVALID_TIME_SLOT (err u408))
(define-constant ERR_PRESCRIPTION_LIMIT_EXCEEDED (err u409))
(define-constant ERR_RATING_OUT_OF_RANGE (err u410))

;; Data Variables
(define-data-var appointment-id-nonce uint u0)
(define-data-var consultation-id-nonce uint u0)
(define-data-var prescription-id-nonce uint u0)
(define-data-var platform-fee-percentage uint u10) ;; 10% platform fee
(define-data-var minimum-consultation-fee uint u500000) ;; 0.5 STX
(define-data-var consultation-duration-blocks uint u30) ;; ~30 minutes
(define-data-var contract-paused bool false)

;; Data Structures
(define-map doctors
  { doctor: principal }
  {
    medical-license-hash: (buff 32),
    specialization: (string-ascii 100),
    years-of-experience: uint,
    consultation-fee: uint,
    availability-slots: (list 50 uint), ;; Time slots as block numbers
    rating: uint, ;; Rating out of 1000
    total-consultations: uint,
    total-earnings: uint,
    verification-status: (string-ascii 20),
    institution: (optional (string-utf8 128))
  }
)

(define-map patients
  { patient: principal }
  {
    profile-hash: (buff 32),
    age: uint,
    medical-history-hash: (optional (buff 32)),
    insurance-provider: (optional principal),
    emergency-contact: (optional principal),
    total-consultations: uint,
    registration-date: uint
  }
)

(define-map appointments
  { appointment-id: uint }
  {
    doctor: principal,
    patient: principal,
    scheduled-time: uint,
    consultation-fee: uint,
    consultation-type: (string-ascii 50),
    status: (string-ascii 20),
    symptoms-description: (string-utf8 512),
    urgency-level: (string-ascii 20),
    created-date: uint,
    payment-status: (string-ascii 20),
    escrow-amount: uint
  }
)

(define-map consultations
  { consultation-id: uint }
  {
    appointment-id: uint,
    start-time: uint,
    end-time: (optional uint),
    consultation-notes: (optional (string-utf8 2048)),
    diagnosis: (optional (string-utf8 512)),
    treatment-plan: (optional (string-utf8 1024)),
    follow-up-required: bool,
    follow-up-date: (optional uint),
    session-recording-hash: (optional (buff 32))
  }
)

(define-map prescriptions
  { prescription-id: uint }
  {
    consultation-id: uint,
    doctor: principal,
    patient: principal,
    medications: (list 20 { name: (string-ascii 100), dosage: (string-ascii 50), frequency: (string-ascii 50) }),
    instructions: (string-utf8 1024),
    valid-until: uint,
    pharmacy-verified: bool,
    dispensed: bool,
    created-date: uint
  }
)

(define-map consultation-ratings
  { consultation-id: uint }
  {
    patient-rating: (optional uint),
    doctor-rating: (optional uint),
    patient-review: (optional (string-utf8 512)),
    doctor-feedback: (optional (string-utf8 512)),
    rating-date: uint
  }
)

(define-map insurance-claims
  { claim-id: uint }
  {
    appointment-id: uint,
    patient: principal,
    insurance-provider: principal,
    claim-amount: uint,
    diagnosis-code: (string-ascii 20),
    status: (string-ascii 20),
    submitted-date: uint,
    processed-date: (optional uint),
    approved-amount: (optional uint)
  }
)

(define-map doctor-schedules
  { doctor: principal, date: uint }
  {
    available-slots: (list 20 uint),
    booked-slots: (list 20 uint),
    break-times: (list 5 { start: uint, end: uint })
  }
)

;; Read-only functions
(define-read-only (get-doctor (doctor principal))
  (map-get? doctors { doctor: doctor })
)

(define-read-only (get-patient (patient principal))
  (map-get? patients { patient: patient })
)

(define-read-only (get-appointment (appointment-id uint))
  (map-get? appointments { appointment-id: appointment-id })
)

(define-read-only (get-consultation (consultation-id uint))
  (map-get? consultations { consultation-id: consultation-id })
)

(define-read-only (get-prescription (prescription-id uint))
  (map-get? prescriptions { prescription-id: prescription-id })
)

(define-read-only (get-consultation-rating (consultation-id uint))
  (map-get? consultation-ratings { consultation-id: consultation-id })
)

(define-read-only (get-doctor-schedule (doctor principal) (date uint))
  (map-get? doctor-schedules { doctor: doctor, date: date })
)

(define-read-only (is-time-slot-available (doctor principal) (time-slot uint))
  (match (get-doctor doctor)
    doctor-info
      (let (
        (availability (get availability-slots doctor-info))
      )
      (is-some (index-of availability time-slot))
      )
    false
  )
)

(define-read-only (calculate-consultation-cost (doctor principal))
  (match (get-doctor doctor)
    doctor-info
      (let (
        (base-fee (get consultation-fee doctor-info))
        (platform-fee (/ (* base-fee (var-get platform-fee-percentage)) u100))
      )
      (some (+ base-fee platform-fee))
      )
    none
  )
)

(define-read-only (get-current-appointment-id)
  (var-get appointment-id-nonce)
)

(define-read-only (get-doctor-rating (doctor principal))
  (match (get-doctor doctor)
    doctor-info (some (get rating doctor-info))
    none
  )
)

;; Private functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (increment-appointment-id)
  (let (
    (current-id (var-get appointment-id-nonce))
    (new-id (+ current-id u1))
  )
  (var-set appointment-id-nonce new-id)
  new-id
  )
)

(define-private (increment-consultation-id)
  (let (
    (current-id (var-get consultation-id-nonce))
    (new-id (+ current-id u1))
  )
  (var-set consultation-id-nonce new-id)
  new-id
  )
)

(define-private (increment-prescription-id)
  (let (
    (current-id (var-get prescription-id-nonce))
    (new-id (+ current-id u1))
  )
  (var-set prescription-id-nonce new-id)
  new-id
  )
)

(define-private (is-doctor-verified (doctor principal))
  (match (get-doctor doctor)
    doctor-info
      (is-eq (get verification-status doctor-info) "verified")
    false
  )
)

(define-private (update-doctor-stats (doctor principal) (consultation-fee uint))
  (begin
  (match (get-doctor doctor)
    doctor-info
      (map-set doctors
        { doctor: doctor }
        (merge doctor-info {
          total-consultations: (+ (get total-consultations doctor-info) u1),
          total-earnings: (+ (get total-earnings doctor-info) consultation-fee)
        })
      )
    false
  )
  true
  )
)

;; Public functions
(define-public (register-doctor
  (medical-license-hash (buff 32))
  (specialization (string-ascii 100))
  (years-of-experience uint)
  (consultation-fee uint)
  (institution (optional (string-utf8 128)))
  )
  (begin
  (asserts! (not (var-get contract-paused)) (err u999))
  (asserts! (>= consultation-fee (var-get minimum-consultation-fee)) (err u411))
  (asserts! (is-none (get-doctor tx-sender)) (err u412))
  
  (map-set doctors
    { doctor: tx-sender }
    {
      medical-license-hash: medical-license-hash,
      specialization: specialization,
      years-of-experience: years-of-experience,
      consultation-fee: consultation-fee,
      availability-slots: (list),
      rating: u800, ;; Start with 80% rating
      total-consultations: u0,
      total-earnings: u0,
      verification-status: "pending",
      institution: institution
    }
  )
  
  (ok true)
  )
)

(define-public (register-patient
  (profile-hash (buff 32))
  (age uint)
  (medical-history-hash (optional (buff 32)))
  (insurance-provider (optional principal))
  (emergency-contact (optional principal))
  )
  (begin
  (asserts! (not (var-get contract-paused)) (err u999))
  (asserts! (is-none (get-patient tx-sender)) (err u413))
  
  (map-set patients
    { patient: tx-sender }
    {
      profile-hash: profile-hash,
      age: age,
      medical-history-hash: medical-history-hash,
      insurance-provider: insurance-provider,
      emergency-contact: emergency-contact,
      total-consultations: u0,
      registration-date: block-height
    }
  )
  
  (ok true)
  )
)

(define-public (schedule-appointment
  (doctor principal)
  (scheduled-time uint)
  (consultation-type (string-ascii 50))
  (symptoms-description (string-utf8 512))
  (urgency-level (string-ascii 20))
  )
  (let (
    (appointment-id (increment-appointment-id))
    (doctor-info (unwrap! (get-doctor doctor) ERR_INVALID_DOCTOR))
    (consultation-cost (unwrap! (calculate-consultation-cost doctor) (err u414)))
  )
  (asserts! (not (var-get contract-paused)) (err u999))
  (asserts! (is-doctor-verified doctor) ERR_INVALID_DOCTOR)
  (asserts! (is-some (get-patient tx-sender)) ERR_INVALID_PATIENT)
  (asserts! (is-time-slot-available doctor scheduled-time) ERR_INVALID_TIME_SLOT)
  (asserts! (>= (stx-get-balance tx-sender) consultation-cost) ERR_INSUFFICIENT_PAYMENT)
  
  ;; Transfer payment to escrow
  (try! (stx-transfer? consultation-cost tx-sender (as-contract tx-sender)))
  
  ;; Create appointment
  (map-set appointments
    { appointment-id: appointment-id }
    {
      doctor: doctor,
      patient: tx-sender,
      scheduled-time: scheduled-time,
      consultation-fee: (get consultation-fee doctor-info),
      consultation-type: consultation-type,
      status: "scheduled",
      symptoms-description: symptoms-description,
      urgency-level: urgency-level,
      created-date: block-height,
      payment-status: "escrowed",
      escrow-amount: consultation-cost
    }
  )
  
  ;; Update patient stats
  (match (get-patient tx-sender)
    patient-info
      (map-set patients
        { patient: tx-sender }
        (merge patient-info {
          total-consultations: (+ (get total-consultations patient-info) u1)
        })
      )
    false
  )
  
  (ok appointment-id)
  )
)

(define-public (start-consultation (appointment-id uint))
  (let (
    (appointment-info (unwrap! (get-appointment appointment-id) ERR_APPOINTMENT_NOT_FOUND))
    (consultation-id (increment-consultation-id))
  )
  (asserts! (is-eq tx-sender (get doctor appointment-info)) ERR_NOT_AUTHORIZED)
  (asserts! (is-eq (get status appointment-info) "scheduled") (err u415))
  (asserts! (<= (get scheduled-time appointment-info) block-height) ERR_INVALID_TIME_SLOT)
  
  ;; Update appointment status
  (map-set appointments
    { appointment-id: appointment-id }
    (merge appointment-info { status: "in-progress" })
  )
  
  ;; Create consultation record
  (map-set consultations
    { consultation-id: consultation-id }
    {
      appointment-id: appointment-id,
      start-time: block-height,
      end-time: none,
      consultation-notes: none,
      diagnosis: none,
      treatment-plan: none,
      follow-up-required: false,
      follow-up-date: none,
      session-recording-hash: none
    }
  )
  
  (ok consultation-id)
  )
)

(define-public (end-consultation
  (consultation-id uint)
  (consultation-notes (string-utf8 2048))
  (diagnosis (string-utf8 512))
  (treatment-plan (string-utf8 1024))
  (follow-up-required bool)
  (follow-up-date (optional uint))
  )
  (let (
    (consultation-info (unwrap! (get-consultation consultation-id) (err u416)))
    (appointment-info (unwrap! (get-appointment (get appointment-id consultation-info)) ERR_APPOINTMENT_NOT_FOUND))
  )
  (asserts! (is-eq tx-sender (get doctor appointment-info)) ERR_NOT_AUTHORIZED)
  (asserts! (is-none (get end-time consultation-info)) ERR_CONSULTATION_ALREADY_ENDED)
  
  ;; Update consultation record
  (map-set consultations
    { consultation-id: consultation-id }
    (merge consultation-info {
      end-time: (some block-height),
      consultation-notes: (some consultation-notes),
      diagnosis: (some diagnosis),
      treatment-plan: (some treatment-plan),
      follow-up-required: follow-up-required,
      follow-up-date: follow-up-date
    })
  )
  
  ;; Update appointment status
  (map-set appointments
    { appointment-id: (get appointment-id consultation-info) }
    (merge appointment-info { status: "completed" })
  )
  
  ;; Release payment from escrow
  (let (
    (consultation-fee (get consultation-fee appointment-info))
    (platform-fee (/ (* consultation-fee (var-get platform-fee-percentage)) u100))
    (doctor-payment (- consultation-fee platform-fee))
  )
  
  ;; Transfer payment to doctor
  (try! (as-contract (stx-transfer? doctor-payment tx-sender (get doctor appointment-info))))
  
  ;; Transfer platform fee to contract owner
  (try! (as-contract (stx-transfer? platform-fee tx-sender CONTRACT_OWNER)))
  
  ;; Update doctor stats
  (update-doctor-stats (get doctor appointment-info) (get consultation-fee appointment-info))
  )
  
  (ok consultation-id)
  )
)

(define-public (create-prescription
  (consultation-id uint)
  (medications (list 20 { name: (string-ascii 100), dosage: (string-ascii 50), frequency: (string-ascii 50) }))
  (instructions (string-utf8 1024))
  (validity-days uint)
  )
  (let (
    (prescription-id (increment-prescription-id))
    (consultation-info (unwrap! (get-consultation consultation-id) (err u416)))
    (appointment-info (unwrap! (get-appointment (get appointment-id consultation-info)) ERR_APPOINTMENT_NOT_FOUND))
    (valid-until (+ block-height (* validity-days u144))) ;; Assuming ~144 blocks per day
  )
  (asserts! (is-eq tx-sender (get doctor appointment-info)) ERR_NOT_AUTHORIZED)
  (asserts! (is-some (get end-time consultation-info)) ERR_CONSULTATION_NOT_STARTED)
  (asserts! (<= (len medications) u20) ERR_PRESCRIPTION_LIMIT_EXCEEDED)
  
  (map-set prescriptions
    { prescription-id: prescription-id }
    {
      consultation-id: consultation-id,
      doctor: tx-sender,
      patient: (get patient appointment-info),
      medications: medications,
      instructions: instructions,
      valid-until: valid-until,
      pharmacy-verified: false,
      dispensed: false,
      created-date: block-height
    }
  )
  
  (ok prescription-id)
  )
)

(define-public (rate-consultation
  (consultation-id uint)
  (rating uint)
  (review (string-utf8 512))
  )
  (let (
    (consultation-info (unwrap! (get-consultation consultation-id) (err u416)))
    (appointment-info (unwrap! (get-appointment (get appointment-id consultation-info)) ERR_APPOINTMENT_NOT_FOUND))
  )
  (asserts! (is-eq tx-sender (get patient appointment-info)) ERR_NOT_AUTHORIZED)
  (asserts! (is-some (get end-time consultation-info)) ERR_CONSULTATION_NOT_STARTED)
  (asserts! (and (>= rating u1) (<= rating u10)) ERR_RATING_OUT_OF_RANGE)
  
  ;; Record rating
  (map-set consultation-ratings
    { consultation-id: consultation-id }
    {
      patient-rating: (some rating),
      doctor-rating: none,
      patient-review: (some review),
      doctor-feedback: none,
      rating-date: block-height
    }
  )
  
  ;; Update doctor's overall rating
  (match (get-doctor (get doctor appointment-info))
    doctor-info
      (let (
        (current-rating (get rating doctor-info))
        (total-consultations (get total-consultations doctor-info))
        ;; Simple weighted average calculation
        (new-rating (/ (+ (* current-rating total-consultations) (* rating u100))
                      (+ total-consultations u1)))
      )
      (map-set doctors
        { doctor: (get doctor appointment-info) }
        (merge doctor-info { rating: new-rating })
      )
      )
    false
  )
  
  (ok true)
  )
)

(define-public (cancel-appointment (appointment-id uint) (reason (string-utf8 256)))
  (let (
    (appointment-info (unwrap! (get-appointment appointment-id) ERR_APPOINTMENT_NOT_FOUND))
  )
  (asserts! (or 
    (is-eq tx-sender (get patient appointment-info))
    (is-eq tx-sender (get doctor appointment-info))
  ) ERR_NOT_AUTHORIZED)
  (asserts! (is-eq (get status appointment-info) "scheduled") (err u417))
  
  ;; Refund patient if payment was made
  (if (is-eq (get payment-status appointment-info) "escrowed")
    (try! (as-contract (stx-transfer? (get escrow-amount appointment-info) tx-sender (get patient appointment-info))))
    true
  )
  
  ;; Update appointment status
  (map-set appointments
    { appointment-id: appointment-id }
    (merge appointment-info { status: "cancelled" })
  )
  
  (ok true)
  )
)

;; Admin functions
(define-public (verify-doctor (doctor principal))
  (begin
  (asserts! (is-contract-owner) ERR_NOT_AUTHORIZED)
  
  (match (get-doctor doctor)
    doctor-info
      (map-set doctors
        { doctor: doctor }
        (merge doctor-info { verification-status: "verified" })
      )
    false
  )
  
  (ok true)
  )
)

(define-public (set-platform-fee-percentage (new-percentage uint))
  (begin
  (asserts! (is-contract-owner) ERR_NOT_AUTHORIZED)
  (asserts! (<= new-percentage u50) (err u418)) ;; Max 50%
  (var-set platform-fee-percentage new-percentage)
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


;; title: telemedicine-consultation-platform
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

