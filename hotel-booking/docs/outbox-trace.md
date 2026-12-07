# The lost email, and the outbox that keeps it

Local setup (no Docker): hotel PostgreSQL 5442 + replica 5443, payments PostgreSQL 5444, cache Redis 6379, broker Redis 6380 (the `broker` service in docker-compose.yml). 7 Dec 2026.

## Step 1

P12b code, app started with `HOTEL_EMAIL_SECONDS=30` (the mail server takes 30 s). Booked `maya-r7.json` → 201 R101, then within ten seconds killed the app with SIGKILL (the same as `Stop-Process -Force`), and started it normally.

- `/stats` before the kill: `notificationsAccepted 1, completed 0, queued 0` (the email was in the worker). After the restart: all four counters 0. Nothing in the new process knows an email was ever owed.
- The databases: the hotel database has `R101 | Maya | R7 | Confirmed` (`GET /reservations/R101` → 200), the payments database has the 240.00 payment and Maya's balance is 260.00.
- What still knows that an email is owed: nothing. The queue was in the killed process's memory; the booking and the money are committed, the confirmation is gone for good.

## Step 2

The confirmation is now a row in `outbox`, written in the booking's own transaction. A relay publishes unsent rows to the broker (a Redis stream `notes`) and then marks them sent; the email service reads the stream with a consumer group and records each note it handled in `emails` (its inbox) before acknowledging.

Broker stopped, then `maya-r7.json` → 201 R101 at once. The outbox had `9001 | BookingConfirmed | R101 | f`, `emails` was empty, and the app printed:

```text
Email service: the broker did not answer - trying again every second.
Relay: the broker did not answer - trying again every second.
```

Broker started again; a second later:

```text
Relay: publishing again.
Email for R101 sent (note 9001).
Email service: reading again.
```

and the outbox row was `sent = t`, `emails` had `9001 | R101`. The booking never waited for the broker, and the email was not lost while it was down.

Crash between publishing and marking: app started with `HOTEL_CRASH_BEFORE_MARK=1`, `nora-r7.json` → 201 R102, and the app stopped with

```text
HOTEL_CRASH_BEFORE_MARK: note 9002 is published and not marked sent - stopping now.
```

The outbox then had 9001 sent and **9002 not sent**. Started normally:

```text
Email for R102 sent (note 9002).
Note 9002 again: already handled, no second email.
```

- outbox: 9001 t, 9002 t
- emails: 9001 R101, 9002 R102 (one email each)
- `XLEN notes` = 3, and `XRANGE notes - +` shows note 9002 twice (the relay published it before the crash and again after, because it was never marked sent)
- `XPENDING notes email` = 0: every note was acknowledged

So delivery to the broker is at least once (9002 went out twice), and the email is sent exactly once because the email service checks its inbox first.
