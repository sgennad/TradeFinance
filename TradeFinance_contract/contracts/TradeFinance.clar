;; title: TradeFinance
;; version: 1.0.0
;; summary: B2B Invoice Financing Protocol with Factoring and Early Payment Discounts
;; description: A decentralized protocol enabling invoice factoring, early payment discounts,
;;              and trade finance automation for B2B transactions

;; traits
;;

;; token definitions
;;

;; constants
;;
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-invoice-expired (err u105))
(define-constant err-invoice-already-paid (err u106))
(define-constant err-invoice-not-approved (err u107))
(define-constant err-insufficient-balance (err u108))
(define-constant err-invalid-status (err u109))
(define-constant err-invalid-discount (err u110))

;; Invoice status constants
(define-constant STATUS-PENDING u0)
(define-constant STATUS-APPROVED u1)
(define-constant STATUS-FACTORED u2)
(define-constant STATUS-PAID u3)
(define-constant STATUS-CANCELLED u4)

;; data vars
;;
(define-data-var invoice-nonce uint u0)
(define-data-var protocol-fee-bps uint u250) ;; 2.5% in basis points
(define-data-var max-factoring-rate-bps uint u1500) ;; Max 15% factoring fee

;; data maps
;;

;; Invoice details
(define-map invoices
    { invoice-id: uint }
    {
        supplier: principal,
        buyer: principal,
        amount: uint,
        issue-date: uint,
        due-date: uint,
        early-payment-discount-bps: uint, ;; Discount in basis points for early payment
        status: uint,
        factoring-rate-bps: uint, ;; Rate charged by factor if factored
        factor: (optional principal),
        paid-amount: uint,
        payment-date: (optional uint)
    }
)

;; Buyer approvals for invoices
(define-map invoice-approvals
    { invoice-id: uint }
    { approved: bool, approval-date: uint }
)

;; Factor offers for invoices
(define-map factor-offers
    { invoice-id: uint, factor: principal }
    {
        advance-rate-bps: uint, ;; Percentage of invoice value to advance (e.g., 8000 = 80%)
        factoring-fee-bps: uint,
        offer-expiry: uint,
        accepted: bool
    }
)

;; User balances in the protocol
(define-map user-balances
    { user: principal }
    { balance: uint }
)

;; Protocol statistics
(define-map protocol-stats
    { key: (string-ascii 20) }
    { value: uint }
)

;; public functions
;;

;; Initialize protocol stats
(define-public (initialize)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set protocol-stats { key: "total-invoices" } { value: u0 })
        (map-set protocol-stats { key: "total-volume" } { value: u0 })
        (map-set protocol-stats { key: "total-factored" } { value: u0 })
        (ok true)
    )
)

;; Create a new invoice
(define-public (create-invoice
    (buyer principal)
    (amount uint)
    (due-date uint)
    (early-payment-discount-bps uint))
    (let
        (
            (invoice-id (+ (var-get invoice-nonce) u1))
            (current-block stacks-block-height)
        )
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (> due-date current-block) err-invoice-expired)
        (asserts! (<= early-payment-discount-bps u2000) err-invalid-discount) ;; Max 20% discount

        (map-set invoices
            { invoice-id: invoice-id }
            {
                supplier: tx-sender,
                buyer: buyer,
                amount: amount,
                issue-date: current-block,
                due-date: due-date,
                early-payment-discount-bps: early-payment-discount-bps,
                status: STATUS-PENDING,
                factoring-rate-bps: u0,
                factor: none,
                paid-amount: u0,
                payment-date: none
            }
        )

        (var-set invoice-nonce invoice-id)
        (unwrap-panic (increment-stat "total-invoices" u1))
        (unwrap-panic (increment-stat "total-volume" amount))

        (ok invoice-id)
    )
)

;; Buyer approves an invoice
(define-public (approve-invoice (invoice-id uint))
    (let
        (
            (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get buyer invoice)) err-unauthorized)
        (asserts! (is-eq (get status invoice) STATUS-PENDING) err-invalid-status)

        (map-set invoice-approvals
            { invoice-id: invoice-id }
            { approved: true, approval-date: stacks-block-height }
        )

        (map-set invoices
            { invoice-id: invoice-id }
            (merge invoice { status: STATUS-APPROVED })
        )

        (ok true)
    )
)

;; Factor makes an offer to purchase invoice
(define-public (make-factor-offer
    (invoice-id uint)
    (advance-rate-bps uint)
    (factoring-fee-bps uint)
    (offer-expiry uint))
    (let
        (
            (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
        )
        (asserts! (is-eq (get status invoice) STATUS-APPROVED) err-invoice-not-approved)
        (asserts! (<= advance-rate-bps u10000) err-invalid-amount) ;; Max 100%
        (asserts! (<= factoring-fee-bps (var-get max-factoring-rate-bps)) err-invalid-amount)
        (asserts! (> offer-expiry stacks-block-height) err-invoice-expired)

        (map-set factor-offers
            { invoice-id: invoice-id, factor: tx-sender }
            {
                advance-rate-bps: advance-rate-bps,
                factoring-fee-bps: factoring-fee-bps,
                offer-expiry: offer-expiry,
                accepted: false
            }
        )

        (ok true)
    )
)

;; Supplier accepts factor offer
(define-public (accept-factor-offer (invoice-id uint) (factor principal))
    (let
        (
            (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
            (offer (unwrap! (map-get? factor-offers { invoice-id: invoice-id, factor: factor }) err-not-found))
            (advance-amount (/ (* (get amount invoice) (get advance-rate-bps offer)) u10000))
            (factor-balance (get-balance factor))
        )
        (asserts! (is-eq tx-sender (get supplier invoice)) err-unauthorized)
        (asserts! (is-eq (get status invoice) STATUS-APPROVED) err-invalid-status)
        (asserts! (< stacks-block-height (get offer-expiry offer)) err-invoice-expired)
        (asserts! (>= factor-balance advance-amount) err-insufficient-balance)

        ;; Transfer advance amount from factor to supplier
        (try! (transfer-internal factor tx-sender advance-amount))

        ;; Update invoice status
        (map-set invoices
            { invoice-id: invoice-id }
            (merge invoice {
                status: STATUS-FACTORED,
                factor: (some factor),
                factoring-rate-bps: (get factoring-fee-bps offer)
            })
        )

        ;; Mark offer as accepted
        (map-set factor-offers
            { invoice-id: invoice-id, factor: factor }
            (merge offer { accepted: true })
        )

        (unwrap-panic (increment-stat "total-factored" advance-amount))

        (ok advance-amount)
    )
)

;; Buyer pays invoice (with early payment discount if applicable)
(define-public (pay-invoice (invoice-id uint))
    (let
        (
            (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
            (buyer-balance (get-balance tx-sender))
            (current-block stacks-block-height)
            (is-early (< current-block (get due-date invoice)))
            (discount-amount (if is-early
                (/ (* (get amount invoice) (get early-payment-discount-bps invoice)) u10000)
                u0
            ))
            (payment-amount (- (get amount invoice) discount-amount))
            (protocol-fee (/ (* payment-amount (var-get protocol-fee-bps)) u10000))
            (net-payment (- payment-amount protocol-fee))
            (recipient (default-to (get supplier invoice) (get factor invoice)))
        )
        (asserts! (is-eq tx-sender (get buyer invoice)) err-unauthorized)
        (asserts! (or (is-eq (get status invoice) STATUS-APPROVED)
                     (is-eq (get status invoice) STATUS-FACTORED)) err-invalid-status)
        (asserts! (>= buyer-balance payment-amount) err-insufficient-balance)

        ;; Transfer payment from buyer to recipient (supplier or factor)
        (try! (transfer-internal tx-sender recipient net-payment))

        ;; Transfer protocol fee to contract owner
        (try! (transfer-internal tx-sender contract-owner protocol-fee))

        ;; Update invoice status
        (map-set invoices
            { invoice-id: invoice-id }
            (merge invoice {
                status: STATUS-PAID,
                paid-amount: payment-amount,
                payment-date: (some current-block)
            })
        )

        (ok payment-amount)
    )
)

;; Deposit funds into the protocol
(define-public (deposit (amount uint))
    (begin
        (asserts! (> amount u0) err-invalid-amount)
        ;; Note: In production, this would use stx-transfer? or ft-transfer?
        ;; For now, we'll just update the balance map
        (try! (update-balance tx-sender amount true))
        (ok true)
    )
)

;; Withdraw funds from the protocol
(define-public (withdraw (amount uint))
    (let
        (
            (current-balance (get-balance tx-sender))
        )
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (>= current-balance amount) err-insufficient-balance)

        ;; Note: In production, this would use stx-transfer? or ft-transfer?
        (try! (update-balance tx-sender amount false))
        (ok true)
    )
)

;; Cancel invoice (only by supplier before approval)
(define-public (cancel-invoice (invoice-id uint))
    (let
        (
            (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get supplier invoice)) err-unauthorized)
        (asserts! (is-eq (get status invoice) STATUS-PENDING) err-invalid-status)

        (map-set invoices
            { invoice-id: invoice-id }
            (merge invoice { status: STATUS-CANCELLED })
        )

        (ok true)
    )
)

;; Update protocol fee (owner only)
(define-public (set-protocol-fee (new-fee-bps uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-fee-bps u1000) err-invalid-amount) ;; Max 10%
        (var-set protocol-fee-bps new-fee-bps)
        (ok true)
    )
)

;; Update max factoring rate (owner only)
(define-public (set-max-factoring-rate (new-rate-bps uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-rate-bps u3000) err-invalid-amount) ;; Max 30%
        (var-set max-factoring-rate-bps new-rate-bps)
        (ok true)
    )
)

;; read only functions
;;

;; Get invoice details
(define-read-only (get-invoice (invoice-id uint))
    (map-get? invoices { invoice-id: invoice-id })
)

;; Get invoice approval status
(define-read-only (get-invoice-approval (invoice-id uint))
    (map-get? invoice-approvals { invoice-id: invoice-id })
)

;; Get factor offer
(define-read-only (get-factor-offer (invoice-id uint) (factor principal))
    (map-get? factor-offers { invoice-id: invoice-id, factor: factor })
)

;; Get user balance
(define-read-only (get-balance (user principal))
    (default-to u0 (get balance (map-get? user-balances { user: user })))
)

;; Get protocol fee
(define-read-only (get-protocol-fee)
    (var-get protocol-fee-bps)
)

;; Get max factoring rate
(define-read-only (get-max-factoring-rate)
    (var-get max-factoring-rate-bps)
)

;; Get current invoice nonce
(define-read-only (get-invoice-nonce)
    (var-get invoice-nonce)
)

;; Calculate early payment savings
(define-read-only (calculate-early-payment-amount (invoice-id uint))
    (let
        (
            (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
            (discount (/ (* (get amount invoice) (get early-payment-discount-bps invoice)) u10000))
        )
        (ok (- (get amount invoice) discount))
    )
)

;; Get protocol statistics
(define-read-only (get-stat (key (string-ascii 20)))
    (default-to u0 (get value (map-get? protocol-stats { key: key })))
)

;; private functions
;;

;; Internal transfer between users
(define-private (transfer-internal (sender principal) (recipient principal) (amount uint))
    (begin
        (try! (update-balance sender amount false))
        (try! (update-balance recipient amount true))
        (ok true)
    )
)

;; Update user balance
(define-private (update-balance (user principal) (amount uint) (is-credit bool))
    (let
        (
            (current-balance (get-balance user))
            (new-balance (if is-credit
                (+ current-balance amount)
                (- current-balance amount)
            ))
        )
        ;; Check for insufficient balance on debit
        (asserts! (or is-credit (>= current-balance amount)) err-insufficient-balance)

        (map-set user-balances
            { user: user }
            { balance: new-balance }
        )
        (ok true)
    )
)

;; Increment protocol statistics
(define-private (increment-stat (key (string-ascii 20)) (amount uint))
    (let
        (
            (current-value (get-stat key))
            (new-value (+ current-value amount))
        )
        (map-set protocol-stats
            { key: key }
            { value: new-value }
        )
        (ok true)
    )
)
