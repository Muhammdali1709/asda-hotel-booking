# The interleaving that double-books R7

## What I ran

App started with `HOTEL_SLOW_STEP=1 HOTEL_DB_PORT=5442 dart run bin/main.dart` (one second between the check and the save), database without the rule yet, then `dart run tool/race_http.dart` (Omar's request leaves 0.5 s after Maya's):

```text
Two bookings for R7, 2026-11-12 to 2026-11-14, sent at the same moment.

Maya -> 201 Created {"id":"R101","status":"Confirmed","notificationFailed":false}
Omar -> 201 Created {"id":"R102","status":"Confirmed","notificationFailed":false}

Confirmed reservations for R7 on 12-14 Nov: 2
DOUBLE BOOKED: the room has two confirmed reservations for the same nights.
```

```text
  id  | guest_name | room |  check_in  | check_out  |  status
------+------------+------+------------+------------+-----------
 R101 | Maya       | R7   | 2026-11-12 | 2026-11-14 | Confirmed
 R102 | Omar       | R7   | 2026-11-12 | 2026-11-14 | Confirmed
```

## What each request did, in time order

| Time | Maya's request | Omar's request | Confirmed rows for R7 12–14 |
|---|---|---|---|
| 0.0 s | POST arrives, `reserve` checks the dates: valid | – | 0 |
| 0.0 s | `hasOverlap(R7, 12–14)`: `SELECT count(*)` → 0 | – | 0 |
| 0.0 s | waits the slow step (1 s) | – | 0 |
| 0.5 s | still waiting | POST arrives, dates valid | 0 |
| 0.5 s | still waiting | `hasOverlap(R7, 12–14)` → 0 (Maya has not saved) | 0 |
| 1.0 s | `nextReservationId()` → R101, `INSERT` R101, 201 | waiting | 1 |
| 1.5 s | – | `nextReservationId()` → R102, `INSERT` R102 on its old "0" | 2 |
| 1.5 s | – | answers 201 | 2: R3 is broken |

Anomaly: **write skew**. Both requests read the same fact ("no confirmed booking overlaps"), each writes a different new row based on it, and together the two writes break a rule that neither write breaks alone.

Repeatable Read does not stop it: each transaction sees its own snapshot in which no overlap exists, and the two INSERTs touch different rows, so there is no conflict on any row for PostgreSQL to detect (only Serializable checks this kind of read/write dependency).

`SELECT ... FOR UPDATE` on the reservations does not help: it locks the rows the query returns, and the overlap query returns no rows. A row that does not exist yet cannot be locked.

## The four repairs, and what each one cost

| Repair | Stopped it? | What it cost (measured) |
|---|---|---|
| In-process lock (the list store checks and appends in one step, `--race` with the list store) | With one instance, yes. With two, no. | `--race` printed "Only one guest has R7." But two copies of the app (5080 and 5081) on the same database double-booked again: R101 and R102 both Confirmed. Each process has its own lock. |
| `SELECT ... FOR UPDATE` on a guard row | Yes | Omar's `FOR UPDATE` waited **0.91 s** (0.11 s → 1.02 s) until Maya committed, then his overlap check saw 1 and he inserted nothing. Every booking for the same room waits in a queue behind the one holding the lock. |
| Optimistic version check | Yes | Nobody waited. Both read `version = 0`; Omar's `UPDATE ... WHERE version = 0` matched 1 row and he booked; Maya's matched **0 rows** in 0.002 s, she rolled back, read version 1 and the overlap 1 again and refused. The loser has to retry the whole check. |
| Exclusion constraint `reservations_no_overlap` | Yes, also across two instances | Would not switch on while the table held a double booking (`could not create exclusion constraint`); I had to cancel R105 first. Covers only a rule inside one table. The app must map SQLSTATE 23P01 to a clean 409. After that: Maya 201, Omar 409, one Confirmed row, with two instances. |

Under the table: a rule that several processes must obey has to live in the one thing they all share, the database. A lock inside one app process only protects that process.

### FOR UPDATE, both sessions (two psql sessions, my run)

```text
 0.01s A(Maya) BEGIN
 0.01s A(Maya) FOR UPDATE returned (holds the lock)
 0.01s A(Maya) overlap check sees 0
 0.11s B(Omar) BEGIN, FOR UPDATE ... waiting
 1.02s A(Maya) INSERT R103, COMMIT
 1.02s B(Omar) wait ended after 0.91 s, holds the lock
 1.02s B(Omar) overlap check sees 1 -> nothing inserted
```

### Version check, both sessions (my run)

```text
 0.01s A(Maya) BEGIN, reads version = 0
 0.01s A(Maya) overlap check sees 0 (nothing waits)
 0.11s B(Omar) BEGIN, reads version = 0
 0.12s B(Omar) overlap check sees 0
 0.12s B(Omar) UPDATE ... WHERE version = 0 -> UPDATE 1
 0.12s B(Omar) INSERT, COMMIT
 0.92s A(Maya) UPDATE ... WHERE version = 0 -> UPDATE 0 (0.002 s, no wait)
 0.92s A(Maya) ROLLBACK, start again
 0.93s A(Maya) retry reads version = 1
 0.93s A(Maya) retry overlap check sees 1 -> refuses: Unavailable
```

### The constraint

```text
ALTER TABLE reservations ADD CONSTRAINT reservations_no_overlap EXCLUDE USING gist (...)
ERROR:  could not create exclusion constraint "reservations_no_overlap"
DETAIL:  Key (room, daterange(check_in, check_out, '[)'::text))=(R7, [2026-11-12,2026-11-14)) conflicts with key ...
```

After `UPDATE reservations SET status = 'Cancelled' WHERE id = 'R105'` the same `ALTER TABLE` worked. A direct insert in psql that skips the app is refused:

```text
INSERT INTO reservations VALUES ('R999', 'Ali', 'ali@example.com', 'R7', '2026-11-13', '2026-11-15', 'Confirmed')
ERROR:  conflicting key value violates exclusion constraint "reservations_no_overlap"
```

Race again with the constraint, two instances:

```text
Maya -> 201 Created {"id":"R101","status":"Confirmed","notificationFailed":false}
Omar -> 409 Conflict {"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}

Confirmed reservations for R7 on 12-14 Nov: 1
CORRECT: one booking was accepted and one was refused.
```
