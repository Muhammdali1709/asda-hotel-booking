# A clash you can see: version vectors on the special request

Each change to a reservation's special request says which version it was based on (`basedOn`). The reservation keeps a version vector: one counter per writer (A = Maya's phone, B = the front desk). Comparing the two vectors gives one of three answers: the edit has seen everything (apply it), it is older than what is stored (VersionStale), or the two were made without seeing each other (EditClash: keep both, a person decides).

Maya's R101 (booked first, no special request yet, version `{}`), three edits sent with curl in this order:

| # | File | Based on | Stored before | Answer | Stored after |
|---|---|---|---|---|---|
| 1 | `maya-late-checkout.json`: "late checkout" | `{}` | `{}` | 200 `{"specialRequest":"late checkout","version":{"A":1}}` | late checkout, `{"A": 1}` |
| 2 | `maya-early-check-in.json`: "early check-in" | `{}` | `{"A": 1}` | 409 VersionStale: her copy is older than the reservation's | unchanged |
| 3 | `front-desk-extra-bed.json`: "extra bed" | `{"B": 1}` | `{"A": 1}` | 409 EditClash: made without seeing each other, both kept | unchanged, plus a row in `clashes` |

`clashes` afterwards: `R101 | late checkout | {"A": 1} | extra bed | {"B": 1}`. `GET /reservations/R101` still answers "late checkout" with version `{"A":1}`.

What a timestamp would have kept: with "last write wins" by clock time, edit 3 (the latest) would simply have overwritten "late checkout" with "extra bed", and edit 2 might even have won over edit 1 if the phone's clock was ahead. Maya's late checkout would be gone and nobody would know there had been two wishes. The version vector cannot decide who is right either, but it notices the clash and keeps both for the front desk.
