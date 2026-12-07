# API check: the seven requests on PostgreSQL

There is no Docker on my laptop, so I ran the same `db/init.sql` on a local PostgreSQL 15 (Homebrew), database, user and password `hotel`, on port 5442, and started the app with `HOTEL_DB_PORT=5442 dart run bin/main.dart`. With Docker the app uses port 5432 and nothing else changes.

Every request was run from the `hotel-booking` folder with `curl -s -w "\n%{http_code}\n"`; the second line of each answer is the status code. Run on 7 Dec 2026 from an empty database.

| # | Request | Expected | Got | |
|---|---|---|---|---|
| 1 | `GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14` | 200, R7 and R8 | `{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null}` 200 | ✓ |
| 2 | `POST /reservations` with `docs/requests/maya-r7.json` | 201 R101 | `{"id":"R101","status":"Confirmed","notificationFailed":false}` 201 | ✓ |
| 3 | `POST /reservations` with `docs/requests/omar-r7.json` (13–15 Nov) | 409 Unavailable | `{"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}` 409 | ✓ |
| 4 | `POST /reservations` with `docs/requests/omar-r8.json` (15–15 Nov) | 400 InvalidDates | `{"title":"InvalidDates","status":400,"detail":"checkOut must be after checkIn."}` 400 | ✓ |
| 5 | `DELETE /reservations/R101` | 204 | empty body, 204 | ✓ |
| 6 | `DELETE /reservations/R101` again | 404 NotFound | `{"title":"NotFound","status":404,"detail":"There is no confirmed reservation R101."}` 404 | ✓ |
| 7 | `GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14&limit=1` | 200, one room and `"next":"R7"` | `{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"}],"next":"R7"}` 200 | ✓ |

Between 4 and 5 I also searched once more: only R8 was free (`"rooms":[{"number":"R8","type":"Deluxe"}]`), because R101 still blocked R7.

## Restart check ✓

1. `POST /reservations` with `maya-r7.json` → `{"id":"R102","status":"Confirmed","notificationFailed":false}` 201.
2. Stopped the app (Ctrl+C) and started it again.
3. Search 12–14 Nov → `"rooms":[{"number":"R8","type":"Deluxe"}]` 200. R7 is still taken: the booking lives in PostgreSQL, not in the app's memory.

```text
$ psql -p 5442 -U hotel -d hotel -c "SELECT id, guest_name, room, check_in, check_out, status FROM reservations ORDER BY id"
  id  | guest_name | room |  check_in  | check_out  |  status
------+------------+------+------------+------------+-----------
 R101 | Maya       | R7   | 2026-11-12 | 2026-11-14 | Cancelled
 R102 | Maya       | R7   | 2026-11-12 | 2026-11-14 | Confirmed
```

`GET /openapi.yaml` answers the contract file (`openapi: 3.1.0`, title "Hotel booking API").
