# Requirements: hotel booking app, version 1

Dates are half-open: the check-in night counts, the check-out day does not. 12–14 November = the nights of the 12th and the 13th.

## R1 · Search
A guest or receptionist can list the rooms that are free for given dates.
Check: empty hotel, 12–14 November → R7, R8.
Proof: Free rooms 12-14 Nov: R7, R8

## R2 · Book
A guest or receptionist can book a free room. The app answers with a reservation id.
Check: Maya books R7 for 12–14 November → Accepted R101.
Proof: Maya books R7 12-14 Nov: Accepted R101

## R3 · No clash
A room never has two Confirmed bookings on the same night. Check-out must be after check-in.
Check: Omar asks for R7 on 13–15 → Unavailable. 15–15 → InvalidDates.

More examples:
- Maya R7 12–14 → Confirmed (already booked: nights of the 12th and 13th)
- Omar R7 13–15 → Unavailable (both need the night of the 13th)
- Nora R7 14–16 → Accepted (she arrives the day Maya leaves, no shared night)
- R8 is booked for 20–22 November. Ali asks for R8 22–25 → Accepted (the 22nd is check-out day of the first guest, no shared night)
- R8 is booked for 20–22 November. Lola asks for R8 19–21 → Unavailable (both need the night of the 20th)

Proof: Omar books R7 13-15 Nov: Unavailable
Proof: Omar books R8 15-15 Nov: InvalidDates

## R4 · Cancel
A booking can be cancelled. It is kept as Cancelled and no longer blocks the room.
Check: Maya cancels R101 → R7 is free again for 12–14.
Proof: Maya cancels R101: True, then Free rooms 12-14 Nov: R7, R8

## R5 · View
A booking can be looked up by its id.
Check: R101 → Maya, R7, 12–14 November, Confirmed.
Proof: Maya cancels R101: True (cancel first finds R101 by its id with `store.find`, so the lookup works)

## R6 · Failed message
If the confirmation cannot be sent, the booking stays saved and Accepted, and the failure is reported.
Check: the sender fails while Maya books R7 for 12–14 November → Accepted R101, notificationFailed = true, the store still holds 1 reservation.
Proof: test "a failed confirmation keeps the booking" passes.
