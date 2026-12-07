import '../payments.dart';

const startingBalances = {
  'maya@example.com': 500 * 100,
  'omar@example.com': 500 * 100,
  'nora@example.com': 500 * 100,
  'ali@example.com': 100 * 100,
};

class InMemoryPaymentService implements PaymentService {
  InMemoryPaymentService(Map<String, int> balances) : balances = {...balances};

  final Map<String, int> balances;
  final Map<String, int> taken = {};

  @override
  PaymentStatus takeDeposit(
    String reservationId,
    String guestEmail,
    int amountCents,
  ) {
    final balance = balances[guestEmail];
    if (balance == null || balance < amountCents) return PaymentStatus.declined;
    balances[guestEmail] = balance - amountCents;
    taken[reservationId] = amountCents;
    return PaymentStatus.paid;
  }
}
