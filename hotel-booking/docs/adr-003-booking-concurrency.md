# ADR-003: the database enforces "one room, one night, one guest"

## Status
Accepted (P09).

## Context
R3 says a room never has two Confirmed reservations that share a night. The app checks (`hasOverlap`) and then saves; my race tool showed two requests 0.5 s apart both passing the check and both saved (R101 and R102 for R7, 12–14 Nov). The hotel will run more than one copy of the app, so the rule must hold across processes.

## Decision
An exclusion constraint in PostgreSQL: `reservations_no_overlap EXCLUDE USING gist (room WITH =, daterange(check_in, check_out, '[)') WITH &&) WHERE (status = 'Confirmed')` (needs `btree_gist`). The PostgreSQL store maps SQLSTATE 23P01 to `OverlapRejected`, and `BookingService` answers `Unavailable` (409). The normal pre-check stays, so the usual case still gets a clean 409 without an error. Reservation ids come from the sequence `reservation_ids`, not from counting rows.

## Alternatives considered
- In-process lock: only one process is protected; with two instances on one database the double booking came back (2 Confirmed rows).
- `SELECT ... FOR UPDATE` on a guard row per room: correct, but bookings for one room queue; the second session waited 0.91 s. Every code path must remember to take the lock first.
- Optimistic version column: nobody waits, but the loser must retry the whole check (UPDATE matched 0 rows), and again every code path must remember to bump the version.

## Consequences
- No code path can break R3 any more: not a new endpoint, not a script, not psql (a direct INSERT was refused).
- The constraint could not be added until the duplicate rows were cleaned up: I had to cancel R105 first.
- It only works because the rule lives inside one table; a rule across tables or databases needs another tool.
- PostgreSQL-specific (`btree_gist`, `daterange`).

## When to revisit
If a rule needs data from more than one table (for example room out of service plus reservations), or if bookings move to a database without exclusion constraints.
