import '../payments.dart';

const startingBalances = {
  'maya@example.com': 500 * 100,
  'omar@example.com': 500 * 100,
  'nora@example.com': 500 * 100,
  'ali@example.com': 100 * 100,
};

class InMemoryCardCompany implements CardCompany {
  InMemoryCardCompany(Map<String, int> balances, [Set<String>? closed])
    : balances = {...balances},
      closed = {...?closed};

  final Map<String, int> balances;
  final Set<String> closed;
  final Map<String, (String, int)> charges = {};
  final List<String> calls = [];

  @override
  ChargeStatus charge(
    String requestId,
    String reservationId,
    String guestEmail,
    int amountCents,
  ) {
    calls.add('charge $requestId');
    if (charges[requestId] case (final kind, _)) {
      return kind == 'charge' ? ChargeStatus.charged : ChargeStatus.declined;
    }
    final balance = balances[guestEmail];
    if (balance == null ||
        balance < amountCents ||
        closed.contains(guestEmail)) {
      charges[requestId] = ('declined', 0);
      return ChargeStatus.declined;
    }
    balances[guestEmail] = balance - amountCents;
    charges[requestId] = ('charge', amountCents);
    return ChargeStatus.charged;
  }

  @override
  RefundStatus refund(
    String requestId,
    String chargeRequest,
    String reservationId,
    String guestEmail,
    int amountCents,
  ) {
    calls.add('refund $requestId');
    final charged = charges[chargeRequest];
    if (charged == null) {
      charges[chargeRequest] = ('void', 0);
      return RefundStatus.refunded;
    }
    if (charged.$1 != 'charge' || charges.containsKey(requestId)) {
      return RefundStatus.refunded;
    }
    if (closed.contains(guestEmail)) return RefundStatus.refused;
    balances[guestEmail] = balances[guestEmail]! + amountCents;
    charges[requestId] = ('refund', amountCents);
    return RefundStatus.refunded;
  }
}
