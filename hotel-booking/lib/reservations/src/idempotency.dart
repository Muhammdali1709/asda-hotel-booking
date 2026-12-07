import 'dart:async';

class KeyClaim {
  const KeyClaim(this.claimed, [this.storedHash, this.storedReservationId]);

  final bool claimed;
  final String? storedHash;
  final String? storedReservationId;
}

abstract interface class IdempotencyStore {
  FutureOr<KeyClaim> claim(String key, String requestHash);

  FutureOr<void> complete(String key, String reservationId);

  FutureOr<void> release(String key);

  FutureOr<void> releaseFor(String reservationId);
}
