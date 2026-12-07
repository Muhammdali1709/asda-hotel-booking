# ADR-001: one application split into four modules

## Status
Accepted (P06).

## Context
The hotel app has four areas with their own words and rules (P05): Rooms, Reservations, Payments and Notifications. One small team builds and releases the whole app. Before P06 every class lived in a few shared files, so nothing stopped booking code from reaching into the email sender.

## Decision
Keep one application (a modular monolith) with one folder per context under `lib/`. Each module has one public contract file and keeps the rest in `src/`. Only `bin/main.dart` may import `src/` code. Three architecture tests check the borders on every test run.

## Consequences
- Good: one thing to build, test and run; a change to email lives in `notifications/` only; a border break fails a test with the file name in the message.
- Bad: all modules are still released together and share one process, so a crash in one module stops the others; the borders are kept by tests, not by the compiler.

## When to revisit
When one module must be released or scaled on its own (for example notifications sending thousands of messages), split it into a separate service along the same border.
