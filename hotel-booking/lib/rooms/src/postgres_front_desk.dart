import 'package:postgres/postgres.dart';

import '../rooms.dart';

class PostgresFrontDesk implements FrontDesk {
  PostgresFrontDesk(this._db);

  final Session _db;

  @override
  Future<bool> inService(Room room) async {
    final rows = await _db.execute(
      Sql.named('SELECT in_service FROM rooms WHERE number = @room'),
      parameters: {'room': room.number},
    );
    return rows.isNotEmpty && rows.first.first == true;
  }
}
