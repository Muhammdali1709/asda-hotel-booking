import 'dart:async';
import 'dart:io';

import 'package:hotel_booking/api.dart';
import 'package:hotel_booking/api_cache.dart';
import 'package:hotel_booking/api_commit.dart'
    show Outcome, PostgresDecisionLog, PostgresParticipant, TwoPhaseCommit;
import 'package:hotel_booking/api_reads.dart';
import 'package:hotel_booking/notifications/src/email.dart';
import 'package:hotel_booking/notifications/src/queued.dart';
import 'package:hotel_booking/payments/src/in_memory.dart';
import 'package:hotel_booking/payments/src/postgres.dart';
import 'package:hotel_booking/reservations/reservations.dart';
import 'package:hotel_booking/reservations/src/postgres_idempotency_store.dart';
import 'package:hotel_booking/reservations/src/postgres_store.dart';
import 'package:hotel_booking/reservations/src/store.dart';
import 'package:hotel_booking/rooms/rooms.dart';
import 'package:hotel_booking/rooms/src/catalog.dart';
import 'package:hotel_booking/rooms/src/postgres_catalog.dart';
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
import 'package:redis/redis.dart' show RedisConnection;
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
  final notifications = QueuedNotificationSender(
    email,
    capacity: int.parse(Platform.environment['HOTEL_QUEUE_CAPACITY'] ?? '10'),
    workers: int.parse(Platform.environment['HOTEL_WORKERS'] ?? '1'),
  );
  final stats = Stats();
  final redisPort = int.parse(
    Platform.environment['HOTEL_REDIS_PORT'] ?? '6379',
  );

  final redis = await RedisConnection().connect('localhost', redisPort);
  final cache = AvailabilityCache(RedisKeyValueStore(redis));

  final slowStep = Duration(
    milliseconds:
        (double.parse(Platform.environment['HOTEL_SLOW_STEP'] ?? '0') * 1000)
            .round(),
  );

  final paymentsDatabase = Endpoint(
    host: 'localhost',
    port: int.parse(Platform.environment['HOTEL_PAYMENTS_PORT'] ?? '5434'),
    database: 'payments',
    username: 'hotel',
    password: 'hotel',
  );
  Future<Connection> payments() => Connection.open(
    paymentsDatabase,
    settings: const ConnectionSettings(
      sslMode: SslMode.disable,
      connectTimeout: Duration(seconds: 2),
      queryTimeout: statementLimit,
    ),
  );

  Future<Connection> hotelCommits() => Connection.open(
    hotel,
    settings: const ConnectionSettings(
      sslMode: SslMode.disable,
      queryTimeout: statementLimit,
    ),
  );
  final paymentsCommits = payments;

  void betweenPhases(String transaction) {
    if (Platform.environment['HOTEL_CRASH_BETWEEN_PHASES'] == '1') {
      print(
        'HOTEL_CRASH_BETWEEN_PHASES: booking-$transaction and payment-$transaction are '
        'prepared and the decision is written; stopping before either database is told.',
      );
      exit(1);
    }
  }

  final coordinator = TwoPhaseCommit(
    PostgresDecisionLog(hotelCommits),
    betweenPhases,
  );

  Future<Response> unitOfWork(
    FutureOr<Response> Function(BookingService service, IdempotencyStore keys)
    work,
  ) async {
    final deposits = PostgresPaymentService(payments);
    try {
      return await pool.runTx((transaction) async {
        final store = PostgresReservationStore(transaction, rooms);
        final keys = PostgresIdempotencyStore(transaction);
        final answer = await work(
          BookingService(
            rooms,
            CountingReservationStore(store, stats),
            deposits,
            notifications,
            slowStep: slowStep,
          ),
          keys,
        );
        await store.saveChanges();
        if (answer.statusCode < 200 || answer.statusCode >= 300) {
          await transaction.rollback();
          return answer;
        }
        final takenFor = deposits.takenFor;

        if (takenFor == null) return answer;

        final outcome = await coordinator.commit(takenFor, [
          PostgresParticipant('booking', transaction, hotelCommits),
          PostgresParticipant('payment', deposits.transaction, paymentsCommits),
        ]);

        if (outcome == Outcome.aborted) throw const NothingBooked();

        return answer;
      });
    } on NothingBooked {
      return problem(
        503,
        'NotBooked',
        'The two databases could not both promise to commit, so nothing was booked.',
      );
    } finally {
      await deposits.close();
    }
  }

  final readsTakeNoDeposits = InMemoryPaymentService({});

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
      readsTakeNoDeposits,
      notifications,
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

  final apiPort = int.parse(Platform.environment['HOTEL_PORT'] ?? '5080');

  ProcessSignal.sigint.watch().listen((_) async {
    print('Draining the notification queue...');
    await notifications.close(drain: true);
    final left = notifications.counts();
    print(
      'Notification worker stopped. accepted=${left.accepted} completed=${left.completed} queued=${left.queued}',
    );
    exit(0);
  });

  await serve(
    createApi(
      rooms,
      unitOfWork,
      reads,
      ownWrites,
      stats,
      cache,
      notificationCounts: notifications.counts,
    ),
    'localhost',
    apiPort,
  );
  print('Listening on http://localhost:$apiPort');
}

Future<void> runDemo() async {
  final store = InMemoryReservationStore();
  final email = EmailNotificationSender();
  final service = BookingService(
    catalog.all(),
    store,
    InMemoryPaymentService(startingBalances),
    email,
  );

  print(
    'Free rooms 12-14 Nov: ${names(await service.findFreeRooms(nov(12, 14)))}',
  );
  print(
    'Maya books R7 12-14 Nov: ${await service.reserve(maya, r7, nov(12, 14))}',
  );
  print(
    'Omar books R7 13-15 Nov: ${await service.reserve(omar, r7, nov(13, 15))}',
  );
  print(
    'Nora books R7 14-16 Nov: ${await service.reserve(nora, r7, nov(14, 16))}',
  );
  print(
    'Omar books R8 15-15 Nov: ${await service.reserve(omar, r8, nov(15, 15))}',
  );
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
    InMemoryPaymentService(startingBalances),
    EmailNotificationSender(),
    slowStep: const Duration(milliseconds: 500),
  );
  final stay = nov(12, 14);

  print('Maya and Omar both book R7 for 12-14 Nov at the same moment...');
  final mayaRequest = service.reserve(maya, r7, stay);

  await Future<void>.delayed(const Duration(milliseconds: 100));
  final omarRequest = service.reserve(omar, r7, stay);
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

class NothingBooked implements Exception {
  const NothingBooked();
}
