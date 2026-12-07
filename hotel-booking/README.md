# Hotel booking app

The course project, built practice by practice from P03 to P12c. Language: Dart 3.

```bash
dart pub get
dart test                       # 48 checks
dart run bin/main.dart --demo   # the P03 demo
dart run bin/main.dart --race   # two guests book R7 at the same moment
dart run bin/main.dart          # the web API on http://localhost:5080
```

The API needs the hotel database, its replica, the payments (card company) database, the cache and the broker: `docker compose up -d --wait`. Without Docker, run the same scripts (`db/init.sql`, `db/payments.sql`) on local PostgreSQL servers and Redis, and point the app at them with `HOTEL_DB_PORT`, `HOTEL_REPLICA_PORT`, `HOTEL_PAYMENTS_PORT`, `HOTEL_REDIS_PORT` and `HOTEL_BROKER_PORT` (I used 5442, 5443, 5444, 6379 and 6380).

Design files, measurements and ADR-001 to ADR-008 are in [docs/](docs/).
