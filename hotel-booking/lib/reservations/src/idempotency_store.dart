import 'idempotency.dart';

class InMemoryIdempotencyStore implements IdempotencyStore {
  final Map<String, ({String requestHash, String? reservationId})> _keys = {};

  @override
  KeyClaim claim(String key, String requestHash) {
    final stored = _keys[key];
    if (stored != null) {
      return KeyClaim(false, stored.requestHash, stored.reservationId);
    }
    _keys[key] = (requestHash: requestHash, reservationId: null);
    return const KeyClaim(true);
  }

  @override
  void complete(String key, String reservationId) {
    _keys[key] = (
      requestHash: _keys[key]!.requestHash,
      reservationId: reservationId,
    );
  }

  @override
  void release(String key) {
    _keys.remove(key);
  }

  @override
  void releaseFor(String reservationId) {
    _keys.removeWhere((key, stored) => stored.reservationId == reservationId);
  }
}
