# ADR-007: a booking and its deposit commit together with two-phase commit

## Status
Superseded by ADR-008.

## Context
The deposit (120 EUR a night) lives in a separate payments database that commits on its own. Done one after the other, a crash between the two commits left R901 booked with no payment and nothing anywhere that knew they belonged together (docs/two-databases.md, Part A).

## Decision
In the order the coordinator does it:
1. `BookingService` takes the deposit in the request's payments transaction, then saves the booking in the request's hotel transaction. A guest who cannot pay gets 402 DepositDeclined and nothing is saved.
2. Phase one: `PREPARE TRANSACTION 'booking-<id>'` on the hotel database, then `PREPARE TRANSACTION 'payment-<id>'` on payments. If either says no or does not answer: write `abort`, `ROLLBACK PREPARED` everything asked, answer 503 NotBooked.
3. Write the decision (`decisions`: `<id> commit`) in its own transaction on a connection of the coordinator's own, before anybody is told.
4. Phase two: `COMMIT PREPARED` on both, again on the coordinator's own connections. A failure here is never undone; it is reported and finished by hand.
5. A stopped payments database answers within about 2 s (connect timeout) with 503, and nothing is booked.

## Consequences
- Both or neither: 201 leaves a reservation, a payment and a commit decision; 402, 409 and 503 leave nothing.
- Cost: my median booking went from 0.7 ms to 1.1 ms (docs/two-phase-cost.md), five flushes instead of two, locks held for the whole exchange.
- The blocking window: when the coordinator died between the phases (Step 5), booking-R105 and payment-R105 stayed prepared, held ten locks with no owner, and Omar's booking for an overlapping stay waited until I ran COMMIT PREPARED by hand from the decisions table. Nothing finishes them automatically yet.
- Prepared transactions use slots (`max_prepared_transactions = 10`) on every server, the replica included.

## Rejected
- One after the other: cheaper, but a crash between the two commits leaves a booking nobody paid for, and nobody knows (Part A).
- A saga (book, then pay, and cancel the booking if the payment fails): no blocking and no prepared transactions, but for a moment the room is booked without a deposit, and an undo step can itself fail. Worth it when a participant cannot do PREPARE at all (for example an outside card company).
- Keeping the money in the hotel database: one COMMIT would do, but the payments system belongs to someone else.
