# ASDA practices: Muhammadali Raimjonov

Advanced Software Design and Architecture, practices P01 to P12c.

| Folder | Practices |
|---|---|
| [p01-ticket-booking-plan/](p01-ticket-booking-plan/) | P01: the ticket-booking project plan |
| [p02-os-lab/](p02-os-lab/) | P02: processes, kernel and the parent/child lab |
| [hotel-booking/](hotel-booking/) | P03 to P12c: the hotel booking app in Dart |

| Practice | Main result in `hotel-booking/` |
|---|---|
| P03 | requirements R1–R5, UML diagrams (draw.io), first version, the race |
| P04 | refactor behind interfaces, 8 tests, R6, SMS sender |
| P05 | quality scenarios, hotel words, four bounded contexts, context map |
| P06 | modular monolith, architecture tests, ADR-001 |
| P07 | capacity estimate, OpenAPI, HTTP API, PostgreSQL stores |
| P08 | measurements, Redis cache-aside with invalidation, ADR-002 |
| P09 | the double booking traced, four repairs, exclusion constraint, ADR-003 |
| P10 | bounded notification queue, ADR-004 |
| P11 | idempotency keys and safe retry, ADR-005 |
| P12 | read replica and read-your-writes, ADR-006 |
| P12b | deposit in a payments database, two-phase commit, ADR-007 |
| P12c | outbox, saga, version vectors, ADR-008 |

Each practice is one commit, so `git log` shows what every practice added.
