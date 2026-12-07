# ADR-006: read from an asynchronous replica, except your own fresh writes

## Status
Accepted (P12).

## Context
Reads (the booking page, searches on a cache miss) can move to a streaming replica so the primary keeps its work for bookings. The replica is behind: on my laptop 4 ms when quiet, and 281–349 ms until it had the last row of a 200,000-row burst (up to 19 MB behind, docs/replica-lag.md). With replay paused, a guest who had just booked got 404 for her own reservation.

## Decision
- `POST /reservations`, `DELETE /reservations/{id}`: always the primary.
- The booking check (no clash) inside a booking: always the primary.
- `GET /reservations/{id}`: the replica, unless the browser wrote in the last 5 seconds (cookie `hotel-wrote-at`), then the primary.
- `GET /rooms/availability`: Redis first; on a miss the same rule as above.
- If the replica does not answer, read from the primary.
- Every read answers `Hotel-Read-From: primary|replica`.
- Replication stays asynchronous.

## Consequences
- Another guest can see a slightly old answer (a room still free that was booked a moment ago); the booking itself is checked on the primary, so the worst case is a 409, not a double booking.
- A cache miss read from a lagging replica can put an old answer into Redis for 30 seconds (ADR-002), so a stale search can last longer than the replica lag.
- If the primary is lost, committed bookings that the replica had not received yet are lost too, because nothing waited for the replica.
- 5 seconds is a guess, bigger than the lag I measured; a replica that falls further behind breaks read-your-writes after the window.

## Rejected
- Synchronous replication (`remote_apply`): reads are always fresh, but Step 5 showed that when the replica stops, every booking waits: Ali's request got no answer for 10 s, the commit waited on SyncRep, and he was booked without being told.
- All reads on the primary: simple and always fresh, but the replica then does nothing for load.
- Sticky reads for everyone after any write: too many reads back on the primary.
