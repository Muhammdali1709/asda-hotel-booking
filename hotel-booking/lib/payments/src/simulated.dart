import '../payments.dart';

class SimulatedPaymentService implements PaymentService {
  @override
  PaymentStatus takeDeposit(String reservationId, int amountCents) =>
      amountCents > 0 ? PaymentStatus.paid : PaymentStatus.declined;
}
