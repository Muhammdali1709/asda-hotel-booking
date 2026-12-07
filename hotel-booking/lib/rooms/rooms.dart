library;

import 'dart:async';

class Room {
  Room(this.number, this.type);

  final String number;
  final String type;

  @override
  bool operator ==(Object other) =>
      other is Room && other.number == number && other.type == type;

  @override
  int get hashCode => Object.hash(number, type);
}

abstract interface class RoomCatalog {
  FutureOr<List<Room>> all();
}

abstract interface class FrontDesk {
  FutureOr<bool> inService(Room room);
}
