import 'dart:async';
import 'dart:io';

import 'package:postgres/postgres.dart';

import '../payments.dart';

class PostgresPaymentService implements PaymentService {
  PostgresPaymentService(this._connect);

  final Future<Connection> Function() _connect;
  Connection? _connection;

  String? takenFor;

  @override
  Future<PaymentStatus> takeDeposit(
    String reservationId,
    String guestEmail,
    int amountCents,
  ) async {
    try {
      final payments = await _begin();

      final taken = await payments.execute(
        Sql.named(
          'UPDATE accounts SET balance = balance - @amount:numeric '
          'WHERE guest_email = @email AND balance >= @amount:numeric',
        ),
        parameters: {'amount': euros(amountCents), 'email': guestEmail},
      );
      if (taken.affectedRows == 0) return PaymentStatus.declined;
      await payments.execute(
        Sql.named(
          'INSERT INTO payments (reservation_id, guest_email, amount) '
          'VALUES (@id, @email, @amount:numeric)',
        ),
        parameters: {
          'id': reservationId,
          'email': guestEmail,
          'amount': euros(amountCents),
        },
      );
    } catch (error) {
      if (!couldNotReach(error)) rethrow;

      return PaymentStatus.unavailable;
    }
    takenFor = reservationId;
    return PaymentStatus.paid;
  }

  Future<Connection> _begin() async {
    if (_connection case final open?) return open;
    final connection = _connection = await _connect();
    await connection.execute('BEGIN');
    return connection;
  }

  Session get transaction =>
      _connection ??
      (throw StateError('No deposit was asked for in this request.'));

  Future<void> close() async => _connection?.close();
}

bool couldNotReach(Object error) => switch (error) {
  ServerException(:final code) =>
    code != null && (code.startsWith('08') || code.startsWith('57')),
  PgException() || SocketException() || TimeoutException() => true,
  _ => false,
};

String euros(int cents) =>
    '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
