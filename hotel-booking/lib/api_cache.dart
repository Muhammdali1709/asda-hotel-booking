library;

import 'dart:async';
import 'dart:io';

import 'package:redis/redis.dart' show Command, RedisConnection;

const ttlSeconds = 30;
const versionKey = 'availability:version';

const cacheTimeout = Duration(seconds: 2);

abstract interface class KeyValueStore {
  Future<String?> get(String key);

  Future<void> set(String key, String value, int ttlSeconds);

  Future<void> increment(String key);
}

class CacheUnavailable implements Exception {
  CacheUnavailable(this.cause);

  final Object cause;

  @override
  String toString() => 'CacheUnavailable: $cause';
}

class RedisKeyValueStore implements KeyValueStore {
  RedisKeyValueStore(this._host, this._port);

  final String _host;
  final int _port;

  Future<Command>? _connection;

  @override
  Future<String?> get(String key) async => await _send(['GET', key]) as String?;

  @override
  Future<void> set(String key, String value, int ttlSeconds) async {
    await _send(['SET', key, value, 'EX', '$ttlSeconds']);
  }

  @override
  Future<void> increment(String key) async {
    await _send(['INCR', key]);
  }

  Future<void> ping() async {
    await _send(['PING']);
  }

  Future<Object?> _send(List<Object> command) async {
    final connection = _connection ??= _connect();
    try {
      return await (await connection)
          .send_object(command)
          .timeout(cacheTimeout);
    } catch (error) {
      _drop(connection);
      throw CacheUnavailable(error);
    }
  }

  Future<Command> _connect() async => RedisConnection().connectWithSocket(
    await Socket.connect(_host, _port, timeout: cacheTimeout),
  );

  void _drop(Future<Command> failed) {
    if (identical(_connection, failed)) _connection = null;
    failed.then((redis) => redis.get_connection().close()).ignore();
  }
}

class AvailabilityCache {
  AvailabilityCache(this._store);

  final KeyValueStore _store;

  Future<String> key(String checkIn, String checkOut) async {
    final version = await _store.get(versionKey) ?? '0';
    return 'availability:v$version:$checkIn:$checkOut';
  }

  Future<String?> get(String key) => _store.get(key);

  Future<void> set(String key, String roomNumbers) =>
      _store.set(key, roomNumbers, ttlSeconds);

  Future<void> invalidate() => _store.increment(versionKey);
}
