import 'package:hotel_booking/rooms/rooms.dart';

import 'booking.dart';
import 'domain.dart';

class InMemoryReservationStore implements ReservationStore {
  final List<Reservation> _rows = [];

  @override
  int get count => _rows.length;

  @override
  bool hasOverlap(Room room, DateRange stay) =>
      _rows.any((row) => row.blocks(room, stay));

  @override
  String nextReservationId() => 'R${101 + _rows.length}';

  @override
  void save(Reservation reservation) {
    if (_rows.any((row) => row.blocks(reservation.room, reservation.stay))) {
      throw OverlapRejected(
        '${reservation.room.number} already has a confirmed reservation for these nights.',
      );
    }
    _rows.add(reservation);
  }

  @override
  Reservation? find(String id) {
    for (final row in _rows) {
      if (row.id == id) return row;
    }
    return null;
  }

  @override
  int countConfirmed(Room room, DateRange stay) =>
      _rows.where((row) => row.blocks(room, stay)).length;
}
