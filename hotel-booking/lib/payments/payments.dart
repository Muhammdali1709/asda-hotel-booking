library;

import 'dart:async';

enum ChargeStatus { charged, declined, unavailable }

enum RefundStatus { refunded, refused, unavailable }

abstract interface class CardCompany {
  FutureOr<ChargeStatus> charge(
    String requestId,
    String reservationId,
    String guestEmail,
    int amountCents,
  );

  FutureOr<RefundStatus> refund(
    String requestId,
    String chargeRequest,
    String reservationId,
    String guestEmail,
    int amountCents,
  );
}
