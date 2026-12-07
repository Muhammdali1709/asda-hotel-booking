# Two databases, one booking

Local setup (no Docker on my laptop): hotel database on PostgreSQL 15 port 5442 (its replica on 5443), payments database on a second PostgreSQL 15 on port 5444, all three with `max_prepared_transactions = 10`; `db/payments.sql` loaded into `payments`. 7 Dec 2026.

## One after the other (Step 2, Part A)

Omar books R8 for the night of 24 December: booking R901 and a deposit of 120 EUR. Two psql sessions, one per database; both pieces of work done, then the hotel database commits and the payments session quits (`\q`) before its COMMIT.

| Moment | Hotel database | Payments database |
|---|---|---|
| Both pieces of work done | R901 inserted, not committed | 120 taken from Omar, payment row inserted, not committed |
| The hotel database commits | R901 committed, everybody sees it | still open |
| The "app" dies before the second COMMIT (`\q`) | `R901 \| Omar \| R8 \| 2026-12-24 \| Confirmed` | rolled back: `payments_for_r901 = 0`, Omar still has 500.00 |

A booking nobody paid for. No table, log or process knows the payment belonged to R901, so nothing will ever finish it. I deleted R901 by hand (`DELETE FROM reservations WHERE id = 'R901'`), which only works because I knew.

## Promises first (Step 2, Part B)

The same job as R902, with `PREPARE TRANSACTION 'booking-R902'` and `PREPARE TRANSACTION 'payment-R902'` instead of COMMIT, then `\q` in both sessions and two new sessions.

| Moment | Hotel database | Payments database |
|---|---|---|
| Both prepared | `booking-R902` in `pg_prepared_xacts`; `r902_visible = 0` | `payment-R902` in `pg_prepared_xacts`; Omar still shows 500.00 |
| Both sessions closed and reopened | still prepared | still prepared |
| Decision written | `decisions`: R902 commit | – |
| `COMMIT PREPARED` on both | R902 Confirmed | payment R902 120.00, Omar has 380.00; nothing left prepared on either side |

The promises belonged to the databases, not to the sessions that made them, so the job could still be finished after both "crashed".

## The coordinator killed between the phases (Step 5)

App started with `HOTEL_CRASH_BETWEEN_PHASES=1`. Booking `maya-r7.json`: curl got no answer (the connection closed), and the app's last line was:

```text
HOTEL_CRASH_BETWEEN_PHASES: booking-R105 and payment-R105 are prepared and the decision is written; stopping before either database is told.
```

What was left:

```text
hotel:     booking-R105 | 2026-12-07 19:14:22.206759+05 | hotel | hotel
payments:  payment-R105 | 2026-12-07 19:14:22.207597+05 | hotel | payments
Maya's balance: 260.00   (the 240 for R105 is set aside, not taken)
decisions: R105 | commit | 2026-12-07 19:14:22.21089+05
```

Then I started the app normally and booked `omar-r7.json` (R7, 13–15 Nov, sharing the night of the 13th with Maya's prepared R105). His request did not answer. On the hotel database:

```text
 pid  | blocked_by | wait_event_type |  wait_event   | query
 9330 | {0}        | Lock            | transactionid | INSERT INTO reservations VALUES ($1, $2, $3, $4, $5, $6, $7)
```

Omar waits for "process 0": no session holds the lock, the prepared transaction does. Locks with no pid on the hotel database (six, all granted, virtual transaction 4/256): `reservation_ids` RowExclusive, `reservations` AccessShare and RowExclusive, `reservations_no_overlap` AccessShare, `reservations_pkey` AccessShare, and the transaction id Exclusive. On payments four (3/10): `accounts` and `accounts_pkey` RowExclusive, `payments` RowExclusive, transaction id Exclusive. Nobody will ever release them on their own: the coordinator that would have sent COMMIT PREPARED is gone.

Finishing it by hand: the decisions table says `R105 commit`, so `COMMIT PREPARED 'booking-R105'` on the hotel database and `COMMIT PREPARED 'payment-R105'` on payments. Omar's request answered at once, 2.1 s after it was sent: `409 Unavailable`. Afterwards R7 12–14 is Maya's R105, Maya has 20.00, Omar still 380.00, and `pg_prepared_xacts` is empty on both databases.

Had the decisions table had no row for R105, the safe answer would have been ROLLBACK PREPARED on both (nobody was ever told to commit).
