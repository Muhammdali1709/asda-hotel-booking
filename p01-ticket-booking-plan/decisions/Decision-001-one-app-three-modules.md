# Decision 001: one app with three modules

- Problem: a small team must build and run the ticket app and still explain what happens when one part fails (for example email).
- Choice: one application with three modules: Booking (decides), Storage (keeps bookings and status), Notification (tries to send the email).
- Benefit: one thing to build, run and release; each job still has one home, so a failed email cannot cancel a booking.
- Cost: all three modules are released together; a change to the email code ships with the booking code.
- Alternative for later: email as a separate service, if another team must release it on its own. That adds messages between programs, retries and more things to keep running.
- Reconsider when: email needs its own release schedule, or one module needs to scale on its own.
