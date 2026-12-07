# Requirements: concert ticket booking app, version 1

## Three functional needs

### N1 · See availability
- Start: Friday's concert is listed with capacity 20 and 17 confirmed bookings.
- Action: Alex selects Friday.
- Visible result: "Friday: 3 tickets left right now."
- Saved data: nothing changes. The number is information at that moment, not a promise that a later booking will succeed.

### N2 · Book one ticket
- Start: Friday has 19 confirmed bookings for 20 tickets; Alex has none.
- Action: Alex clicks Book for Friday.
- Visible result: "Confirmed. Your reference is B42."
- Saved data: one new booking B42 (Alex, Friday, Confirmed); Friday now has 20 confirmed bookings.

### N3 · Check my booking
- Start: B42 is saved for Alex and Friday.
- Action: Alex opens My bookings.
- Visible result: B42, Friday, Confirmed (and "Email pending" if the email was not sent yet).
- Saved data: nothing changes; no new booking is saved.

## Two booking rules (invariants)

### Rule C · Capacity
For each concert, the number of confirmed bookings is never more than that concert's capacity. It must be true in the saved data, not only on the screen.

Check against the last-ticket story: Friday has 20 tickets and 19 confirmed bookings. Alex and Emma click Book while their requests overlap. Expected: one new confirmation, one "Sold out", saved count 20.

### Rule D · No duplicate
One customer has at most one confirmed booking for the same concert in version 1.

Check against the repeat click: Alex already has B42 for Friday and his app sends the same request again. Expected: the answer is B42 again, no second booking is saved for Alex and Friday.

Meaning used by both rules: Confirmed means a saved booking, not an email and not a green banner.

## Sold-out requirement (pair task)

- Start: Friday has 20 confirmed bookings for 20 tickets.
- Action: Emma clicks Book for Friday.
- Result: Emma sees "Sold out". No new booking is saved and Friday stays at 20 confirmed bookings.

## Three quality concerns

| Concern | Condition | Action | Observable result |
|---|---|---|---|
| Accessibility | Alex uses only the keyboard (Tab and Enter) | selects Friday, books, moves to the result | he finishes the booking and the result text can be read by a screen reader |
| Recovery | Alex's phone shows "We could not get a result" after a timeout | he opens My bookings before trying again | he sees whether B42 exists, so he does not book twice |
| Clarity | B42 is saved but the email provider failed | Alex opens B42 | the screen says "Booking confirmed" and separately "Email pending" |

Proposed (not measured): response time. Workload and target are "to agree" with Claire, for example "20 booking requests in one test environment, time from request to visible result". No speed claim is made for an app that does not exist yet.

## Evidence labels

- Proposed: we plan to test two overlapping requests for the last ticket.
- Simulated: the classroom model saved 21 bookings for 20 tickets when both requests used an old count.
- Observed: nothing yet, there is no running app in P01.
