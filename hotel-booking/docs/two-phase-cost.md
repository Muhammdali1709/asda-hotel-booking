# What a promise costs

`HOTEL_DB_PORT=5442 HOTEL_PAYMENTS_PORT=5444 dart run tool/commit_cost.dart`: one row in each database, 200 times each way (taking turns), after 20 warm-up rounds. Both PostgreSQL servers run natively on my MacBook (no Docker), 7 Dec 2026.

| Run | One after the other (median) | Two-phase commit (median) | Two-phase adds | p95 one after the other | p95 two-phase |
|---|---|---|---|---|---|
| 1 | 0.7 ms | 1.1 ms | 0.4 ms | 1.0 ms | 1.7 ms |
| 2 | 0.8 ms | 1.2 ms | 0.4 ms | 1.2 ms | 1.9 ms |
| 3 | 0.7 ms | 1.1 ms | 0.4 ms | 1.0 ms | 1.6 ms |

Two-phase commit took about 1.5 times as long here (the course laptop, with Docker, measured about 2.5 times: 5.2 ms against 12.8 ms). It waits for five writes to disk instead of two: PREPARE on both, the decision row, COMMIT PREPARED on both; each waits for its own flush, and the locks are held across all of them. What the number does not show: the locks a prepared transaction keeps while the coordinator is down (Step 5: forever, until a person acts), and that between two cities every one of the five steps would also wait for the network. My absolute numbers are small because native PostgreSQL on macOS flushes to the SSD cache quickly; the ratio is what matters.
