library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show md5;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'api_cache.dart';
import 'api_reads.dart';
import 'api_saga.dart' show BookingSaga, Outcome, SagaAnswer;
import 'notifications/notifications.dart';
import 'reservations/reservations.dart';
import 'rooms/rooms.dart';

typedef UnitOfWork = Future<Response> Function(
  FutureOr<Response> Function(BookingService service, IdempotencyStore keys)
  work,
);

const fields = ['guestName', 'guestEmail', 'room', 'checkIn', 'checkOut'];
const bodyDetail =
    'The body must be JSON with guestName, guestEmail, room, checkIn and checkOut.';
const dateDetail = 'checkIn and checkOut must be dates such as 2026-11-12.';

const specialRequestLimit = 200;

const maxCounter = 2147483647;
const editDetail =
    'The body must be JSON with specialRequest (text of 1 to 200 characters, or null) and '
    'basedOn (the version you read, such as {"A": 1}).';

class Stats {
  int searches = 0;
  int databaseQueries = 0;
  int cacheHits = 0;
  int cacheMisses = 0;

  Map<String, int> toJson() => {
    'searches': searches,
    'databaseQueries': databaseQueries,
    'cacheHits': cacheHits,
    'cacheMisses': cacheMisses,
  };
}

class CountingReservationStore implements ReservationStore {
  CountingReservationStore(this._store, this._stats);

  final ReservationStore _store;
  final Stats _stats;

  @override
  FutureOr<int> get count {
    _stats.databaseQueries++;
    return _store.count;
  }

  @override
  FutureOr<bool> hasOverlap(Room room, DateRange stay) {
    _stats.databaseQueries++;
    return _store.hasOverlap(room, stay);
  }

  @override
  FutureOr<String> nextReservationId() {
    _stats.databaseQueries++;
    return _store.nextReservationId();
  }

  @override
  FutureOr<void> save(Reservation reservation) {
    _stats.databaseQueries++;
    return _store.save(reservation);
  }

  @override
  FutureOr<Reservation?> find(String id) {
    _stats.databaseQueries++;
    return _store.find(id);
  }

  @override
  FutureOr<int> countConfirmed(Room room, DateRange stay) {
    _stats.databaseQueries++;
    return _store.countConfirmed(room, stay);
  }

  @override
  FutureOr<SpecialRequestState?> lockSpecialRequest(String reservationId) {
    _stats.databaseQueries++;
    return _store.lockSpecialRequest(reservationId);
  }

  @override
  FutureOr<void> writeSpecialRequest(
    String reservationId,
    String? requestText,
    Map<String, int> version,
  ) {
    _stats.databaseQueries++;
    return _store.writeSpecialRequest(reservationId, requestText, version);
  }

  @override
  FutureOr<void> keepClash(
    String reservationId,
    SpecialRequestState kept,
    String? otherText,
    Map<String, int> otherVersion,
  ) {
    _stats.databaseQueries++;
    return _store.keepClash(reservationId, kept, otherText, otherVersion);
  }
}

Response json(int status, Object? body) => Response(
  status,
  body: jsonEncode(body),
  headers: {'content-type': 'application/json'},
);

Response problem(int status, String title, String detail) => Response(
  status,
  body: jsonEncode({'title': title, 'status': status, 'detail': detail}),
  headers: {'content-type': 'application/problem+json'},
);

String requestHash(
  String guestName,
  String guestEmail,
  String room,
  String checkIn,
  String checkOut,
) => md5
    .convert(
      utf8.encode([guestName, guestEmail, room, checkIn, checkOut].join('|')),
    )
    .toString();

DateTime? parseDate(Object? text) {
  if (text is! String ||
      !RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(text)) {
    return null;
  }
  final day = DateTime.tryParse('${text}T00:00:00Z');
  return day != null && day.toIso8601String().startsWith(text) ? day : null;
}

Response toHttp(SagaAnswer answer) {
  if (answer.outcome == Outcome.booked) {
    return json(201, {
      'id': answer.reservationId,
      'status': 'Confirmed',
      'notificationFailed': false,
    });
  }
  if (answer.outcome == Outcome.depositDeclined) {
    return problem(
      402,
      'DepositDeclined',
      'The card company declined the deposit for this stay. Nothing was taken.',
    );
  }
  if (answer.outcome == Outcome.roomWithdrawn) {
    return problem(
      409,
      'RoomWithdrawn',
      'The room went out of service before the booking could be confirmed. '
          'Any deposit taken is being refunded.',
    );
  }
  if (answer.outcome == Outcome.depositUnconfirmed) {
    return problem(
      503,
      'DepositUnconfirmed',
      'The card company did not answer, so nothing was booked. '
          'Any deposit it took will be refunded.',
    );
  }
  if (answer.inProgress) {
    return problem(
      409,
      'BookingInProgress',
      'This booking is still being made. Send the same request again in a moment.',
    ).change(headers: {'Retry-After': '1'});
  }
  if (answer.keyReused) {
    return problem(
      422,
      'IdempotencyKeyReused',
      'This key was used for a different request.',
    );
  }
  if (answer.refused == 'Unavailable') {
    return problem(
      409,
      'Unavailable',
      'The room is booked, or out of service, for at least one night of this stay.',
    );
  }
  return problem(400, 'InvalidDates', 'checkOut must be after checkIn.');
}

Response editToHttp(SpecialRequestEdit edit, String reservationId) {
  if (edit.outcome == 'Applied') {
    return json(200, {
      'id': reservationId,
      'specialRequest': edit.text,
      'version': edit.version,
    });
  }
  if (edit.outcome == 'Stale') {
    return problem(
      409,
      'VersionStale',
      "Your copy is older than the reservation's: read it again, then make your change.",
    );
  }
  if (edit.outcome == 'Clash') {
    return problem(
      409,
      'EditClash',
      "This change and the reservation's were made without seeing each other. "
          'Both are kept; the front desk will decide.',
    );
  }
  if (edit.outcome == 'Ahead') {
    return problem(
      400,
      'InvalidRequest',
      'basedOn counts changes on machine A that machine A never made.',
    );
  }
  return problem(
    404,
    'NotFound',
    'There is no confirmed reservation $reservationId.',
  );
}

({String? text, Map<String, int> basedOn})? parseEdit(Object? body) {
  if (body is! Map ||
      !body.containsKey('specialRequest') ||
      !body.containsKey('basedOn')) {
    return null;
  }
  final text = body['specialRequest'];
  final basedOn = body['basedOn'];

  if (text != null &&
      (text is! String ||
          text.isEmpty ||
          text.runes.length > specialRequestLimit)) {
    return null;
  }
  if (basedOn is! Map ||
      !basedOn.values.every(
        (count) => count is int && count >= 0 && count <= maxCounter,
      )) {
    return null;
  }
  return (text: text as String?, basedOn: Map<String, int>.from(basedOn));
}

const readFromHeader = 'Hotel-Read-From';

Response answered(ReadAnswer read) =>
    read.answer.change(headers: {readFromHeader: read.from.name});

String day(DateTime date) => date.toIso8601String().substring(0, 10);

Handler createApi(
  List<Room> rooms,
  BookingSaga saga,
  UnitOfWork unitOfWork,
  ReadWork reads,
  ReadYourWrites ownWrites,
  Stats stats,
  AvailabilityCache cache, {
  NotificationCounts Function()? notificationCounts,
}) {
  final router = Router();

  router.get('/openapi.yaml', (Request request) {
    return Response.ok(
      File('docs/openapi.yaml').readAsStringSync(),
      headers: {'content-type': 'application/yaml'},
    );
  });

  router.get('/stats', (Request request) {
    final counted = stats.toJson();
    final queue = notificationCounts?.call();
    if (queue != null) {
      counted['notificationsAccepted'] = queue.accepted;
      counted['notificationsRejected'] = queue.rejected;
      counted['notificationsCompleted'] = queue.completed;
      counted['notificationsQueued'] = queue.queued;
    }
    return json(200, counted);
  });

  router.get('/rooms/availability', (Request request) async {
    final query = request.url.queryParameters;
    final checkIn = parseDate(query['checkIn']);
    final checkOut = parseDate(query['checkOut']);
    if (checkIn == null || checkOut == null) {
      return problem(400, 'InvalidDates', dateDetail);
    }
    final stay = DateRange(checkIn, checkOut);
    if (!stay.isValid()) {
      return problem(400, 'InvalidDates', 'checkOut must be after checkIn.');
    }
    final limitText = query['limit'] ?? '20';
    final limit = int.tryParse(limitText) ?? 0;
    if (!RegExp(r'^[0-9]{1,3}$').hasMatch(limitText) ||
        limit < 1 ||
        limit > 100) {
      return problem(
        400,
        'InvalidRequest',
        'limit must be a whole number from 1 to 100.',
      );
    }

    Response page(List<Room> free) {
      final after = query['after'] ?? '';
      final rest =
          free.where((room) => room.number.compareTo(after) > 0).toList()
            ..sort((a, b) => a.number.compareTo(b.number));
      final shown = rest.take(limit).toList();
      return json(200, {
        'checkIn': query['checkIn'],
        'checkOut': query['checkOut'],
        'rooms': [
          for (final room in shown) {'number': room.number, 'type': room.type},
        ],
        'next': rest.length > shown.length ? shown.last.number : null,
      });
    }

    stats.searches++;

    final key = await cache.key(query['checkIn']!, query['checkOut']!);
    final cached = await cache.get(key);
    if (cached != null) {
      stats.cacheHits++;
      final numbers = cached.split(',');
      return page(
        rooms.where((room) => numbers.contains(room.number)).toList(),
      );
    }
    stats.cacheMisses++;

    return answered(
      await reads(ownWrites.choose(request), (service) async {
        final free = await service.findFreeRooms(stay);
        await cache.set(
          key,
          (free.map((room) => room.number).toList()..sort()).join(','),
        );
        return page(free);
      }),
    );
  });

  router.get('/reservations/<id>', (Request request, String id) async {
    return answered(
      await reads(ownWrites.choose(request), (service) async {
        final found = await service.findReservation(id);

        if (found == null || found.status == ReservationStatus.pending) {
          return problem(404, 'NotFound', 'There is no reservation $id.');
        }
        return json(200, {
          'id': found.id,
          'room': found.room.number,
          'checkIn': day(found.stay.checkIn),
          'checkOut': day(found.stay.checkOut),
          'status': found.status.value,
          'specialRequest': found.specialRequest,
          'version': found.version,
        });
      }),
    );
  });

  router.post('/reservations', (Request request) async {
    if (request.mimeType != 'application/json') {
      return problem(400, 'InvalidRequest', bodyDetail);
    }
    Object? json;
    try {
      json = jsonDecode(await request.readAsString());
    } on FormatException {
      return problem(400, 'InvalidRequest', bodyDetail);
    }
    final body = json is Map ? json : const {};
    if (!fields.every((field) => body[field] is String && body[field] != '')) {
      return problem(400, 'InvalidRequest', bodyDetail);
    }
    final checkIn = parseDate(body['checkIn']);
    final checkOut = parseDate(body['checkOut']);
    if (checkIn == null || checkOut == null) {
      return problem(400, 'InvalidDates', dateDetail);
    }
    final room = rooms.where((room) => room.number == body['room']).firstOrNull;
    if (room == null) {
      return problem(400, 'UnknownRoom', 'There is no room ${body['room']}.');
    }

    final guest = Guest(
      body['guestName'] as String,
      body['guestEmail'] as String,
    );
    final stay = DateRange(checkIn, checkOut);

    final hash = requestHash(
      body['guestName'] as String,
      body['guestEmail'] as String,
      body['room'] as String,
      body['checkIn'] as String,
      body['checkOut'] as String,
    );
    final answer = toHttp(
      await saga.book(
        guest,
        room,
        stay,
        key: request.headers['idempotency-key'],
        requestHash: hash,
      ),
    );
    if (answer.statusCode == 201) {
      return ownWrites.remember(answer);
    }
    return answer;
  });

  router.delete('/reservations/<id>', (Request request, String id) async {
    final answer = await unitOfWork(
      (service, _) async => await service.cancel(id)
          ? Response(204)
          : problem(404, 'NotFound', 'There is no confirmed reservation $id.'),
    );
    if (answer.statusCode == 204) {
      await cache.invalidate();
      return ownWrites.remember(answer);
    }
    return answer;
  });

  router.put('/reservations/<id>/special-request', (
    Request request,
    String id,
  ) async {
    final edit = parseEdit(await _jsonOf(request));
    if (edit == null) return problem(400, 'InvalidRequest', editDetail);
    final answer = await unitOfWork(
      (service, _) async => editToHttp(
        await service.editSpecialRequest(id, edit.text, edit.basedOn),
        id,
      ),
    );
    if (answer.statusCode == 200) {
      return ownWrites.remember(answer);
    }
    return answer;
  });

  return router.call;
}

Future<Object?> _jsonOf(Request request) async {
  if (request.mimeType != 'application/json') return null;
  try {
    return jsonDecode(await request.readAsString());
  } on FormatException {
    return null;
  }
}
