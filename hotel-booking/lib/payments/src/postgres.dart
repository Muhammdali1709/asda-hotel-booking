import 'dart:async';
import 'dart:io';

import 'package:postgres/postgres.dart';

import '../payments.dart';

class RefundRefused implements Exception {
  RefundRefused(this.requestId);

  final String requestId;

  @override
  String toString() => 'RefundRefused: $requestId';
}

class PostgresCardCompany implements CardCompany {
  PostgresCardCompany(this._connect);

  final Future<Connection> Function() _connect;

  @override
  Future<ChargeStatus> charge(
    String requestId,
    String reservationId,
    String guestEmail,
    int amountCents,
  ) async {
    try {
      return await _inOneTransaction((transaction) async {
        final claimed = await transaction.execute(
          Sql.named(
            'INSERT INTO charges (request_id, reservation_id, guest_email, kind, amount) '
            "VALUES (@id, @reservation, @guest, 'charge', @amount:numeric) "
            'ON CONFLICT (request_id) DO NOTHING RETURNING request_id',
          ),
          parameters: {
            'id': requestId,
            'reservation': reservationId,
            'guest': guestEmail,
            'amount': euros(amountCents),
          },
        );
        if (claimed.isEmpty) {
          final kind = await _kindOf(transaction, requestId);
          return kind == 'charge'
              ? ChargeStatus.charged
              : ChargeStatus.declined;
        }

        final taken = await transaction.execute(
          Sql.named(
            'UPDATE accounts SET balance = balance - @amount:numeric '
            'WHERE guest_email = @guest AND NOT closed AND balance >= @amount:numeric',
          ),
          parameters: {'amount': euros(amountCents), 'guest': guestEmail},
        );
        if (taken.affectedRows == 0) {
          await transaction.execute(
            Sql.named(
              "UPDATE charges SET kind = 'declined', amount = 0 WHERE request_id = @id",
            ),
            parameters: {'id': requestId},
          );
          return ChargeStatus.declined;
        }
        return ChargeStatus.charged;
      });
    } catch (error) {
      if (!couldNotReach(error)) rethrow;
      return ChargeStatus.unavailable;
    }
  }

  @override
  Future<RefundStatus> refund(
    String requestId,
    String chargeRequest,
    String reservationId,
    String guestEmail,
    int amountCents,
  ) async {
    try {
      return await _refund(
        requestId,
        chargeRequest,
        reservationId,
        guestEmail,
        amountCents,
      );
    } on RefundRefused {
      return RefundStatus.refused;
    } catch (error) {
      if (!couldNotReach(error)) rethrow;
      return RefundStatus.unavailable;
    }
  }

  Future<RefundStatus> _refund(
    String requestId,
    String chargeRequest,
    String reservationId,
    String guestEmail,
    int amountCents,
  ) => _inOneTransaction((transaction) async {
    final voided = await transaction.execute(
      Sql.named(
        'INSERT INTO charges (request_id, reservation_id, guest_email, kind, amount) '
        "VALUES (@id, @reservation, @guest, 'void', 0) "
        'ON CONFLICT (request_id) DO NOTHING RETURNING request_id',
      ),
      parameters: {
        'id': chargeRequest,
        'reservation': reservationId,
        'guest': guestEmail,
      },
    );
    if (voided.isNotEmpty) return RefundStatus.refunded;
    if (await _kindOf(transaction, chargeRequest) != 'charge') {
      return RefundStatus.refunded;
    }

    final claimed = await transaction.execute(
      Sql.named(
        'INSERT INTO charges (request_id, reservation_id, guest_email, kind, amount) '
        "VALUES (@id, @reservation, @guest, 'refund', @amount:numeric) "
        'ON CONFLICT (request_id) DO NOTHING RETURNING request_id',
      ),
      parameters: {
        'id': requestId,
        'reservation': reservationId,
        'guest': guestEmail,
        'amount': euros(amountCents),
      },
    );
    if (claimed.isEmpty) return RefundStatus.refunded;

    final given = await transaction.execute(
      Sql.named(
        'UPDATE accounts SET balance = balance + @amount:numeric '
        'WHERE guest_email = @guest AND NOT closed',
      ),
      parameters: {'amount': euros(amountCents), 'guest': guestEmail},
    );

    if (given.affectedRows == 0) throw RefundRefused(requestId);
    return RefundStatus.refunded;
  });

  Future<String> _kindOf(Session transaction, String requestId) async {
    final rows = await transaction.execute(
      Sql.named('SELECT kind FROM charges WHERE request_id = @id'),
      parameters: {'id': requestId},
    );
    return rows.first.first as String;
  }

  Future<T> _inOneTransaction<T>(
    Future<T> Function(TxSession transaction) work,
  ) async {
    final connection = await _connect();
    try {
      return await connection.runTx(work);
    } finally {
      await connection.close();
    }
  }
}

bool couldNotReach(Object error) => switch (error) {
  ServerException(:final code) =>
    code != null && (code.startsWith('08') || code.startsWith('57')),
  PgException() || SocketException() || TimeoutException() => true,
  _ => false,
};

String euros(int cents) =>
    '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
