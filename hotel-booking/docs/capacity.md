# Capacity estimate

These are estimates from assumptions, not measurements. P08 measures the real app.

## Assumptions

| Assumption | Value | Why |
|---|---|---|
| Visitors a day | 1,440 | about one visitor a minute on the booking page |
| Searches per visitor | 20 | guests try several date pairs before choosing |
| Bookings a day | 20 | 40 rooms, stays of about two nights |
| Peak factor | 10 | Friday evenings and holiday sales |
| Database queries per search | 40 | `findFreeRooms` asks the store once per room, 40 rooms |

## Results

| What | How | Result |
|---|---|---|
| Searches, average | 1,440 × 20 = 28,800 a day ÷ 86,400 s | 0.33 searches a second |
| Searches, peak | 0.33 × 10 | 3.33 a second = 200 a minute (the 200 guests of S1) |
| Database queries, peak | 3.33 × 40 | 133 queries a second |
| Storage for reservations | 20 bookings × 365 days × about 600 bytes | 4.38 MB a year |
| Bandwidth, peak | 3.33 × 2 KB of JSON; 0.17 page views a second × 2 MB of photos | 6.67 KB/s for search, 333 KB/s for photos |

The database does most of the work at peak (133 queries a second for only 3.33 searches), so the search is the first thing to watch. Storage is tiny.

## To measure later
- p95 response time of 1,000 searches for 12–14 Nov, target ≤ 1 s (S1): P08.
- How many database queries one search really costs (GET /stats): P08.
