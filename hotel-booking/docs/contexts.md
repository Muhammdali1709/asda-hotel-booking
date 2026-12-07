# Hotel contexts

## Words

| Word | Meaning here | Name in our code |
|---|---|---|
| Stay | check-in to check-out, half-open: 12–14 Nov = the nights of the 12th and 13th | `DateRange` (checkIn, checkOut) |
| Reservation | a guest + a room + a stay + a status, with an id like R101 | `Reservation` (id, guest, room, stay, status) |
| Confirmed | the room is promised to this guest for these nights | `ReservationStatus.confirmed` |
| Guest | the person who sleeps in the room and gets the confirmation | `Guest` (name, email) |
| Room | a room the hotel sells, known by its number, like R7 | `Room` (number, type) |
| Room type | the kind of room: Standard or Deluxe | `Room.type` |
| Nightly price | what one night in a room costs; depends on the room type | not in code yet |
| Out of service | a room that is not sold for now (repair, cleaning) | not in code yet |
| Cancelled | the promise is withdrawn; the nights are free again, the record is kept | `ReservationStatus.cancelled` |
| Book | ask for a room for a stay; the answer is Accepted, Unavailable or InvalidDates | `BookingService.reserve(guest, room, stay)` |
| Cancel | withdraw a Confirmed reservation by its id | `BookingService.cancel(reservationId)` |
| Free rooms | rooms with no Confirmed reservation sharing a night with the stay | `BookingService.findFreeRooms(stay)` |
| Deposit | 30% of the stay's price, taken when the guest books | not in code yet |
| Paid | the deposit was taken from the card | not in code yet |
| Declined | the card company refused the deposit | not in code yet |
| Confirmation message | the email or SMS that tells the guest the booking is Confirmed | `NotificationSender.sendConfirmation(reservation)` |
| Sent | the message left the hotel and the provider accepted it | not in code yet |
| Failed | the provider did not accept the message; the reservation stays Confirmed | not in code yet (only `BookingResult.notificationFailed`) |

## Rooms

Job: knows which rooms the hotel sells.

| Word | Meaning here |
|---|---|
| Room | a room on sale, known by its number (R7) |
| Room type | Standard or Deluxe |
| Nightly price | the price of one night, set by the room type |
| Out of service | not sold until it is back in service |

Rules this context owns:
- A room that is out of service is not offered.
- The nightly price depends on the room type.

Needs from other contexts: nothing.
Tells other contexts: nothing; it answers the question "which rooms exist?".

## Reservations

Job: decides whether a guest gets a room for some nights, and keeps every reservation.

| Word | Meaning here |
|---|---|
| Stay | check-in to check-out, half-open: 12–14 Nov = the nights of the 12th and 13th |
| Reservation | guest + room number + stay + status, with an id such as R101 |
| Confirmed | the room is promised to this guest for these nights |
| Cancelled | the promise is withdrawn; the nights are free again |
| Guest | the person the reservation is for, with the email for the confirmation |
| Book | ask for a room for a stay |
| Cancel | withdraw a reservation by its id; the record stays |
| Free rooms | rooms with no Confirmed reservation that shares a night with the stay |

Rules this context owns:
- A room never has two Confirmed reservations that share a night.
- Check-out must be after check-in.
- Cancelling frees the nights; only Confirmed reservations block a room.

Needs from other contexts: the list of rooms (Rooms); a deposit answer, Paid or Declined (Payments, later).
Tells other contexts: ReservationConfirmed (Notifications).

## Payments

Job: takes deposits and records whether they were paid.

| Word | Meaning here |
|---|---|
| Deposit | 30% of the stay's price, taken when the guest books |
| Paid | the deposit was taken |
| Declined | the card company refused it |

Rules this context owns:
- The deposit is 30% of the stay's price.
- Only a Paid deposit can be refunded.

Needs from other contexts: the stay's price (it asks Rooms for the nightly price).
Tells other contexts: Paid or Declined, as the answer to Reservations' question.

## Notifications

Job: tells guests what happened, by email or SMS.

| Word | Meaning here |
|---|---|
| Confirmation message | the email or SMS saying the reservation is Confirmed |
| Sent | the provider accepted the message |
| Failed | the provider did not accept it |

Rules this context owns:
- A failed message is recorded as Failed and never changes the reservation (R6).

Needs from other contexts: the ReservationConfirmed event (from Reservations).
Tells other contexts: nothing.

## Same word, different meaning

| Word | In Rooms | In Reservations | In Payments | In Notifications |
|---|---|---|---|---|
| Room | the thing on sale: number, type, price, in or out of service | only the room number inside a reservation | not used | the room number printed in the message |
| Status | in service / out of service | Confirmed / Cancelled | Paid / Declined | Sent / Failed |
| Cancel | take a room off sale (out of service) | withdraw a reservation, nights become free | refund a Paid deposit | not used (a message cannot be cancelled) |

If Notifications could write Failed into the reservation's status, then the mail server being down would make Maya's R101 look not Confirmed, R7 would be offered again and a second guest could get her room, which breaks R6 and the no-clash rule R3.

## Rule owners

| Card | Rule | Owner | Why there |
|---|---|---|---|
| 1 | no two Confirmed reservations of a room share a night | Reservations | it keeps every reservation of the room with its stay and status |
| 2 | check-out must be after check-in | Reservations | the stay is its word, and wrong dates are refused before anything else |
| 3 | cancelling frees the nights | Reservations | only it knows Confirmed from Cancelled, and only Confirmed blocks |
| 4 | a room out of service is not offered | Rooms | it keeps which rooms are on sale |
| 5 | the nightly price depends on the room type | Rooms | it keeps each room's type and price |
| 6 | the deposit is 30% of the stay's price | Payments | money rules live with money; it asks Rooms for the price |
| 7 | only a Paid deposit can be refunded | Payments | it keeps the deposit status |
| 8 | a failed message is recorded as Failed and never changes the reservation | Notifications | it keeps the message status (R6) |

## Between contexts

### Reservations → Notifications: ReservationConfirmed (event)
- Sent when: a reservation is saved as Confirmed.
- What Reservations sends: reservationId (R101), guestEmail (maya@example.com), roomNumber (R7), checkIn (2026-11-12), checkOut (2026-11-14).
- The answer: none. Reservations does not wait; a failed message never changes R101 (R6).
- Never crosses: the list of reservations; Notifications never reads it.

### Reservations → Rooms: which rooms exist? (question)
- Sent when: a guest searches free rooms or books.
- What Reservations sends: nothing but the question (later maybe a room type).
- The answer and its fields: a list of rooms, each with number (R7) and type (Standard); later only rooms in service.
- Never crosses: reservations; Rooms does not know who sleeps where.

### Reservations → Payments: take a deposit (question, from P17)
- Sent when: a booking passes the date and clash checks.
- What Reservations sends: reservationId (R101) and the amount (30% of the stay's price).
- The answer and its fields: Paid or Declined, with the reservationId.
- Never crosses: card numbers stay in Payments; Reservations never sees them.
