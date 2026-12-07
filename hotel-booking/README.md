# Hotel booking app

The course project, built practice by practice from P03. Language: Dart 3.

```bash
dart test                       # all checks
dart run bin/main.dart --demo   # the P03 demo
dart run bin/main.dart --race   # two guests book R7 at the same moment
dart run bin/main.dart          # the web API on http://localhost:5080
```

The API needs PostgreSQL (`docker compose up -d`, or a local PostgreSQL loaded with `db/init.sql`; set `HOTEL_DB_PORT` if it is not on 5432).

Design files are in [docs/](docs/).
