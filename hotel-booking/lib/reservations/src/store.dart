import 'package:hotel_booking/rooms/rooms.dart';

import 'booking.dart';
import 'domain.dart';
import 'versions.dart';

typedef Clash = ({
  String reservationId,
  String? keptText,
  Map<String, int> keptVersion,
  String? otherText,
  Map<String, int> otherVersion,
});

class InMemoryReservationStore implements ReservationStore {
  final List<Reservation> _rows = [];

  final List<Clash> clashes = [];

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
  int countConfirmed(Room room, DateRange stay) => _rows
      .where(
        (row) =>
            row.status == ReservationStatus.confirmed && row.blocks(room, stay),
      )
      .length;

  @override
  SpecialRequestState? lockSpecialRequest(String reservationId) {
    final row = find(reservationId);
    if (row == null) return null;
    return SpecialRequestState(row.status, row.specialRequest, {
      ...row.version,
    });
  }

  @override
  void writeSpecialRequest(
    String reservationId,
    String? requestText,
    Map<String, int> version,
  ) {
    find(reservationId)!
      ..specialRequest = requestText
      ..version = {...version};
  }

  @override
  void keepClash(
    String reservationId,
    SpecialRequestState kept,
    String? otherText,
    Map<String, int> otherVersion,
  ) {
    final Clash clash = (
      reservationId: reservationId,
      keptText: kept.text,
      keptVersion: kept.version,
      otherText: otherText,
      otherVersion: otherVersion,
    );

    if (!clashes.any((seen) => _sameClash(seen, clash))) clashes.add(clash);
  }
}

bool _sameClash(Clash a, Clash b) =>
    a.reservationId == b.reservationId &&
    a.keptText == b.keptText &&
    a.otherText == b.otherText &&
    _sameCounters(a.keptVersion, b.keptVersion) &&
    _sameCounters(a.otherVersion, b.otherVersion);

bool _sameCounters(Map<String, int> a, Map<String, int> b) =>
    a.length == b.length &&
    a.entries.every((entry) => b[entry.key] == entry.value);
