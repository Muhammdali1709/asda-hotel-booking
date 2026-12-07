# Scope: concert ticket booking app, version 1

Fictional brief: a small concert organiser (Claire) takes ticket requests through messages and cannot keep an accurate list. We plan a small app so customers can reserve tickets online.

Classroom rules for version 1: 20 tickets per concert, no numbered seats, one ticket per customer per concert, no payment.

## People, needs and first-version scope

| Person | Action | Result they need |
|---|---|---|
| Customer Alex (or Emma) | asks for a ticket for Friday's concert | an honest answer: Confirmed with a booking reference, or Sold out |
| Organiser Claire | opens the confirmed list for Friday | the list matches the saved confirmed bookings, never more than the capacity |
| Support worker Daniel | looks up booking B42 when Alex is not sure what happened | enough information (customer, concert, status, email status) to explain the result without creating another booking |

### Included in version 1

1. A customer can see a concert and how many tickets it says are left right now.
2. A customer can request one ticket and gets a clear result (Confirmed + reference, Sold out, or Already booked).
3. A customer can open My bookings later and find the saved booking.

### Not included (later or unresolved)

- Payment.
- Cancellation.
- Waiting list.
- Numbered seats.
- More than one ticket per customer for the same concert.

## Unresolved policies (Claire decides)

| Question | Why it matters | Owner | Status |
|---|---|---|---|
| If a customer cancels, does someone on a waiting list get the ticket first, or is it simply free again? | The capacity rule needs to know when a cancelled ticket counts as free again. | Claire | unresolved, no cancellation or waiting list in v1 |
| Can a customer cancel, and until when before the concert? | Decides when capacity goes up again. | Claire | unresolved |
| Is "one ticket per customer" the permanent rule or only for version 1? | A future multi-ticket feature needs different duplicate rules. | Claire | unresolved, v1 keeps one ticket |
