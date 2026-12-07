import 'dart:async';
import 'dart:io';

import 'package:redis/redis.dart';

import 'outbox.dart';

const stream = 'notes';
const group = 'email';

const consumer = 'hotel';

const brokerTimeout = Duration(seconds: 2);

class Delivery {
  const Delivery(this.entryId, this.note);

  final String entryId;
  final Note note;
}

class RedisStreamBroker implements Publisher {
  RedisStreamBroker(this._host, this._port);

  final String _host;
  final int _port;
  Command? _redis;

  Future<void> ensureGroup() async {
    try {
      await _send(['XGROUP', 'CREATE', stream, group, '0', 'MKSTREAM']);
    } on RedisError catch (error) {
      if (!error.e.startsWith('BUSYGROUP')) rethrow;
    }
  }

  @override
  Future<void> publish(Note note) async {
    await _send([
      'XADD',
      stream,
      '*',
      'note',
      '${note.id}',
      'event',
      note.event,
      'reservation',
      note.reservationId,
      'payload',
      note.payload,
    ]);
  }

  Future<List<Delivery>> read() async {
    for (final start in ['0', '>']) {
      final deliveries = deliveriesIn(
        await _send([
          'XREADGROUP',
          'GROUP',
          group,
          consumer,
          'COUNT',
          '10',
          'STREAMS',
          stream,
          start,
        ]),
      );
      if (deliveries.isNotEmpty) return deliveries;
    }
    return [];
  }

  Future<void> acknowledge(Delivery delivery) async {
    await _send(['XACK', stream, group, delivery.entryId]);
  }

  @override
  Future<void> reconnect() async {
    final old = _redis;
    _redis = null;
    if (old == null) return;
    try {
      await old.get_connection().close();
    } catch (_) {}
  }

  Future<Object?> _send(List<Object> command) async {
    try {
      final redis = _redis ??= await _connect();
      return await redis.send_object(command).timeout(brokerTimeout);
    } on RedisError {
      rethrow;
    } catch (error) {
      throw BrokerUnavailable(error);
    }
  }

  Future<Command> _connect() async {
    final socket = await Socket.connect(_host, _port, timeout: brokerTimeout);
    return RedisConnection().connectWithSocket(socket);
  }
}

List<Delivery> deliveriesIn(Object? answer) => [
  for (final streamAndEntries in (answer as List).whereType<List>())
    for (final entry in (streamAndEntries[1] as List).cast<List>())
      if (_fieldsOf(entry[1] as List) case final fields when fields.isNotEmpty)
        Delivery(
          entry[0] as String,
          Note(
            int.parse(fields['note']!),
            fields['event']!,
            fields['reservation']!,
            fields['payload']!,
          ),
        ),
];

Map<String, String> _fieldsOf(List flat) => {
  for (var index = 0; index + 1 < flat.length; index += 2)
    flat[index] as String: flat[index + 1] as String,
};
