import 'dart:async';

import 'package:hotel_booking/notifications/notifications.dart';
import 'package:hotel_booking/rooms/rooms.dart';

import 'domain.dart';
import 'versions.dart';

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

  FutureOr<SpecialRequestState?> lockSpecialRequest(String reservationId);

  FutureOr<void> writeSpecialRequest(
    String reservationId,
    String? requestText,
    Map<String, int> version,
  );

  FutureOr<void> keepClash(
    String reservationId,
    SpecialRequestState kept,
    String? otherText,
    Map<String, int> otherVersion,
  );
}

class BookingResult {
  BookingResult(this.outcome, [this.reservationId]);

  final String outcome;
  final String? reservationId;

  @override
  String toString() =>
      reservationId == null ? outcome : '$outcome $reservationId';
}

class BookingService {
  BookingService(
    this.rooms,
    this.store,
    this.frontDesk,
    this.notifications, {
    this.slowStep = Duration.zero,
  });

  final List<Room> rooms;
  final ReservationStore store;
  final FrontDesk frontDesk;
  final NotificationSender notifications;
  final Duration slowStep;

  Future<List<Room>> findFreeRooms(DateRange stay) async => [
    for (final room in rooms)
      if (!await store.hasOverlap(room, stay)) room,
  ];

  Future<BookingResult> hold(Guest guest, Room room, DateRange stay) async {
    if (!stay.isValid()) return BookingResult('InvalidDates');
    if (!await frontDesk.inService(room) ||
        await store.hasOverlap(room, stay)) {
      return BookingResult('Unavailable');
    }

    await Future<void>.delayed(slowStep);

    final reservation = Reservation(
      await store.nextReservationId(),
      guest,
      room,
      stay,
    );
    try {
      await store.save(reservation);
    } on OverlapRejected {
      return BookingResult('Unavailable');
    }
    return BookingResult('Held', reservation.id);
  }

  Future<bool> canConfirm(String reservationId) async {
    final reservation = await store.find(reservationId);
    return reservation != null && await frontDesk.inService(reservation.room);
  }

  Future<void> confirm(String reservationId) async {
    final reservation = await store.find(reservationId);
    if (reservation == null || !reservation.confirm()) {
      throw StateError(
        'There is no held reservation $reservationId to confirm.',
      );
    }

    await notifications.sendConfirmation(
      Confirmation(
        reservation.id,
        reservation.guest.email,
        reservation.room.number,
        reservation.stay.checkIn,
        reservation.stay.checkOut,
      ),
    );
  }

  Future<void> release(String reservationId) async {
    (await store.find(reservationId))?.release();
  }

  Future<bool> cancel(String reservationId) async =>
      (await store.find(reservationId))?.cancel() ?? false;

  Future<Reservation?> findReservation(String reservationId) async =>
      store.find(reservationId);

  Future<SpecialRequestEdit> editSpecialRequest(
    String reservationId,
    String? text,
    Map<String, int> basedOn,
  ) async {
    final current = await store.lockSpecialRequest(reservationId);
    if (current == null || current.status != ReservationStatus.confirmed) {
      return const SpecialRequestEdit('NotFound');
    }
    if ((basedOn[machine] ?? 0) > (current.version[machine] ?? 0)) {
      return const SpecialRequestEdit('Ahead');
    }
    final comparison = compare(basedOn, current.version);
    if (comparison == Comparison.same || comparison == Comparison.newer) {
      final version = advance(basedOn, current.version);
      await store.writeSpecialRequest(reservationId, text, version);
      return SpecialRequestEdit('Applied', text, version);
    }
    if (comparison == Comparison.older) {
      if (current.text == text) {
        return SpecialRequestEdit('Applied', current.text, current.version);
      }
      return const SpecialRequestEdit('Stale');
    }
    await store.keepClash(reservationId, current, text, basedOn);
    return const SpecialRequestEdit('Clash');
  }
}
