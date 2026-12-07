# Context sketch: who talks to the ticket app

```text
                    booking request ->
   Customer  ---------------------------------->  +--------------+
   (Alex)    <----------------------------------  |              |
                    <- booking result             |              |
                                                  |              |   send confirmation for B42 ->
   Organiser ---- request confirmed list ------>  |  Ticket app  | --------------------------->  Email provider
   (Claire)  <--- confirmed-booking list -------  |   (system)   | <---------------------------
                                                  |              |        <- sent or failed
   Support   ---- look up B42 ----------------->  |              |
   (Daniel)  <--- B42 booking status -----------  +--------------+
```

| From | To | Message |
|---|---|---|
| Customer | Ticket app | booking request (concert, customer) |
| Ticket app | Customer | booking result (Confirmed + reference, Sold out, or Already booked) |
| Organiser Claire | Ticket app | request the confirmed-booking list for a concert |
| Ticket app | Organiser Claire | confirmed-booking list |
| Support Daniel | Ticket app | look up B42 |
| Ticket app | Support Daniel | B42 booking status and email status |
| Ticket app | Email provider | send confirmation for B42 |
| Email provider | Ticket app | sent or failed |

Inside the box (not part of the outside sketch): Booking decides whether to confirm, Storage keeps the booking and its status, Notification tries to deliver the email. Notification never decides who gets the last ticket.
