import 'dart:async';
import 'dart:io';

import 'package:hotel_booking/api.dart';
import 'package:hotel_booking/api_cache.dart';
import 'package:hotel_booking/api_reads.dart';
import 'package:hotel_booking/api_saga.dart';
import 'package:hotel_booking/notifications/notifications.dart';
import 'package:hotel_booking/notifications/src/broker.dart';
import 'package:hotel_booking/notifications/src/email.dart';
import 'package:hotel_booking/notifications/src/email_service.dart';
import 'package:hotel_booking/notifications/src/outbox.dart';
import 'package:hotel_booking/payments/src/in_memory.dart';
import 'package:hotel_booking/payments/src/postgres.dart';
import 'package:hotel_booking/reservations/reservations.dart';
import 'package:hotel_booking/reservations/src/idempotency_store.dart';
import 'package:hotel_booking/reservations/src/postgres_idempotency_store.dart';
import 'package:hotel_booking/reservations/src/postgres_store.dart';
import 'package:hotel_booking/reservations/src/store.dart';
import 'package:hotel_booking/rooms/rooms.dart';
import 'package:hotel_booking/rooms/src/catalog.dart';
import 'package:hotel_booking/rooms/src/front_desk.dart';
import 'package:hotel_booking/rooms/src/postgres_catalog.dart';
import 'package:hotel_booking/rooms/src/postgres_front_desk.dart';
import 'package:postgres/postgres.dart'
    show
        Connection,
        ConnectionSettings,
        Endpoint,
        PgException,
        Pool,
        PoolSettings,
        Session,
        SslMode;
import 'package:shelf/shelf.dart' show Response;
import 'package:shelf/shelf_io.dart';

final r7 = Room('R7', 'Standard');
final r8 = Room('R8', 'Deluxe');
final maya = Guest('Maya', 'maya@example.com');
final omar = Guest('Omar', 'omar@example.com');
final nora = Guest('Nora', 'nora@example.com');

final catalog = InMemoryRoomCatalog([r7, r8]);

DateRange nov(int checkIn, int checkOut) => DateRange(
  DateTime.utc(2026, 11, checkIn),
  DateTime.utc(2026, 11, checkOut),
);

String names(List<Room> rooms) => rooms.map((room) => room.number).join(', ');

String boolText(bool value) => value ? 'True' : 'False';

Future<void> main(List<String> args) async {
  if (args.contains('--race')) {
    await runRace();
  } else if (args.contains('--demo')) {
    await runDemo();
  } else {
    await runApi();
  }
}

Future<void> runApi() async {
  final port = int.parse(Platform.environment['HOTEL_DB_PORT'] ?? '5432');
  final hotel = Endpoint(
    host: 'localhost',
    port: port,
    database: 'hotel',
    username: 'hotel',
    password: 'hotel',
  );

  const statementLimit = Duration(days: 1);

  final pool = Pool.withEndpoints(
    [hotel],
    settings: PoolSettings(
      sslMode: SslMode.disable,
      queryTimeout: statementLimit,
    ),
  );
  final rooms = await PostgresRoomCatalog(pool).all();

  final replicaPort = int.parse(
    Platform.environment['HOTEL_REPLICA_PORT'] ?? '5433',
  );
  final replica = Pool.withEndpoints(
    [
      Endpoint(
        host: 'localhost',
        port: replicaPort,
        database: 'hotel',
        username: 'hotel',
        password: 'hotel',
      ),
    ],
    settings: PoolSettings(
      sslMode: SslMode.disable,
      connectTimeout: const Duration(seconds: 1),
    ),
  );

  final ownWrites = ReadYourWrites(
    DateTime.now,
    Duration(
      seconds: int.parse(
        Platform.environment['HOTEL_READ_YOUR_WRITES_SECONDS'] ?? '5',
      ),
    ),
  );

  final email = EmailNotificationSender(
    sendSeconds: double.parse(
      Platform.environment['HOTEL_EMAIL_SECONDS'] ?? '0',
    ),
  );
  final stats = Stats();
  final redisPort = int.parse(
    Platform.environment['HOTEL_REDIS_PORT'] ?? '6379',
  );

  final cacheStore = RedisKeyValueStore('localhost', redisPort);
  await cacheStore.ping();
  final cache = AvailabilityCache(cacheStore);

  final slowStep = Duration(
    milliseconds:
        (double.parse(Platform.environment['HOTEL_SLOW_STEP'] ?? '0') * 1000)
            .round(),
  );

  Pool<void> ownPool() => Pool.withEndpoints(
    [hotel],
    settings: PoolSettings(
      sslMode: SslMode.disable,
      queryTimeout: statementLimit,
    ),
  );

  final brokerPort = int.parse(
    Platform.environment['HOTEL_BROKER_PORT'] ?? '6380',
  );

  void beforeMark(int noteId) {
    if (Platform.environment['HOTEL_CRASH_BEFORE_MARK'] == '1') {
      print(
        'HOTEL_CRASH_BEFORE_MARK: note $noteId is published and not marked sent - stopping now.',
      );
      exit(1);
    }
  }

  final relay = OutboxRelay(
    ownPool(),
    RedisStreamBroker('localhost', brokerPort),
    beforeMark,
  );
  final emails = EmailService(
    ownPool(),
    RedisStreamBroker('localhost', brokerPort),
    email,
  );

  final paymentsDatabase = Endpoint(
    host: 'localhost',
    port: int.parse(Platform.environment['HOTEL_PAYMENTS_PORT'] ?? '5434'),
    database: 'payments',
    username: 'hotel',
    password: 'hotel',
  );
  final card = PostgresCardCompany(
    () => Connection.open(
      paymentsDatabase,
      settings: const ConnectionSettings(
        sslMode: SslMode.disable,
        connectTimeout: Duration(seconds: 2),
        queryTimeout: statementLimit,
      ),
    ),
  );

  Hotel hotelOn(Pool<void> database) {
    Future<T> hotelWork<T>(FutureOr<T> Function(HotelWork work) work) =>
        database.runTx((transaction) async {
          final store = PostgresReservationStore(transaction, rooms);
          final service = BookingService(
            rooms,
            CountingReservationStore(store, stats),
            PostgresFrontDesk(transaction),
            OutboxNotificationSender(transaction),
            slowStep: slowStep,
          );
          final done = await work(
            HotelWork(
              service,
              PostgresIdempotencyStore(transaction),
              PostgresSagaLog(transaction),
            ),
          );
          await store.saveChanges();
          return done;
        });
    return hotelWork;
  }

  void afterCharge(String chargeRequest) {
    if (Platform.environment['HOTEL_CRASH_AFTER_CHARGE'] == '1') {
      print(
        'HOTEL_CRASH_AFTER_CHARGE: $chargeRequest is charged and the run still says '
        'room_reserved - stopping now.',
      );
      exit(1);
    }
  }

  Future<void> roomsChanged() async {
    try {
      await cache.invalidate();
    } on CacheUnavailable {
      print(
        'Search cache: not cleared - a search can be up to 30 seconds old.',
      );
    }
  }

  final saga = BookingSaga(
    hotelOn(pool),
    card,
    afterCharge: afterCharge,
    roomsChanged: roomsChanged,
  );

  Future<Response> unitOfWork(
    FutureOr<Response> Function(BookingService service, IdempotencyStore keys)
    work,
  ) => pool.runTx((transaction) async {
    final store = PostgresReservationStore(transaction, rooms);
    final answer = await work(
      BookingService(
        rooms,
        CountingReservationStore(store, stats),
        PostgresFrontDesk(transaction),
        OutboxNotificationSender(transaction),
      ),
      PostgresIdempotencyStore(transaction),
    );
    await store.saveChanges();
    return answer;
  });

  Future<Response> readOn(
    Session database,
    FutureOr<Response> Function(BookingService service) work,
  ) async => work(
    BookingService(
      rooms,
      CountingReservationStore(
        PostgresReservationStore(database, rooms),
        stats,
      ),
      PostgresFrontDesk(database),
      OutboxNotificationSender(database),
    ),
  );

  Future<ReadAnswer> reads(
    ReadFrom wanted,
    FutureOr<Response> Function(BookingService service) work,
  ) async {
    if (wanted == ReadFrom.replica) {
      try {
        return ReadAnswer(await readOn(replica, work), ReadFrom.replica);
      } catch (error) {
        if (!cameFromPostgres(error)) rethrow;
        final reason = error is PgException ? error.message : '$error';
        print(
          'The replica did not answer ($reason); reading from the primary.',
        );
      }
    }
    return ReadAnswer(await readOn(pool, work), ReadFrom.primary);
  }

  final recovery = ownPool();
  final resumed = await BookingSaga(
    hotelOn(recovery),
    card,
    afterCharge: afterCharge,
    roomsChanged: roomsChanged,
  ).resumeUnfinished();
  await recovery.close();
  for (final (reservationId, found, ended) in resumed) {
    print('Recovery: $reservationId was ${found.value}, now ${ended.value}.');
  }

  relay.start();
  emails.start();

  final apiPort = int.parse(Platform.environment['HOTEL_PORT'] ?? '5080');

  await serve(
    createApi(
      rooms,
      saga,
      unitOfWork,
      reads,
      ownWrites,
      stats,
      cache,
      notificationCounts: () => const NotificationCounts(0, 0, 0, 0),
    ),
    'localhost',
    apiPort,
  );
  print('Listening on http://localhost:$apiPort');
}

BookingSaga inMemorySaga(BookingService service) {
  final keys = InMemoryIdempotencyStore();
  final runs = InMemorySagaLog();
  Future<T> hotelWork<T>(FutureOr<T> Function(HotelWork work) work) async =>
      work(HotelWork(service, keys, runs));
  return BookingSaga(hotelWork, InMemoryCardCompany(startingBalances));
}

Future<void> runDemo() async {
  final store = InMemoryReservationStore();
  final email = EmailNotificationSender();
  final service = BookingService(
    catalog.all(),
    store,
    InMemoryFrontDesk(),
    email,
  );
  final saga = inMemorySaga(service);

  print(
    'Free rooms 12-14 Nov: ${names(await service.findFreeRooms(nov(12, 14)))}',
  );
  print('Maya books R7 12-14 Nov: ${await saga.book(maya, r7, nov(12, 14))}');
  print('Omar books R7 13-15 Nov: ${await saga.book(omar, r7, nov(13, 15))}');
  print('Nora books R7 14-16 Nov: ${await saga.book(nora, r7, nov(14, 16))}');
  print('Omar books R8 15-15 Nov: ${await saga.book(omar, r8, nov(15, 15))}');
  print(
    'Free rooms 12-14 Nov: ${names(await service.findFreeRooms(nov(12, 14)))}',
  );
  print('Maya cancels R101: ${boolText(await service.cancel('R101'))}');
  print(
    'Free rooms 12-14 Nov: ${names(await service.findFreeRooms(nov(12, 14)))}',
  );
  print('Confirmation emails sent: ${email.sent}');
}

Future<void> runRace() async {
  final store = InMemoryReservationStore();

  final service = BookingService(
    catalog.all(),
    store,
    InMemoryFrontDesk(),
    EmailNotificationSender(),
    slowStep: const Duration(milliseconds: 500),
  );
  final saga = inMemorySaga(service);
  final stay = nov(12, 14);

  print('Maya and Omar both book R7 for 12-14 Nov at the same moment...');
  final mayaRequest = saga.book(maya, r7, stay);

  await Future<void>.delayed(const Duration(milliseconds: 100));
  final omarRequest = saga.book(omar, r7, stay);
  final results = await Future.wait([mayaRequest, omarRequest]);

  print('Maya: ${results[0]}');
  print('Omar: ${results[1]}');
  final confirmed = store.countConfirmed(r7, stay);
  print('Confirmed reservations for R7 on 12-14 Nov: $confirmed');
  print(
    confirmed > 1
        ? 'Double booking! Both requests checked before either one saved.'
        : 'Only one guest has R7.',
  );
}

bool cameFromPostgres(Object error) =>
    error is PgException ||
    error is SocketException ||
    error is TimeoutException;
