# Quality scenarios: hotel booking app

## Stakeholders

| Stakeholder | What matters to them |
|---|---|
| Guest | sees free rooms fast and keeps a booking once it is Accepted |
| Receptionist | never gives one room to two guests; can book and cancel for callers |
| Hotel manager | the hotel's rules are followed; wants SMS and deposits later |
| Development team | can change one part (for example messages) without breaking booking |
| Email, SMS and payment providers | outside systems; they can be slow or down |

## S3 · Availability: the mail server is down, bookings still work

| Part | S3 |
|---|---|
| Source | the email provider |
| Stimulus | stops answering for every confirmation |
| Environment | 10 minutes of normal booking traffic |
| Artifact | `BookingService.reserve` and the `NotificationSender` |
| Response | each valid booking is still saved and answered Accepted; the failed message is reported, not hidden |
| Measure | 0 lost bookings; 100% of failed messages reported (`notificationFailed = true`) |
| Checked in | P04 (test "a failed confirmation keeps the booking", passes) and P10 (queue) |

## S1 · Performance: free-room search under a busy minute

| Part | S1 |
|---|---|
| Source | 200 guests |
| Stimulus | each searches free rooms for 12–14 Nov |
| Environment | within one minute, normal operation |
| Artifact | the free-room search, `BookingService.findFreeRooms` |
| Response | every guest gets the correct list of free rooms |
| Measure | 95% of searches answer in ≤ 1 second (p95 ≤ 1 s) |
| Checked in | P08 (measurement and cache) |

## S2 · Data integrity: two guests, one room, one moment

| Part | S2 |
|---|---|
| Source | 100 pairs of guests |
| Stimulus | both guests of a pair book the same room for the same nights at the same moment |
| Environment | normal operation, requests arrive concurrently |
| Artifact | `BookingService.reserve` and the reservation store |
| Response | one reservation per pair is Confirmed, the other guest gets Unavailable |
| Measure | 0 double bookings in 100 pairs |
| Checked in | P09 (today the race demo still double-books) |

## S4 · Security: only your own reservation

| Part | S4 |
|---|---|
| Source | a guest acting as an attacker |
| Stimulus | tries 100 times to open another guest's reservation by guessing ids |
| Environment | normal operation, through the public API |
| Artifact | the reservation lookup |
| Response | every attempt is refused and nothing about the other reservation is shown |
| Measure | 0 reservations shown to the wrong guest in 100 attempts |
| Checked in | P21 (threat model) |

## S5 · Modifiability: SMS without touching booking

| Part | S5 |
|---|---|
| Source | the hotel manager |
| Stimulus | asks for SMS confirmations next to email |
| Environment | development time |
| Artifact | the notification code |
| Response | SMS is a new sender class; `BookingService` is not edited |
| Measure | 0 lines changed in `booking.dart`; at most 2 files changed |
| Checked in | P04 (`SmsNotificationSender` + its test, `booking.dart` untouched) |

## S6 · Sustainability: less energy per 1,000 searches

| Part | S6 |
|---|---|
| Source | the development team |
| Stimulus | runs the same 1,000 searches before and after a change |
| Environment | the same laptop, the same data |
| Artifact | the free-room search |
| Response | the search needs less energy after the change |
| Measure | at least 20% fewer watt-hours per 1,000 completed searches |
| Checked in | P08 (fewer database queries), P24 (energy report) |
