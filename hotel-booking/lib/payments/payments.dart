library;

import 'dart:async';

enum PaymentStatus { paid, declined, unavailable }

abstract interface class PaymentService {
  FutureOr<PaymentStatus> takeDeposit(
    String reservationId,
    String guestEmail,
    int amountCents,
  );
}
