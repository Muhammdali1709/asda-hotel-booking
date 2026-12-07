library;

import 'dart:async';

class Confirmation {
  const Confirmation(
    this.reservationId,
    this.guestEmail,
    this.roomNumber,
    this.checkIn,
    this.checkOut,
  );

  final String reservationId;
  final String guestEmail;
  final String roomNumber;
  final DateTime checkIn;
  final DateTime checkOut;
}

class NotificationCounts {
  const NotificationCounts(
    this.accepted,
    this.rejected,
    this.completed,
    this.queued,
  );

  final int accepted;
  final int rejected;
  final int completed;
  final int queued;
}

abstract interface class NotificationSender {
  FutureOr<void> sendConfirmation(Confirmation confirmation);
}

abstract interface class CountingNotificationSender
    implements NotificationSender {
  NotificationCounts counts();
}
