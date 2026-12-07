# How far behind the replica runs

No Docker on my laptop, so the two servers are local PostgreSQL 15 instances: the primary on port 5442 and a replica on 5443 made with `pg_basebackup -h localhost -p 5442 -U hotel -R -X stream -S replica --checkpoint=fast` (the same command the `replica` service in docker-compose.yml runs). The app ran with `HOTEL_DB_PORT=5442 HOTEL_REPLICA_PORT=5443`. 7 Dec 2026.

Checks: `pg_stat_replication` on the primary → `walreceiver | streaming | async`; `SELECT pg_is_in_recovery()` on the replica → `t`; an INSERT on the replica → `ERROR: cannot execute INSERT in a read-only transaction`; the replica's log has `started streaming WAL from primary at 0/8000000 on timeline 1`.

Measured with `SELECT replay_lag, pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn) AS bytes_behind FROM pg_stat_replication` on the primary; a burst is `INSERT INTO lag_probe SELECT g, md5(g::text) FROM generate_series(1, 200000) g`.

| Moment | replay_lag | bytes_behind |
|---|---|---|
| Quiet, nothing written for a while | 4 ms | 0 |
| Straight after burst 1 | 81 ms | 9,835,664 |
| One second after burst 1 | 36 ms | 0 |
| Straight after burst 2 | 207 ms | 19,024,160 |
| One second after burst 2 | 62 ms | 0 |
| Straight after burst 3 | 186 ms | 17,341,904 |
| One second after burst 3 | 57 ms | 0 |

The replica had all rows of each burst 281 ms, 349 ms and 345 ms after the burst was sent (I polled `count(*)` on the replica).

Right after a large write I trust `bytes_behind`: it is the distance between where the primary's log is now and where the replica has replayed, measured at this moment. `replay_lag` describes the last change the replica already confirmed, so straight after a burst it can still show a small, old number while 19 MB are not replayed yet.

## When the replica stops

- Experiment 1, asynchronous (how the hotel runs): with the replica stopped, `GET /reservations/R101` answered 200 with `Hotel-Read-From: primary` (the app logged "The replica did not answer ...; reading from the primary"), and booking `nora-r7.json` answered `201 in 0.005959 s`. Bookings never wait for the replica.
- Experiment 2, synchronous (`synchronous_standby_names = '*'`, `synchronous_commit = 'remote_apply'`, `sync_state = sync`): booking `nora-r8.json` answered `201 in 0.006725 s` and an immediate read without a cookie found R104 on the replica. Then I stopped the replica and booked `ali-r7.json`: no answer (`000 in 10.001431 s`, curl gave up after 10 s). `pg_stat_activity` showed the `COMMIT` waiting on `IPC | SyncRep`, and Ali's bookings counted 0. After starting the replica the count was 1: Ali has a booking he was never told about. Both settings were reset; `sync_state` is `async` again.
