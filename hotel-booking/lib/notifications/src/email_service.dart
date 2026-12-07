import 'dart:async';

import 'package:postgres/postgres.dart';

import '../notifications.dart';
import 'broker.dart';
import 'outbox.dart';

abstract interface class EmailLog {
  FutureOr<bool> record(int noteId, String reservationId);
}

Future<bool> handle(
  Delivery delivery,
  EmailLog emails,
  NotificationSender sender,
) async {
  final note = delivery.note;
  if (!await emails.record(note.id, note.reservationId)) {
    print('Note ${note.id} again: already handled, no second email.');
    return false;
  }
  await sender.sendConfirmation(note.confirmation());
  print('Email for ${note.reservationId} sent (note ${note.id}).');
  return true;
}

class PostgresEmailLog implements EmailLog {
  PostgresEmailLog(this._db);

  final Session _db;

  @override
  Future<bool> record(int noteId, String reservationId) async {
    final rows = await _db.execute(
      Sql.named(
        'INSERT INTO emails (note_id, reservation_id) VALUES (@note, @reservation) '
        'ON CONFLICT (note_id) DO NOTHING RETURNING note_id',
      ),
      parameters: {'note': noteId, 'reservation': reservationId},
    );
    return rows.isNotEmpty;
  }
}

class EmailService {
  EmailService(this._database, this._broker, this._sender);

  final SessionExecutor _database;
  final RedisStreamBroker _broker;
  final NotificationSender _sender;

  void start() => unawaited(_run());

  Future<int> passOnce() async {
    var handled = 0;
    for (final delivery in await _broker.read()) {
      await _database.runTx(
        (transaction) =>
            handle(delivery, PostgresEmailLog(transaction), _sender),
      );

      await _broker.acknowledge(delivery);
      handled++;
    }
    return handled;
  }

  Future<void> _run() async {
    var failing = false;
    var ready = false;
    while (true) {
      final int handled;
      try {
        if (!ready) {
          await _broker.ensureGroup();
          ready = true;
        }
        handled = await passOnce();
      } catch (error) {
        if (!failing) {
          print(
            'Email service: ${describe(error)} - trying again every second.',
          );
        }
        failing = true;
        ready = false;
        await _broker.reconnect();
        await Future<void>.delayed(const Duration(seconds: 1));
        continue;
      }
      if (failing) {
        print('Email service: reading again.');
        failing = false;
      }
      if (handled == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }
}
