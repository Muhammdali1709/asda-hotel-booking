import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';

import '../notifications.dart';

const confirmedEvent = 'BookingConfirmed';

const unreachableClasses = ['08', '57'];

class Note {
  const Note(this.id, this.event, this.reservationId, this.payload);

  final int id;
  final String event;
  final String reservationId;
  final String payload;

  Confirmation confirmation() {
    final fields = jsonDecode(payload) as Map<String, dynamic>;
    return Confirmation(
      reservationId,
      fields['guestEmail'] as String,
      fields['room'] as String,
      _dayOf(fields['checkIn'] as String),
      _dayOf(fields['checkOut'] as String),
    );
  }
}

class OutboxNotificationSender implements NotificationSender {
  OutboxNotificationSender(this._db);

  final Session _db;

  @override
  Future<void> sendConfirmation(Confirmation confirmation) async {
    await _db.execute(
      Sql.named(
        'INSERT INTO outbox (event, reservation_id, payload) '
        'VALUES (@event, @id, @payload:jsonb)',
      ),
      parameters: {
        'event': confirmedEvent,
        'id': confirmation.reservationId,
        'payload': {
          'reservationId': confirmation.reservationId,
          'guestEmail': confirmation.guestEmail,
          'room': confirmation.roomNumber,
          'checkIn': _textOf(confirmation.checkIn),
          'checkOut': _textOf(confirmation.checkOut),
        },
      },
    );
  }
}

abstract interface class Outbox {
  FutureOr<Note?> lockNextUnsent();

  FutureOr<void> markSent(int noteId);
}

abstract interface class Publisher {
  FutureOr<void> publish(Note note);

  FutureOr<void> reconnect();
}

class BrokerUnavailable implements Exception {
  BrokerUnavailable(this.cause);

  final Object cause;

  @override
  String toString() => 'BrokerUnavailable: $cause';
}

Future<bool> relayOne(
  Outbox outbox,
  Publisher broker,
  void Function(int noteId) beforeMark,
) async {
  final note = await outbox.lockNextUnsent();
  if (note == null) return false;
  await broker.publish(note);
  beforeMark(note.id);
  await outbox.markSent(note.id);
  return true;
}

class PostgresOutbox implements Outbox {
  PostgresOutbox(this._db);

  final Session _db;

  @override
  Future<Note?> lockNextUnsent() async {
    final rows = await _db.execute(
      'SELECT id, event, reservation_id, payload::text FROM outbox '
      'WHERE NOT sent ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED',
    );
    if (rows.isEmpty) return null;
    final [id, event, reservationId, payload] = rows.first;
    return Note(
      id as int,
      event as String,
      reservationId as String,
      payload as String,
    );
  }

  @override
  Future<void> markSent(int noteId) async {
    await _db.execute(
      Sql.named('UPDATE outbox SET sent = true WHERE id = @id'),
      parameters: {'id': noteId},
    );
  }
}

class OutboxRelay {
  OutboxRelay(this._database, this._broker, this._beforeMark);

  final SessionExecutor _database;
  final Publisher _broker;
  final void Function(int noteId) _beforeMark;

  void start() => unawaited(_run());

  Future<bool> passOnce() => _database.runTx(
    (transaction) =>
        relayOne(PostgresOutbox(transaction), _broker, _beforeMark),
  );

  Future<void> _run() async {
    var failing = false;
    while (true) {
      final bool published;
      try {
        published = await passOnce();
      } catch (error) {
        if (!failing) {
          print('Relay: ${describe(error)} - trying again every second.');
        }
        failing = true;
        await _broker.reconnect();
        await Future<void>.delayed(const Duration(seconds: 1));
        continue;
      }
      if (failing) {
        print('Relay: publishing again.');
        failing = false;
      }
      if (!published) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }
}

String describe(Object error) {
  if (error is BrokerUnavailable) return 'the broker did not answer';
  if (_databaseDidNotAnswer(error)) return 'the hotel database did not answer';
  final oneLine = '$error'
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .join(' ');
  return oneLine.length > 200 ? oneLine.substring(0, 200) : oneLine;
}

bool _databaseDidNotAnswer(Object error) => switch (error) {
  ServerException(:final code) =>
    code == null || unreachableClasses.contains(code.substring(0, 2)),
  PgException() || SocketException() || TimeoutException() => true,
  _ => false,
};

String _textOf(DateTime day) => day.toIso8601String().substring(0, 10);

DateTime _dayOf(String text) => DateTime.parse('${text}T00:00:00Z');
