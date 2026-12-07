# The confirmation email, taken out of the request

All runs: `HOTEL_EMAIL_SECONDS=1` (the simulated mail server needs one second per email), local PostgreSQL and Redis, empty database, `dart run tool/burst.dart` (30 legal bookings, one after another, then `GET /stats`). 7 Dec 2026.

## What the email was costing the guest

BookingService called the email sender directly, inside the request:

```text
Accepted: 30
Rejected: 0
Slowest booking: 1095 ms
Total: 30.5 s
```

Every guest waited about one second for an email they do not need to wait for; 30 bookings took 30.5 s, because each request held its HTTP answer until the mail server was done.

## With a queue in front of the sender

`QueuedNotificationSender` puts the confirmation in an in-memory queue and returns; one background worker sends it. One booking (`maya-r7.json` with curl): `status 201 in 0.044680 s`, about 45 ms instead of one second.

## Why an unbounded queue is not the answer

`HOTEL_QUEUE_CAPACITY=10000`, same burst:

```text
Accepted: 30   Rejected: 0   Slowest booking: 80 ms   Total: 0.2 s
"notificationsAccepted":30,"notificationsRejected":0,"notificationsCompleted":0,"notificationsQueued":29
```

All 30 bookings were fast, but 29 emails were waiting in memory behind a worker that can do one a second. A burst of thirty thousand would put thirty thousand jobs in memory: the queue keeps growing for hours, the app's memory grows with it, and a crash loses all of them at once.

## With a bound, and counted rejections

Default capacity 10:

```text
Accepted: 30   Rejected: 0   Slowest booking: 78 ms   Total: 0.2 s
"notificationsAccepted":11,"notificationsRejected":19,"notificationsCompleted":0,"notificationsQueued":10
```

All 30 bookings still succeeded (201). The queue took 11 emails (one in the worker, ten waiting), refused 19 at once without waiting, and counted them. accepted + rejected = 30, queued = 10 (not above the bound).

Eleven seconds later:

```text
"notificationsAccepted":11,"notificationsRejected":19,"notificationsCompleted":11,"notificationsQueued":0
```

accepted = completed, nothing waiting.

`rejected` above zero in normal running means the worker cannot keep up with the bookings: guests are booked but some will not get an email, so it needs a person to look (more workers, a faster provider, or a retry later), not silence.

## What stopping the app does

Burst, then Ctrl+C (SIGINT) while 10 emails were still queued:

```text
Draining the notification queue...
Notification worker stopped. accepted=11 completed=11 queued=0
```

The app took 11.0 s to stop: it refused new work and finished the emails it had already accepted, then exited.

## What this design still loses

The queue lives in the app's memory. If the process is killed (power cut, `kill -9`, a crash) instead of stopped with Ctrl+C, every queued email is gone and nothing records that it was owed: the booking is Confirmed in PostgreSQL but the guest never hears about it. The 19 rejected emails are only counted, not kept. The fix is a transactional outbox: write the email to a table in the same transaction as the booking, and let a separate relay send it, so a committed booking always has its email written down.
