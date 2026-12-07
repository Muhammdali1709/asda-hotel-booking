# The booking as a saga

The card company (the payments database) cannot do PREPARE TRANSACTION, so the two-phase commit coordinator is gone. A booking is now three local commits, with its progress in `saga_runs`:

1. hold the room: reservation `Pending` (the exclusion constraint counts Pending too), run `room_reserved`
2. charge the deposit at the card company: request `c-<id>`, 120 EUR a night
3. confirm: reservation `Confirmed`, run `done`

If the charge is declined, the compensation lets the room go (`Cancelled`) and the run ends `compensated`. If a later step is refused after the money was taken, the compensation is a refund `r-<id>`.

## Step 3

| Request | Answer | reservations | saga_runs | card company (charges) | balance |
|---|---|---|---|---|---|
| Maya, `maya-r7.json` | 201 R101 | R101 Maya R7 Confirmed | R101 done, c-R101, Booked | c-R101 charge 240.00 | Maya 260.00 |
| Ali, `ali-r7.json` | 402 DepositDeclined ("The card company declined the deposit for this stay. Nothing was taken.") | R102 Ali R7 Cancelled | R102 compensated, c-R102, DepositDeclined | c-R102 declined 0.00 | Ali still 100.00 |

Ali's room was held for a moment (Pending) and then let go; nothing was taken from him.

## Step 4: a refund that cannot be made

App started with `HOTEL_CRASH_AFTER_CHARGE=1`, then `nora-r8.json`: curl got no answer (exit code 52, empty reply), and the app's last line was

```text
HOTEL_CRASH_AFTER_CHARGE: c-R103 is charged and the run still says room_reserved - stopping now.
```

Left behind: run `R103 | room_reserved | c-R103`, reservation `R103 | R8 | 2026-11-20 | 2026-11-22 | Pending`, and at the card company `c-R103 | charge | 240.00`. A Pending reservation still holds the room: a direct insert for R8 21–23 Nov was refused by `reservations_no_overlap`.

While the app was down the world changed: the front desk took R8 out of service (`UPDATE rooms SET in_service = false WHERE number = 'R8'`) and Nora's card was closed (`UPDATE accounts SET closed = true ...`). Started the app normally; its first line:

```text
Recovery: R103 was room_reserved, now stuck.
```

- run: `R103 | stuck | RoomWithdrawn | refund r-R103 refused: the card is closed`
- reservation R103: Cancelled (the room cannot be confirmed any more)
- card company: still only `c-R103 | charge | 240.00` (recovery did not charge twice, because the request id `c-R103` is the same)
- Nora: balance 260.00, card closed

The in-tray (`saga_runs WHERE state NOT IN ('done', 'compensated')`) shows exactly this one run.

What Nora is owed: her 240 EUR deposit. She has no booking (R8 was withdrawn) and the automatic refund cannot reach a closed card. No code can finish this: a person at the hotel (the front desk or the accounts office) has to contact Nora and pay the 240 EUR back another way, for example by bank transfer, and then close the run. The hotel pays it, because the hotel took the money and cancelled the stay.
