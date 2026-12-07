import 'package:hotel_booking/rooms/rooms.dart';
import 'package:postgres/postgres.dart' hide DateRange;

import 'booking.dart';
import 'domain.dart';

const noOverlapConstraint = 'reservations_no_overlap';
const exclusionViolation = '23P01';

const deadlockDetected = '40P01';

const confirmedOverlaps =
    "FROM reservations WHERE room = @room AND status = 'Confirmed' "
    'AND check_in < @checkOut:date AND @checkIn:date < check_out';

class PostgresReservationStore implements ReservationStore {
  PostgresReservationStore(this._db, this._rooms);

  final Session _db;
  final List<Room> _rooms;

  final Map<Reservation, ReservationStatus> _loaded = {};

  @override
  Future<int> get count => _number('SELECT count(*) FROM reservations', {});

  @override
  Future<bool> hasOverlap(Room room, DateRange stay) async =>
      await _number(
        'SELECT count(*) $confirmedOverlaps',
        _overlapValues(room, stay),
      ) >
      0;

  @override
  Future<String> nextReservationId() async {
    final rows = await _db.execute("SELECT nextval('reservation_ids')");
    return 'R${rows.first.first}';
  }

  @override
  Future<void> save(Reservation reservation) async {
    try {
      await _insert(reservation);
    } on ServerException catch (error) {
      if (error.code != deadlockDetected) rethrow;

      await _insert(reservation);
    }
  }

  Future<void> _insert(Reservation reservation) async {
    await _db.execute('SAVEPOINT save_reservation');
    try {
      await _db.execute(
        Sql.named(
          'INSERT INTO reservations '
          'VALUES (@id, @name, @email, @room, @checkIn:date, @checkOut:date, @status)',
        ),
        parameters: {
          'id': reservation.id,
          'name': reservation.guest.name,
          'email': reservation.guest.email,
          'room': reservation.room.number,
          'checkIn': reservation.stay.checkIn,
          'checkOut': reservation.stay.checkOut,
          'status': statusName(reservation.status),
        },
      );
    } on ServerException catch (error) {
      if (error.code == exclusionViolation &&
          error.constraintName == noOverlapConstraint) {
        await _db.execute('ROLLBACK TO SAVEPOINT save_reservation');
        throw OverlapRejected(
          '${reservation.room.number} already has a confirmed reservation for these nights.',
        );
      }
      if (error.code == deadlockDetected) {
        await _db.execute('ROLLBACK TO SAVEPOINT save_reservation');
      }
      rethrow;
    }
    await _db.execute('RELEASE SAVEPOINT save_reservation');
  }

  @override
  Future<Reservation?> find(String id) async {
    final rows = await _db.execute(
      Sql.named(
        'SELECT guest_name, guest_email, room, check_in, check_out, status '
        'FROM reservations WHERE id = @id',
      ),
      parameters: {'id': id},
    );
    if (rows.isEmpty) return null;
    final [guestName, guestEmail, roomNumber, checkIn, checkOut, status] =
        rows.first;
    final room = _rooms.firstWhere((room) => room.number == roomNumber);
    final reservation = Reservation(
      id,
      Guest(guestName as String, guestEmail as String),
      room,
      DateRange(checkIn as DateTime, checkOut as DateTime),
    );
    if (status == 'Cancelled') reservation.cancel();
    _loaded[reservation] = reservation.status;
    return reservation;
  }

  @override
  Future<int> countConfirmed(Room room, DateRange stay) =>
      _number('SELECT count(*) $confirmedOverlaps', _overlapValues(room, stay));

  Future<void> saveChanges() async {
    for (final MapEntry(key: reservation, value: statusInDatabase)
        in _loaded.entries) {
      if (reservation.status != statusInDatabase) {
        await _db.execute(
          Sql.named('UPDATE reservations SET status = @status WHERE id = @id'),
          parameters: {
            'status': statusName(reservation.status),
            'id': reservation.id,
          },
        );
      }
    }
  }

  Map<String, Object> _overlapValues(Room room, DateRange stay) => {
    'room': room.number,
    'checkIn': stay.checkIn,
    'checkOut': stay.checkOut,
  };

  Future<int> _number(String sql, Map<String, Object> values) async =>
      (await _db.execute(Sql.named(sql), parameters: values)).first.first
          as int;
}

String statusName(ReservationStatus status) =>
    status == ReservationStatus.confirmed ? 'Confirmed' : 'Cancelled';
