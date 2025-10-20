# TradeFinance

A decentralized B2B invoice financing protocol built on the Stacks blockchain that enables invoice factoring, early payment discounts, and automated trade finance operations.

## Overview

TradeFinance is a smart contract protocol that facilitates seamless invoice financing between suppliers, buyers, and factors. The protocol automates the entire invoice lifecycle from creation to payment, including optional factoring arrangements and early payment discount mechanisms.

## Features

### Core Functionality

- **Invoice Management**: Create, approve, cancel, and track invoices on-chain
- **Early Payment Discounts**: Automated discount application for buyers who pay before the due date
- **Invoice Factoring**: Enables suppliers to sell invoices to factors for immediate liquidity
- **Competitive Factor Marketplace**: Multiple factors can make offers on approved invoices
- **Multi-Party Settlements**: Automated payment distribution between suppliers, buyers, and factors
- **Protocol Fee Management**: Configurable fee structure for platform sustainability
- **Balance Management**: Internal balance tracking for deposits and withdrawals

### Security Features

- Role-based access control for all operations
- Invoice status validation to prevent unauthorized state transitions
- Comprehensive error handling with descriptive error codes
- Balance sufficiency checks before transfers
- Expiry validation for time-sensitive operations

## Technical Specifications

### Blockchain Details

- **Blockchain**: Stacks
- **Language**: Clarity
- **Version**: 1.0.0
- **Contract Type**: Smart Contract

### Key Parameters

- **Protocol Fee**: 2.5% (250 basis points) - configurable up to 10%
- **Max Factoring Rate**: 15% (1500 basis points) - configurable up to 30%
- **Max Early Payment Discount**: 20% (2000 basis points)
- **Basis Points Scale**: 10,000 = 100%

### Invoice Status Lifecycle

```
PENDING (0) -> APPROVED (1) -> FACTORED (2) -> PAID (3)
     |                                            ^
     v                                            |
CANCELLED (4) -----------------------------------+
```

## Installation

### Prerequisites

- Node.js (v18 or higher)
- Clarinet CLI
- Stacks wallet

### Setup

1. Clone the repository:
```bash
git clone <repository-url>
cd TradeFinance
```

2. Install dependencies:
```bash
cd TradeFinance_contract
npm install
```

3. Run tests:
```bash
npm test
```

4. Run tests with coverage:
```bash
npm run test:report
```

5. Watch mode for development:
```bash
npm run test:watch
```

## Usage Examples

### Creating an Invoice

Suppliers create invoices specifying the buyer, amount, due date, and optional early payment discount.

```clarity
(contract-call? .TradeFinance create-invoice
    'ST1BUYER...     ;; buyer principal
    u100000          ;; amount (in micro-units)
    u1000            ;; due date (block height)
    u500)            ;; 5% early payment discount (500 bps)
```

**Returns**: Invoice ID

### Buyer Approving an Invoice

Buyers must approve invoices before they can be factored or paid.

```clarity
(contract-call? .TradeFinance approve-invoice
    u1)              ;; invoice-id
```

### Factor Making an Offer

Factors can make competitive offers on approved invoices.

```clarity
(contract-call? .TradeFinance make-factor-offer
    u1               ;; invoice-id
    u8000            ;; 80% advance rate
    u1000            ;; 10% factoring fee
    u2000)           ;; offer expiry block
```

### Supplier Accepting Factor Offer

Suppliers choose the best factor offer and receive immediate payment.

```clarity
(contract-call? .TradeFinance accept-factor-offer
    u1               ;; invoice-id
    'ST1FACTOR...)   ;; factor principal
```

**Returns**: Advance amount transferred to supplier

### Buyer Paying an Invoice

Buyers pay invoices with automatic early payment discount calculation.

```clarity
(contract-call? .TradeFinance pay-invoice
    u1)              ;; invoice-id
```

**Payment Calculation**:
- If paid before due date: Amount - Early Payment Discount
- Payment recipient: Factor (if factored) or Supplier (if not factored)
- Protocol fee deducted and sent to contract owner

### Depositing Funds

Users deposit funds into the protocol for invoice payments and factoring.

```clarity
(contract-call? .TradeFinance deposit
    u50000)          ;; amount
```

### Withdrawing Funds

Users can withdraw their available balance.

```clarity
(contract-call? .TradeFinance withdraw
    u10000)          ;; amount
```

### Checking Invoice Details

```clarity
(contract-call? .TradeFinance get-invoice u1)
```

**Returns**:
```clarity
{
    supplier: principal,
    buyer: principal,
    amount: uint,
    issue-date: uint,
    due-date: uint,
    early-payment-discount-bps: uint,
    status: uint,
    factoring-rate-bps: uint,
    factor: (optional principal),
    paid-amount: uint,
    payment-date: (optional uint)
}
```

### Calculating Early Payment Amount

```clarity
(contract-call? .TradeFinance calculate-early-payment-amount u1)
```

## Contract Functions Documentation

### Public Functions

#### Administrative Functions

**initialize**
- Initializes protocol statistics
- Access: Contract owner only
- Parameters: None
- Returns: `(ok true)`

**set-protocol-fee**
- Updates the protocol fee
- Access: Contract owner only
- Parameters: `new-fee-bps (uint)` - max 1000 (10%)
- Returns: `(ok true)`

**set-max-factoring-rate**
- Updates maximum allowed factoring rate
- Access: Contract owner only
- Parameters: `new-rate-bps (uint)` - max 3000 (30%)
- Returns: `(ok true)`

#### Invoice Functions

**create-invoice**
- Creates a new invoice
- Access: Any user (becomes supplier)
- Parameters:
  - `buyer (principal)` - Invoice recipient
  - `amount (uint)` - Invoice amount
  - `due-date (uint)` - Payment due block height
  - `early-payment-discount-bps (uint)` - Discount rate (max 2000)
- Validations:
  - Amount must be greater than 0
  - Due date must be in the future
  - Discount must not exceed 20%
- Returns: `(ok invoice-id)`

**approve-invoice**
- Buyer approves an invoice
- Access: Invoice buyer only
- Parameters: `invoice-id (uint)`
- Validations:
  - Caller must be the invoice buyer
  - Invoice must be in PENDING status
- Returns: `(ok true)`

**cancel-invoice**
- Cancels a pending invoice
- Access: Invoice supplier only
- Parameters: `invoice-id (uint)`
- Validations:
  - Caller must be the invoice supplier
  - Invoice must be in PENDING status
- Returns: `(ok true)`

**pay-invoice**
- Pays an invoice with automatic discount calculation
- Access: Invoice buyer only
- Parameters: `invoice-id (uint)`
- Validations:
  - Caller must be the invoice buyer
  - Invoice must be APPROVED or FACTORED
  - Buyer must have sufficient balance
- Payment Flow:
  - Calculates early payment discount if applicable
  - Deducts protocol fee
  - Transfers net amount to supplier or factor
  - Updates invoice status to PAID
- Returns: `(ok payment-amount)`

#### Factoring Functions

**make-factor-offer**
- Creates a factoring offer for an approved invoice
- Access: Any user (becomes factor)
- Parameters:
  - `invoice-id (uint)`
  - `advance-rate-bps (uint)` - Percentage to advance (max 10000)
  - `factoring-fee-bps (uint)` - Fee charged (max max-factoring-rate)
  - `offer-expiry (uint)` - Block height when offer expires
- Validations:
  - Invoice must be APPROVED
  - Advance rate must not exceed 100%
  - Factoring fee must not exceed maximum
  - Offer expiry must be in the future
- Returns: `(ok true)`

**accept-factor-offer**
- Supplier accepts a factor offer and receives advance
- Access: Invoice supplier only
- Parameters:
  - `invoice-id (uint)`
  - `factor (principal)`
- Validations:
  - Caller must be the invoice supplier
  - Invoice must be APPROVED
  - Offer must not be expired
  - Factor must have sufficient balance
- Payment Flow:
  - Calculates advance amount (invoice amount * advance rate)
  - Transfers advance from factor to supplier
  - Updates invoice status to FACTORED
  - Marks offer as accepted
- Returns: `(ok advance-amount)`

#### Balance Functions

**deposit**
- Deposits funds into the protocol
- Access: Any user
- Parameters: `amount (uint)`
- Validations: Amount must be greater than 0
- Note: Production version would integrate with STX or token transfers
- Returns: `(ok true)`

**withdraw**
- Withdraws funds from the protocol
- Access: Any user
- Parameters: `amount (uint)`
- Validations:
  - Amount must be greater than 0
  - User must have sufficient balance
- Note: Production version would integrate with STX or token transfers
- Returns: `(ok true)`

### Read-Only Functions

**get-invoice**
- Parameters: `invoice-id (uint)`
- Returns: Invoice details or none

**get-invoice-approval**
- Parameters: `invoice-id (uint)`
- Returns: Approval status and date or none

**get-factor-offer**
- Parameters: `invoice-id (uint)`, `factor (principal)`
- Returns: Factor offer details or none

**get-balance**
- Parameters: `user (principal)`
- Returns: User's balance (uint)

**get-protocol-fee**
- Parameters: None
- Returns: Current protocol fee in basis points

**get-max-factoring-rate**
- Parameters: None
- Returns: Maximum factoring rate in basis points

**get-invoice-nonce**
- Parameters: None
- Returns: Current invoice counter

**calculate-early-payment-amount**
- Parameters: `invoice-id (uint)`
- Returns: Amount after applying early payment discount

**get-stat**
- Parameters: `key (string-ascii 20)`
- Returns: Protocol statistic value
- Available keys: "total-invoices", "total-volume", "total-factored"

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | err-owner-only | Operation restricted to contract owner |
| u101 | err-not-found | Invoice or offer not found |
| u102 | err-unauthorized | Caller not authorized for this operation |
| u103 | err-already-exists | Resource already exists |
| u104 | err-invalid-amount | Amount validation failed |
| u105 | err-invoice-expired | Invoice or offer has expired |
| u106 | err-invoice-already-paid | Invoice already paid |
| u107 | err-invoice-not-approved | Invoice not in approved status |
| u108 | err-insufficient-balance | Insufficient balance for operation |
| u109 | err-invalid-status | Invalid invoice status for operation |
| u110 | err-invalid-discount | Discount exceeds maximum allowed |

## Deployment Guide

### Development Environment

1. Configure Clarinet settings:
```bash
clarinet integrate
```

2. Deploy to devnet:
```bash
clarinet deploy --devnet
```

### Testnet Deployment

1. Configure testnet settings in `Clarinet.toml`:
```toml
[network.testnet]
stacks_node_rpc_address = "https://api.testnet.hiro.so"
```

2. Deploy to testnet:
```bash
clarinet deploy --testnet
```

3. Initialize the protocol:
```bash
clarinet console --testnet
>> (contract-call? .TradeFinance initialize)
```

### Mainnet Deployment

1. Audit the contract thoroughly
2. Configure mainnet settings
3. Deploy using Clarinet or Hiro Platform
4. Call `initialize` function immediately after deployment
5. Configure protocol parameters using owner functions

## Security Considerations

### Access Control

- The contract owner has exclusive access to administrative functions
- Invoice operations are restricted to relevant parties (supplier, buyer, factor)
- All state-changing operations validate caller permissions

### State Validation

- Invoice status transitions are strictly enforced
- Time-based validations prevent expired operations
- Amount validations prevent invalid financial operations

### Balance Management

- All transfers check for sufficient balance before execution
- Internal balance tracking prevents double-spending
- Protocol fees are automatically deducted and transferred

### Audit Recommendations

Before mainnet deployment:

1. **Professional Audit**: Engage a professional smart contract auditor
2. **Comprehensive Testing**: Achieve 100% code coverage with unit tests
3. **Integration Testing**: Test complete workflows end-to-end
4. **Economic Analysis**: Verify fee structures and incentive mechanisms
5. **Upgrade Strategy**: Plan for potential bug fixes and improvements
6. **Token Integration**: Implement actual STX or token transfers for production
7. **Event Logging**: Consider adding print statements for off-chain indexing
8. **Gas Optimization**: Review and optimize transaction costs

### Known Limitations

- Current implementation uses internal balance tracking; production should integrate with STX transfers or fungible tokens
- No dispute resolution mechanism for fraudulent invoices
- No automated collection for overdue invoices
- Factors cannot withdraw offers once made
- No partial payment support

### Best Practices for Users

**Suppliers**:
- Only create invoices for legitimate transactions
- Review factor offers carefully before accepting
- Consider factoring costs vs. early payment discounts

**Buyers**:
- Only approve valid invoices
- Take advantage of early payment discounts when beneficial
- Maintain sufficient balance for payment obligations

**Factors**:
- Perform due diligence on invoices before making offers
- Price factoring fees appropriately for risk
- Ensure sufficient balance before offers can be accepted

## Protocol Statistics

The contract tracks key metrics:

- **total-invoices**: Cumulative number of invoices created
- **total-volume**: Total value of all invoices processed
- **total-factored**: Total amount advanced through factoring

Access statistics:
```clarity
(contract-call? .TradeFinance get-stat "total-invoices")
```

## License

ISC

## Contributing

Contributions are welcome. Please submit pull requests with:
- Comprehensive test coverage
- Clear documentation
- Adherence to Clarity best practices

## Support

For issues, questions, or contributions, please open an issue in the repository.

## Version History

**1.0.0** - Initial release
- Core invoice management
- Factoring mechanism
- Early payment discounts
- Protocol fee structure
- Balance management system
