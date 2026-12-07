# Individual reflection: Muhammadali Raimjonov

I helped with: I drafted the three functional needs and the sold-out requirement in Requirements.md, and I checked that the context sketch has the booking-result arrow back to the customer.

One rule I can explain: confirmed bookings for Friday must never be more than 20. When Friday already has 20, the app shows "Sold out" and saves nothing, because a message on the screen is not enough if an extra row is still saved.

The three problems from the start:
- Last ticket: Alex and Emma overlap; one gets the ticket, the other sees Sold out, the saved count stays 20.
- Repeated clicks: one customer, one concert, one saved booking; the second request gets B42 back.
- Missing reply: a timeout does not prove failure, so Alex checks My bookings before booking again.

What I am not sure about yet: how the app checks and saves together so two overlapping requests cannot both use the same "19".

My next question: in P02, how does a running program keep its working data before a booking is saved?
