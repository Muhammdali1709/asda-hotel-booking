import '../rooms.dart';

class InMemoryRoomCatalog implements RoomCatalog {
  InMemoryRoomCatalog(List<Room> rooms) : _rooms = List.unmodifiable(rooms);

  final List<Room> _rooms;

  @override
  List<Room> all() => _rooms;
}
