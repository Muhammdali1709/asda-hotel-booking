import 'dart:async';

import 'package:hotel_booking/notifications/notifications.dart';
import 'package:hotel_booking/payments/payments.dart';
import 'package:hotel_booking/rooms/rooms.dart';

import 'domain.dart';

const depositPerNightCents = 120 * 100;

class OverlapRejected implements Exception {
  OverlapRejected(this.message);

  final String message;

  @override
  String toString() => 'OverlapRejected: $message';
}

abstract interface class ReservationStore {
  FutureOr<int> get count;

  FutureOr<bool> hasOverlap(Room room, DateRange stay);

  FutureOr<String> nextReservationId();

  FutureOr<void> save(Reservation reservation);

  FutureOr<Reservation?> find(String id);

  FutureOr<int> countConfirmed(Room room, DateRange stay);
}

class BookingResult {
  BookingResult(
    this.outcome, [
    this.reservationId,
    this.notificationFailed = false,
  ]);

  final String outcome;
  final String? reservationId;
  final bool notificationFailed;

  @override
  String toString() =>
      reservationId == null ? outcome : '$outcome $reservationId';
}

class BookingService {
  BookingService(
    this.rooms,
    this.store,
    this.payments,
    this.notifications, {
    this.slowStep = Duration.zero,
  });

  final List<Room> rooms;
  final ReservationStore store;
  final PaymentService payments;
  final NotificationSender notifications;
  final Duration slowStep;

  Future<List<Room>> findFreeRooms(DateRange stay) async => [
    for (final room in rooms)
      if (!await store.hasOverlap(room, stay)) room,
  ];

  Future<BookingResult> reserve(Guest guest, Room room, DateRange stay) async {
    if (!stay.isValid()) return BookingResult('InvalidDates');
    if (await store.hasOverlap(room, stay)) return BookingResult('Unavailable');

    await Future<void>.delayed(slowStep);

    final reservation = Reservation(
      await store.nextReservationId(),
      guest,
      room,
      stay,
    );

    final paid = await payments.takeDeposit(
      reservation.id,
      guest.email,
      depositPerNightCents * stay.nights(),
    );
    if (paid == PaymentStatus.declined) return BookingResult('DepositDeclined');
    if (paid == PaymentStatus.unavailable) {
      return BookingResult('PaymentsUnavailable');
    }
    try {
      await store.save(reservation);
    } on OverlapRejected {
      return BookingResult('Unavailable');
    }
    try {
      await notifications.sendConfirmation(
        Confirmation(
          reservation.id,
          guest.email,
          room.number,
          stay.checkIn,
          stay.checkOut,
        ),
      );
    } catch (failure) {
      return BookingResult('Accepted', reservation.id, true);
    }
    return BookingResult('Accepted', reservation.id);
  }

  Future<bool> cancel(String reservationId) async =>
      (await store.find(reservationId))?.cancel() ?? false;

  Future<Reservation?> findReservation(String reservationId) async =>
      store.find(reservationId);
}
