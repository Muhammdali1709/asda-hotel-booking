import 'package:hotel_booking/rooms/rooms.dart';

class DateRange {
  DateRange(this.checkIn, this.checkOut);

  final DateTime checkIn;
  final DateTime checkOut;

  bool isValid() => checkOut.isAfter(checkIn);

  int nights() => checkOut.difference(checkIn).inDays;

  bool overlaps(DateRange other) =>
      checkIn.isBefore(other.checkOut) && other.checkIn.isBefore(checkOut);
}

class Guest {
  Guest(this.name, this.email);

  final String name;
  final String email;
}

enum ReservationStatus {
  pending('Pending'),
  confirmed('Confirmed'),
  cancelled('Cancelled');

  const ReservationStatus(this.value);

  final String value;
}

const holdsTheRoom = {ReservationStatus.pending, ReservationStatus.confirmed};

class Reservation {
  Reservation(
    this.id,
    this.guest,
    this.room,
    this.stay, [
    this.status = ReservationStatus.pending,
  ]);

  final String id;
  final Guest guest;
  final Room room;
  final DateRange stay;
  ReservationStatus status;

  String? specialRequest;
  Map<String, int> version = {};

  bool blocks(Room room, DateRange stay) =>
      holdsTheRoom.contains(status) &&
      this.room == room &&
      this.stay.overlaps(stay);

  bool confirm() {
    if (status != ReservationStatus.pending) return false;
    status = ReservationStatus.confirmed;
    return true;
  }

  bool release() {
    if (status != ReservationStatus.pending) return false;
    status = ReservationStatus.cancelled;
    return true;
  }

  bool cancel() {
    if (status != ReservationStatus.confirmed) return false;
    status = ReservationStatus.cancelled;
    return true;
  }
}
