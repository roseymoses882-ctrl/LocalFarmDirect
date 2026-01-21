# Smart Contracts for Farm-to-Consumer Payment System

## Summary

This PR introduces two Clarity smart contracts that enable direct transactions between farmers and consumers with guaranteed minimum pricing and quality verification.

## Changes

### New Contracts

**farm-payment-lock.clar** (402 lines)
- Escrow system for buyer funds
- Guaranteed minimum price enforcement
- Automated payment distribution to farmers
- Order lifecycle management (pending → funded → verified → completed)
- Platform fee collection (2%)
- Refund mechanism for expired unverified orders

**harvest-verifier.clar** (517 lines)
- Harvest quality grading (A/B/C/Rejected)
- Organic certification management
- Verifier registration with staking mechanism
- Dispute resolution system
- Reputation scoring for verifiers

## Features

### Payment Protection
- Buyers deposit funds into escrow when creating orders
- Funds only release after harvest verification
- Automatic refunds if verification deadline passes

### Quality Assurance
- Registered verifiers assess crop quality and quantity
- Organic certification validation before claiming organic status
- Dispute system allows farmers to challenge verification results

### Fair Pricing
- Minimum guaranteed prices stored per order
- Platform takes 2% fee only on successful transactions
- Farmers receive payments directly after verification

## Technical Details

- Built with Clarity smart contract language
- Uses `stacks-block-height` for time-based logic
- Data maps for orders, farmers, verifiers, and certifications
- Read-only functions for querying contract state

## Testing

Contracts validated with `clarinet check` - all syntax and logic checks pass.

## Configuration

Updated `Clarinet.toml` with both contract definitions and deployment settings.
