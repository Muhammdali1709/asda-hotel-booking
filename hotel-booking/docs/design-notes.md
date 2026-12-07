# P03 design notes

## Why design before code
Low-level design decides which classes the program has, what data each class keeps, which methods it offers and which class calls which, before the code is typed. Then one rule (like the overlap check) has one home and every screen calls it.

## Where the methods live
- `cancel()` lives in `Reservation`, because cancelling only changes the reservation's own status (Confirmed → Cancelled) and nothing else needs to be touched.
- `hasOverlap()` lives in `ReservationStore`, because only the store can see all reservations of a room; one reservation alone cannot know about the others.

## Activity traces
- Omar, R7, 13–15 Nov (Maya has 12–14): check-out after check-in? Yes. A Confirmed booking shares a night? Yes, the night of the 13th → ends at "Unavailable · save nothing".
- Nora, R7, 14–16 Nov (Maya has 12–14): check-out after check-in? Yes. A Confirmed booking shares a night? No, Maya leaves on the 14th → save as Confirmed, send email → "Accepted R102".
- Omar, R8, 15–15 Nov: check-out after check-in? No, 15 is not after 15 → ends at "InvalidDates · save nothing". The second diamond is never reached.

## Prediction
Nora R7 14–16: Accepted, id R102 (R101 is Maya's, Omar's request saved nothing, so the next id is R102).
Result: "Nora books R7 14-16 Nov: Accepted R102". The prediction was right.

## The race
Prediction: R7 will have 2 Confirmed reservations for 12–14 November, because the half-second pause comes after the check.

Result:
```
Maya and Omar both book R7 for 12-14 Nov at the same moment...
Maya: Accepted R101
Omar: Accepted R102
Confirmed reservations for R7 on 12-14 Nov: 2
Double booking! Both requests checked before either one saved.
```

What happened: both requests ran `hasOverlap` on an empty store and got false, and only then each one saved its own reservation, so R7 has two guests on the same nights. The problem sits between `store.hasOverlap(room, stay)` and `store.save(reservation)` in `reserve`: the answer of the check is already old when the save happens (check, then act).
