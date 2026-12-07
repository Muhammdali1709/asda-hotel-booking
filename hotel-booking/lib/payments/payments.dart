library;

enum PaymentStatus { paid, declined }

abstract interface class PaymentService {
  PaymentStatus takeDeposit(String reservationId, int amountCents);
}
