import 'dart:async';

import 'package:hotel_booking/api_saga.dart';
import 'package:hotel_booking/notifications/notifications.dart';
import 'package:hotel_booking/payments/src/in_memory.dart';
import 'package:hotel_booking/reservations/reservations.dart';
import 'package:hotel_booking/reservations/src/idempotency_store.dart';
import 'package:hotel_booking/reservations/src/store.dart';
import 'package:hotel_booking/rooms/rooms.dart';
import 'package:hotel_booking/rooms/src/front_desk.dart';
import 'package:test/test.dart';

final r8 = Room('R8', 'Deluxe');
final nora = Guest('Nora', 'nora@example.com');
final ali = Guest('Ali', 'ali@example.com');

final stay = DateRange(DateTime.utc(2026, 11, 20), DateTime.utc(2026, 11, 22));

class CountingSender implements NotificationSender {
  final List<String> sent = [];

  @override
  void sendConfirmation(Confirmation confirmation) =>
      sent.add(confirmation.reservationId);
}

class Crash implements Exception {
  Crash(this.message);

  final String message;
}

class TestHotel {
  final store = InMemoryReservationStore();
  final keys = InMemoryIdempotencyStore();
  final runs = InMemorySagaLog();
  final desk = InMemoryFrontDesk();
  final card = InMemoryCardCompany(startingBalances);
  final sender = CountingSender();

  BookingSaga saga({void Function(String chargeRequest)? afterCharge}) {
    final service = BookingService([r8], store, desk, sender);
    Future<T> hotelWork<T>(FutureOr<T> Function(HotelWork work) work) async =>
        work(HotelWork(service, keys, runs));
    return BookingSaga(hotelWork, card, afterCharge: afterCharge);
  }

  SagaState state([String reservationId = 'R101']) =>
      runs.find(reservationId)!.state;
}

void main() {
  test('a booking that goes well ends done with one charge', () async {
    final hotel = TestHotel();

    final answer = await hotel.saga().book(nora, r8, stay);

    expect(answer.outcome, Outcome.booked);
    expect(hotel.state(), SagaState.done);
    expect(hotel.store.find('R101')!.status, ReservationStatus.confirmed);
    expect(hotel.card.charges, {'c-R101': ('charge', 240 * 100)});
    expect(hotel.sender.sent, ['R101']);
  });

  test('a declined deposit lets the room go and frees the key', () async {
    final hotel = TestHotel();

    final answer = await hotel.saga().book(
      ali,
      r8,
      stay,
      key: 'k-ali',
      requestHash: 'ali',
    );

    expect(answer.outcome, Outcome.depositDeclined);
    expect(hotel.state(), SagaState.compensated);
    expect(hotel.store.find('R101')!.status, ReservationStatus.cancelled);
    expect(
      hotel.keys.claim('k-ali', 'ali').claimed,
      isTrue,
      reason: 'a later attempt with the key books afresh',
    );
  });

  test('a room that goes out of service is refunded and let go', () async {
    final hotel = TestHotel();

    final answer = await hotel
        .saga(afterCharge: (request) => hotel.desk.outOfService.add('R8'))
        .book(nora, r8, stay);

    expect(answer.outcome, Outcome.roomWithdrawn);
    expect(hotel.state(), SagaState.compensated);
    expect(hotel.store.find('R101')!.status, ReservationStatus.cancelled);
    expect(hotel.card.calls, ['charge c-R101', 'refund r-R101']);
    expect(
      hotel.card.balances['nora@example.com'],
      500 * 100,
      reason: 'charged, then given back',
    );
  });

  test('a refund the card refuses leaves the run stuck for a person', () async {
    final hotel = TestHotel();

    void outOfServiceAndCardClosed(String request) {
      hotel.desk.outOfService.add('R8');
      hotel.card.closed.add('nora@example.com');
    }

    final answer = await hotel
        .saga(afterCharge: outOfServiceAndCardClosed)
        .book(nora, r8, stay);

    expect(
      answer.outcome,
      Outcome.roomWithdrawn,
      reason: 'the guest is told what was decided',
    );
    expect(hotel.state(), SagaState.stuck);
    expect(
      hotel.runs.find('R101')!.note,
      'refund r-R101 refused: the card is closed',
    );
    expect(
      hotel.store.find('R101')!.status,
      ReservationStatus.cancelled,
      reason: 'the room does not wait for the money',
    );
    expect(
      hotel.card.balances['nora@example.com'],
      260 * 100,
      reason: 'the 240 is still owed',
    );
  });

  test('a run resumed after a crash charges the card once', () async {
    final hotel = TestHotel();

    await expectLater(
      hotel
          .saga(afterCharge: (request) => throw Crash(request))
          .book(nora, r8, stay),
      throwsA(isA<Crash>()),
    );
    expect(
      hotel.state(),
      SagaState.roomReserved,
      reason: 'the run never heard about the charge',
    );

    final resumed = await hotel.saga().resumeUnfinished();

    expect(resumed, [('R101', SagaState.roomReserved, SagaState.done)]);
    expect(hotel.card.calls, [
      'charge c-R101',
      'charge c-R101',
    ], reason: 'the same request id, sent again');
    expect(hotel.card.charges, {
      'c-R101': ('charge', 240 * 100),
    }, reason: 'and taken once');
  });
}
