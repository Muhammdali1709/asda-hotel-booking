# ADR-002: cache the free-room search in Redis, never the booking

## Status
Accepted (P08).

## Context
capacity.md estimated 3.33 searches a second at peak and 40 database queries per search with 40 rooms: 133 queries a second for a read that changes rarely. Measured on my laptop with 2 rooms: 2,000 queries for 1,000 searches, p95 1.3 ms.

## Decision
- Cache-aside for `GET /rooms/availability` only: read Redis first, on a miss ask PostgreSQL and keep the answer for 30 seconds.
- Key `availability:v{version}:{checkIn}:{checkOut}`; every accepted booking and every cancel increments `availability:version`, so the next search misses.
- Booking and cancel never read the cache; the no-clash rule (R3) is always checked in PostgreSQL.

## Consequences
- Measured: 1,000 searches cost 2 database queries instead of 2,000 (999 hits), p95 1.3 ms → 0.9 ms.
- A search can still be wrong for a short time if a change does not invalidate (seen in the stale-result test: R7 shown after Maya booked it). The guest is then refused with 409, not double-booked.
- One version for the whole hotel: one booking clears the cache for every stay, so busy days get fewer hits. Old keys stay in memory until their 30 s run out.
- New moving part: if Redis is down, searches fail (not handled yet).

## Rejected
- No cache: simplest, but 40 queries per search at peak.
- Long TTL without invalidation: fewer misses, but stale answers for minutes.
- Caching the booking check too: would allow double bookings from a stale copy.

## When to revisit
If the hit rate falls on busy days (many bookings), use a key per room or per date range; if Redis becomes the bottleneck, add read replicas or a small in-app copy.
