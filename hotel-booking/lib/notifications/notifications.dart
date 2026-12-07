library;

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

abstract interface class NotificationSender {
  void sendConfirmation(Confirmation confirmation);
}
