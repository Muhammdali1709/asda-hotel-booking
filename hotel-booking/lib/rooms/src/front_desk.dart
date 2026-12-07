import '../rooms.dart';

class InMemoryFrontDesk implements FrontDesk {
  InMemoryFrontDesk([Set<String>? outOfService])
    : outOfService = {...?outOfService};

  final Set<String> outOfService;

  @override
  bool inService(Room room) => !outOfService.contains(room.number);
}
