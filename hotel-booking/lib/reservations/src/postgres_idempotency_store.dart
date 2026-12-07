import 'package:postgres/postgres.dart';

import 'idempotency.dart';

const uniqueViolation = '23505';

class PostgresIdempotencyStore implements IdempotencyStore {
  PostgresIdempotencyStore(this._db);

  final Session _db;

  @override
  Future<KeyClaim> claim(String key, String requestHash) async {
    await _db.execute('SAVEPOINT claim_key');
    try {
      await _insert(key, requestHash);
    } on ServerException catch (error) {
      if (error.code != uniqueViolation) rethrow;
      await _db.execute('ROLLBACK TO SAVEPOINT claim_key');
      final rows = await _db.execute(
        Sql.named(
          'SELECT request_hash, reservation_id FROM idempotency_keys WHERE key = @key',
        ),
        parameters: {'key': key},
      );
      if (rows.isNotEmpty) {
        final [storedHash, storedReservationId] = rows.first;
        return KeyClaim(
          false,
          storedHash as String,
          storedReservationId as String?,
        );
      }

      await _insert(key, requestHash);
    }
    await _db.execute('RELEASE SAVEPOINT claim_key');
    return const KeyClaim(true);
  }

  @override
  Future<void> complete(String key, String reservationId) async {
    await _db.execute(
      Sql.named(
        'UPDATE idempotency_keys SET reservation_id = @id WHERE key = @key',
      ),
      parameters: {'id': reservationId, 'key': key},
    );
  }

  @override
  Future<void> release(String key) async {
    await _db.execute(
      Sql.named('DELETE FROM idempotency_keys WHERE key = @key'),
      parameters: {'key': key},
    );
  }

  @override
  Future<void> releaseFor(String reservationId) async {
    await _db.execute(
      Sql.named('DELETE FROM idempotency_keys WHERE reservation_id = @id'),
      parameters: {'id': reservationId},
    );
  }

  Future<void> _insert(String key, String requestHash) async {
    await _db.execute(
      Sql.named(
        'INSERT INTO idempotency_keys (key, request_hash) VALUES (@key, @hash)',
      ),
      parameters: {'key': key, 'hash': requestHash},
    );
  }
}
