# LocalFarmDirect

Farm-to-consumer platform guaranteeing fair prices for smallholder farmers with transparent supply chain tracking.

## Overview

LocalFarmDirect is a blockchain-based solution that connects smallholder farmers directly with consumers, eliminating intermediaries and ensuring fair compensation for agricultural producers. The platform leverages Clarity smart contracts on the Stacks blockchain to provide transparent, immutable, and automated payment processing.

## Problem Statement

Smallholder farmers often receive unfair prices for their produce due to:
- Multiple intermediaries in the supply chain
- Lack of price transparency
- Delayed payments after harvest
- No guarantee of minimum prices
- Difficulty proving organic certification and crop quality

## Solution

LocalFarmDirect addresses these challenges through:

1. **Direct Market Access**: Farmers connect directly with consumers
2. **Guaranteed Minimum Prices**: Smart contracts enforce minimum price floors
3. **Escrow Protection**: Buyer funds are secured until harvest verification
4. **Transparent Verification**: On-chain proof of quality and certification
5. **Automated Payments**: Instant settlement upon verification

## Smart Contracts

### 1. Farm Payment Lock (`farm-payment-lock`)

Escrows buyer funds and distributes guaranteed minimum prices to farmers upon harvest verification.

**Key Features:**
- Secure fund escrow during growing season
- Minimum price guarantee enforcement
- Automated payment release upon verification
- Refund mechanism for failed deliveries
- Multi-crop order support

### 2. Harvest Verifier (`harvest-verifier`)

Confirms crop quality, quantity, and organic certification before releasing escrowed payments to farmers.

**Key Features:**
- Quality grade assessment (A, B, C grades)
- Quantity verification against orders
- Organic certification validation
- Verifier reputation system
- Dispute resolution support

## Architecture

```
┌─────────────┐     ┌──────────────────┐     ┌─────────────────┐
│   Buyers    │────▶│ Farm Payment Lock│────▶│    Farmers      │
└─────────────┘     └──────────────────┘     └─────────────────┘
                            │
                            ▼
                    ┌──────────────────┐
                    │ Harvest Verifier │
                    └──────────────────┘
                            │
                            ▼
                    ┌──────────────────┐
                    │   Verifiers      │
                    └──────────────────┘
```

## User Roles

| Role | Description |
|------|-------------|
| **Farmer** | Registers crops, receives guaranteed payments |
| **Buyer** | Places orders, funds escrow accounts |
| **Verifier** | Validates harvest quality and certifications |
| **Admin** | Manages platform parameters and disputes |

## Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Node.js v16 or higher
- Git

### Installation

```bash
# Clone the repository
git clone https://github.com/roseymoses882-ctrl/LocalFarmDirect.git

# Navigate to project directory
cd LocalFarmDirect

# Install dependencies
npm install

# Check contracts
clarinet check

# Run tests
clarinet test
```

### Development

```bash
# Start local devnet
clarinet devnet start

# Deploy contracts
clarinet deploy

# Run console for testing
clarinet console
```

## Contract Interactions

### Creating an Order (Buyer)

```clarity
(contract-call? .farm-payment-lock create-order 
    'SP123...FARMER 
    u"wheat" 
    u100 
    u50000000)
```

### Verifying Harvest (Verifier)

```clarity
(contract-call? .harvest-verifier verify-harvest 
    u1 
    u100 
    u1 
    true)
```

### Claiming Payment (Farmer)

```clarity
(contract-call? .farm-payment-lock claim-payment u1)
```

## Security Considerations

- All funds are held in escrow until verification
- Multi-signature requirements for large transactions
- Time-locked refunds protect both parties
- Verifier staking prevents fraudulent approvals

## License

MIT License - See LICENSE file for details

## Contributing

1. Fork the repository
2. Create a feature branch
3. Commit your changes
4. Push to the branch
5. Open a Pull Request

## Contact

For questions or support, open an issue on GitHub.

---

Built with ❤️ for smallholder farmers worldwide
