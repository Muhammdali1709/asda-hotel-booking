import 'dart:async';

import 'package:hotel_booking/api_saga.dart';
import 'package:hotel_booking/notifications/notifications.dart';
import 'package:hotel_booking/notifications/src/sms.dart';
import 'package:hotel_booking/payments/src/in_memory.dart';
import 'package:hotel_booking/reservations/reservations.dart';
import 'package:hotel_booking/reservations/src/idempotency_store.dart';
import 'package:hotel_booking/reservations/src/store.dart';
import 'package:hotel_booking/rooms/rooms.dart';
import 'package:hotel_booking/rooms/src/front_desk.dart';
import 'package:test/test.dart';

final r7 = Room('R7', 'Standard');
final r8 = Room('R8', 'Deluxe');
final maya = Guest('Maya', 'maya@example.com');
final omar = Guest('Omar', 'omar@example.com');
final nora = Guest('Nora', 'nora@example.com');

DateRange nov(int checkIn, int checkOut) => DateRange(
  DateTime.utc(2026, 11, checkIn),
  DateTime.utc(2026, 11, checkOut),
);

class FakeNotificationSender implements NotificationSender {
  FakeNotificationSender({this.fail = false});

  final bool fail;
  final List<String> sent = [];

  @override
  void sendConfirmation(Confirmation confirmation) {
    if (fail) throw StateError('The mail server is down.');
    sent.add(confirmation.reservationId);
  }
}

BookingSaga sagaFor(BookingService service) {
  final keys = InMemoryIdempotencyStore();
  final runs = InMemorySagaLog();
  Future<T> hotelWork<T>(FutureOr<T> Function(HotelWork work) work) async =>
      work(HotelWork(service, keys, runs));
  return BookingSaga(hotelWork, InMemoryCardCompany(startingBalances));
}

({
  BookingSaga saga,
  BookingService service,
  InMemoryReservationStore store,
  FakeNotificationSender sender,
})
newService({bool failingSender = false}) {
  final store = InMemoryReservationStore();
  final sender = FakeNotificationSender(fail: failingSender);
  final service = BookingService([r7, r8], store, InMemoryFrontDesk(), sender);
  return (
    saga: sagaFor(service),
    service: service,
    store: store,
    sender: sender,
  );
}

void main() {
  test('Maya gets R7 when it is free', () async {
    final fixture = newService();
    expect(
      '${await fixture.saga.book(maya, r7, nov(12, 14))}',
      'Accepted R101',
    );
  });

  test('Omar is refused when a night is shared', () async {
    final fixture = newService();
    await fixture.saga.book(maya, r7, nov(12, 14));
    expect('${await fixture.saga.book(omar, r7, nov(13, 15))}', 'Unavailable');
    expect(fixture.store.count, 1);
  });

  test('Nora can arrive on the day Maya leaves', () async {
    final fixture = newService();
    await fixture.saga.book(maya, r7, nov(12, 14));
    expect(
      '${await fixture.saga.book(nora, r7, nov(14, 16))}',
      'Accepted R102',
    );
  });

  test('check-out must be after check-in', () async {
    final fixture = newService();
    expect('${await fixture.saga.book(omar, r8, nov(15, 15))}', 'InvalidDates');
    expect(fixture.store.count, 0);
  });

  test('cancelling frees the room again', () async {
    final fixture = newService();
    await fixture.saga.book(maya, r7, nov(12, 14));
    expect(await fixture.service.cancel('R101'), isTrue);
    expect(await fixture.service.findFreeRooms(nov(12, 14)), contains(r7));
  });

  test('one confirmation per accepted booking', () async {
    final fixture = newService();
    await fixture.saga.book(maya, r7, nov(12, 14));
    await fixture.saga.book(omar, r7, nov(13, 15));
    await fixture.saga.book(nora, r7, nov(14, 16));
    expect(fixture.sender.sent, ['R101', 'R102']);
  });

  test(
    'a confirmation that cannot be written fails the confirm step',
    () async {
      final fixture = newService(failingSender: true);
      await fixture.service.hold(maya, r7, nov(12, 14));
      await expectLater(
        fixture.service.confirm('R101'),
        throwsA(
          isA<StateError>().having(
            (failure) => failure.message,
            'message',
            'The mail server is down.',
          ),
        ),
      );
    },
  );

  test('SMS confirmations need no change to BookingService', () async {
    final sms = SmsNotificationSender();
    final service = BookingService(
      [r7, r8],
      InMemoryReservationStore(),
      InMemoryFrontDesk(),
      sms,
    );
    await sagaFor(service).book(maya, r7, nov(12, 14));
    expect(sms.sent, 1);
  });
}
