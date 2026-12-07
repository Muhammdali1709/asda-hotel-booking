# ADR-008: a booking is a saga; each step commits in one database

## Status
Accepted (P12c). Supersedes ADR-007.

## Context
The deposit is now taken by a card company that we do not control. It offers a charge and a refund, each with a request id, but no PREPARE TRANSACTION, so the two-phase commit of ADR-007 cannot include it. P12c Step 1 also showed that an in-memory email queue loses a confirmation for good when the process dies after the booking committed.

## Decision
- A booking is a saga of three local commits, recorded in `saga_runs`: hold the room (`Pending`, which the exclusion constraint already counts), charge the card company (`c-<id>`), confirm. A declined charge releases the room (compensated). A step refused after the charge is compensated with a refund (`r-<id>`).
- The same request ids make every step safe to repeat; on start the app recovers every run that is not finished.
- A run that cannot be finished or compensated becomes `stuck`, with a note, and appears in the in-tray for a person.
- Every confirmation is written to `outbox` in the same transaction as the booking. A relay publishes it to the broker (a Redis stream) and marks it sent; the email service keeps an inbox (`emails`) so a note published twice sends one email.
- The special request carries a version vector; stale edits are refused, concurrent edits are both kept in `clashes`.

## Consequences
- No coordinator holding locks: a crashed app leaves a run that recovery continues, not a prepared transaction that blocks other guests.
- For a short time a room is held (Pending) without a deposit, and a guest can be charged and then refunded.
- Some failures cannot be undone by code: Nora's refund to a closed card is stuck, and a person must pay her back.
- Email delivery is at least once to the broker (note 9002 was published twice) and exactly once to the guest only because of the inbox.
- More tables and more moving parts: outbox, relay, broker, email service, saga runs, in-tray.

## Rejected
- Two-phase commit (ADR-007): the card company does not speak it, and it blocks while the coordinator is down.
- Charge first, then book: a guest can be charged for a room someone else got.
- Sending the email from memory after commit (P10): lost when the process dies.
- Last write wins for the special request: silently loses one of two concurrent wishes.
