# Cache experiment: the free-room search

Setup: my MacBook (Apple silicon), the app with `HOTEL_DB_PORT=5442 dart run bin/main.dart`, local PostgreSQL 15 and Redis 8 (no Docker on this laptop), empty database (R7 and R8 free). `tool/measure.dart` sends 1,000 searches for 12–14 Nov one after the other and reads `GET /stats` before and after. 7 Dec 2026.

| Run | Average | p95 | Total | Database queries | Cache hits | Cache misses |
|---|---|---|---|---|---|---|
| No cache | 0.8 ms | 1.3 ms | 0.8 s | 2,000 | 0 | 1,000 |
| Cache-aside, TTL 30 s | 0.6 ms | 0.9 ms | 0.6 s | 2 | 999 | 1 |

For the "No cache" row the search ran with a cache store that never keeps anything, so every search went to PostgreSQL (2 queries a search: one per room). Then the real Redis store was put back, `redis-cli FLUSHALL`, and the same 1,000 searches ran again.

- Both runs meet S1 by far (p95 ≤ 1 s): 1.3 ms and 0.9 ms. With one user and two rooms the database is not slow yet; the time is mostly HTTP.
- The cache removed 1,998 of 2,000 database queries (99.9%); only the first search of the 30-second window reached PostgreSQL. With 40 rooms that is 40 queries a search saved, which is what matters at the 133 queries a second from capacity.md.

## Stale result

Without invalidation (the `cache.invalidate()` lines taken out of POST and DELETE), empty database, Redis flushed, four requests within 30 seconds:

| # | Request | Answer | What it means |
|---|---|---|---|
| 1 | search 12–14 Nov | 200, R7 and R8 | cache miss: PostgreSQL answers, Redis keeps a copy for 30 s |
| 2 | Maya books R7 12–14 (`maya-r7.json`) | 201 R101 | saved in PostgreSQL; Redis is not told |
| 3 | search 12–14 Nov | 200, **R7** and R8 | stale: the copy from request 1 is served, R7 is already Maya's |
| 4 | Omar books R7 12–14 | 409 Unavailable | the booking reads PostgreSQL, not the cache, so R3 still holds |

So a stale search is only annoying (Omar sees R7, then is refused), it never makes a double booking, because booking never reads the cache.

## After invalidation

`cache.invalidate()` runs after an accepted POST and after a 204 DELETE. It increments `availability:version`, so the next search builds a new key (`availability:v1:...`) and misses. Same four requests:

| # | Request | Answer |
|---|---|---|
| 1 | search 12–14 Nov | 200, R7 and R8 |
| 2 | Maya books R7 12–14 | 201 R101 |
| 3 | search 12–14 Nov | 200, **R8 only**: fresh |
| 4 | Omar books R7 12–14 | 409 Unavailable |

With the invalidate line removed from POST, the test "a booking and a cancel make the next search fresh" failed (`Actual: ... "number":"R7" ...` where only R8 was expected); with it back, 17 green.

## Hot key and the next bottleneck

1,000 searches for New Year (31 Dec–2 Jan): again 2 queries, 999 hits, p95 0.9 ms. `KEYS availability:*` showed one key per searched stay, all on the same version, plus `availability:version`. Lola then booked R8 for New Year (201 R102) and one more search answered R7 only: a new key `availability:v2:2026-12-31:2027-01-02` appeared next to the old `v1` key, and the old keys were gone 30 seconds later (TTL), leaving only `availability:version`.

What this shows:
- On a New Year sale everybody searches the same dates, so one Redis key gets almost all reads (a hot key). One Redis node serves it fine here, but at a real sale it is a single point that all searches lean on; a short TTL, a local in-app copy or replicas would spread it.
- Every booking or cancel anywhere changes `availability:version`, so it empties the cache for **all** stays, not only the booked one. At peak with many bookings the hit rate drops and the database work comes back; that is the next bottleneck. A finer key (per date range or per room) would invalidate less.
- Old versions are not deleted, they only expire, so Redis memory holds up to 30 s of dead keys.
