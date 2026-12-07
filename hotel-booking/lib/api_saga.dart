library;

import 'dart:async';

import 'package:postgres/postgres.dart' hide DateRange;

import 'payments/payments.dart';
import 'reservations/reservations.dart';
import 'rooms/rooms.dart';

enum SagaState {
  roomReserved('room_reserved'),
  charged('charged'),
  done('done'),
  compensating('compensating'),
  compensated('compensated'),
  stuck('stuck');

  const SagaState(this.value);

  final String value;
}

const unfinishedStates = {
  SagaState.roomReserved,
  SagaState.charged,
  SagaState.compensating,
};

enum Outcome {
  booked('Booked'),
  depositDeclined('DepositDeclined'),

  roomWithdrawn('RoomWithdrawn'),
  depositUnconfirmed('DepositUnconfirmed');

  const Outcome(this.value);

  final String value;
}

class SagaRun {
  const SagaRun(
    this.reservationId,
    this.state,
    this.guestEmail,
    this.amountCents,
    this.chargeRequest, {
    this.refundRequest,
    this.outcome,
    this.note,
  });

  final String reservationId;
  final SagaState state;
  final String guestEmail;
  final int amountCents;
  final String chargeRequest;
  final String? refundRequest;
  final Outcome? outcome;
  final String? note;

  SagaRun copyWith({
    SagaState? state,
    String? refundRequest,
    Outcome? outcome,
    String? note,
  }) => SagaRun(
    reservationId,
    state ?? this.state,
    guestEmail,
    amountCents,
    chargeRequest,
    refundRequest: refundRequest ?? this.refundRequest,
    outcome: outcome ?? this.outcome,
    note: note ?? this.note,
  );
}

abstract interface class SagaLog {
  FutureOr<void> start(SagaRun run);

  FutureOr<bool> move(SagaRun run, SagaState fromState);

  FutureOr<SagaRun?> find(String reservationId);

  FutureOr<List<SagaRun>> unfinished();
}

class HotelWork {
  HotelWork(this.service, this.keys, this.runs);

  final BookingService service;
  final IdempotencyStore keys;
  final SagaLog runs;
}

typedef Hotel = Future<T> Function<T>(
  FutureOr<T> Function(HotelWork work) work,
);

class LostRace implements Exception {
  LostRace(this.message);

  final String message;

  @override
  String toString() => 'LostRace: $message';
}

class SagaAnswer {
  const SagaAnswer({
    this.reservationId,
    this.outcome,
    this.refused,
    this.inProgress = false,
    this.keyReused = false,
  });

  final String? reservationId;
  final Outcome? outcome;
  final String? refused;
  final bool inProgress;
  final bool keyReused;

  @override
  String toString() {
    if (outcome == Outcome.booked) return 'Accepted $reservationId';
    if (outcome case final decided?) return decided.value;
    if (refused case final reason?) return reason;
    return inProgress ? 'BookingInProgress' : 'IdempotencyKeyReused';
  }
}

class BookingSaga {
  BookingSaga(this._hotel, this._card, {this._afterCharge, this._roomsChanged});

  final Hotel _hotel;
  final CardCompany _card;
  final void Function(String chargeRequest)? _afterCharge;
  final FutureOr<void> Function()? _roomsChanged;

  Future<SagaAnswer> book(
    Guest guest,
    Room room,
    DateRange stay, {
    String? key,
    String requestHash = '',
  }) async {
    final started = await _hotel<Object>(
      (work) => _hold(work, guest, room, stay, key, requestHash),
    );
    if (started is SagaAnswer) return started;
    final run = started as SagaRun;
    await _roomsChanged?.call();
    await _drive(run);
    return _hotel(
      (work) async =>
          answer(await work.runs.find(run.reservationId), run.reservationId),
    );
  }

  Future<List<(String, SagaState, SagaState)>> resumeUnfinished() async {
    final resumed = <(String, SagaState, SagaState)>[];
    for (final run in await _hotel<List<SagaRun>>(
      (work) => work.runs.unfinished(),
    )) {
      await _drive(run);
      final after = await _hotel<SagaRun?>(
        (work) => work.runs.find(run.reservationId),
      );
      resumed.add((run.reservationId, run.state, after!.state));
    }
    return resumed;
  }

  Future<Object> _hold(
    HotelWork work,
    Guest guest,
    Room room,
    DateRange stay,
    String? key,
    String requestHash,
  ) async {
    if (key != null) {
      final claim = await work.keys.claim(key, requestHash);
      if (!claim.claimed) {
        if (claim.storedHash != requestHash) {
          return const SagaAnswer(keyReused: true);
        }
        final made = claim.storedReservationId;
        return answer(made == null ? null : await work.runs.find(made), made);
      }
    }
    final held = await work.service.hold(guest, room, stay);
    final reservationId = held.reservationId;
    if (reservationId == null) {
      if (key != null) await work.keys.release(key);
      return SagaAnswer(refused: held.outcome);
    }

    final run = SagaRun(
      reservationId,
      SagaState.roomReserved,
      guest.email,
      depositPerNightCents * stay.nights(),
      'c-$reservationId',
    );
    await work.runs.start(run);
    if (key != null) await work.keys.complete(key, reservationId);
    return run;
  }

  Future<void> _drive(SagaRun run) async {
    var current = run;
    try {
      if (current.state == SagaState.roomReserved) {
        current = await _charge(current);
      }
      if (current.state == SagaState.charged) current = await _confirm(current);
      if (current.state == SagaState.compensating) await _refund(current);
    } on LostRace {
      return;
    }
  }

  Future<SagaRun> _charge(SagaRun run) async {
    final status = await _card.charge(
      run.chargeRequest,
      run.reservationId,
      run.guestEmail,
      run.amountCents,
    );
    if (status == ChargeStatus.charged) {
      _afterCharge?.call(run.chargeRequest);
      final moved = run.copyWith(state: SagaState.charged);
      await _hotel<void>((work) => move(work, moved, SagaState.roomReserved));
      return moved;
    }
    if (status == ChargeStatus.declined) {
      return _notBooked(
        run.copyWith(
          state: SagaState.compensated,
          outcome: Outcome.depositDeclined,
        ),
        SagaState.roomReserved,
      );
    }

    return _notBooked(
      run.copyWith(
        state: SagaState.compensating,
        outcome: Outcome.depositUnconfirmed,
        refundRequest: 'r-${run.reservationId}',
      ),
      SagaState.roomReserved,
    );
  }

  Future<SagaRun> _confirm(SagaRun run) async {
    Future<SagaRun> confirm(HotelWork work) async {
      if (await work.service.canConfirm(run.reservationId)) {
        final booked = run.copyWith(
          state: SagaState.done,
          outcome: Outcome.booked,
        );
        await move(work, booked, SagaState.charged);
        await work.service.confirm(run.reservationId);
        return booked;
      }

      final refused = run.copyWith(
        state: SagaState.compensating,
        outcome: Outcome.roomWithdrawn,
        refundRequest: 'r-${run.reservationId}',
      );
      await decideNotBooked(work, refused, SagaState.charged);
      return refused;
    }

    final decided = await _hotel(confirm);
    await _roomsChanged?.call();
    return decided;
  }

  Future<void> _refund(SagaRun run) async {
    final refundRequest = run.refundRequest ?? 'r-${run.reservationId}';
    final status = await _card.refund(
      refundRequest,
      run.chargeRequest,
      run.reservationId,
      run.guestEmail,
      run.amountCents,
    );
    if (status == RefundStatus.refunded) {
      await _hotel<void>(
        (work) => move(
          work,
          run.copyWith(state: SagaState.compensated),
          SagaState.compensating,
        ),
      );
    } else if (status == RefundStatus.refused) {
      final note = 'refund $refundRequest refused: the card is closed';
      await _hotel<void>(
        (work) => move(
          work,
          run.copyWith(state: SagaState.stuck, note: note),
          SagaState.compensating,
        ),
      );
    }
  }

  Future<SagaRun> _notBooked(SagaRun decided, SagaState fromState) async {
    await _hotel<void>((work) => decideNotBooked(work, decided, fromState));
    await _roomsChanged?.call();
    return decided;
  }
}

Future<void> move(HotelWork work, SagaRun run, SagaState fromState) async {
  if (!await work.runs.move(run, fromState)) {
    throw LostRace('${run.reservationId} is no longer ${fromState.value}');
  }
}

Future<void> decideNotBooked(
  HotelWork work,
  SagaRun decided,
  SagaState fromState,
) async {
  await move(work, decided, fromState);
  await work.service.release(decided.reservationId);
  await work.keys.releaseFor(decided.reservationId);
}

SagaAnswer answer(SagaRun? run, String? reservationId) {
  if (run == null) {
    return SagaAnswer(reservationId: reservationId, outcome: Outcome.booked);
  }
  if (run.outcome == null) {
    return SagaAnswer(reservationId: reservationId, inProgress: true);
  }
  return SagaAnswer(reservationId: reservationId, outcome: run.outcome);
}

class PostgresSagaLog implements SagaLog {
  PostgresSagaLog(this._db);

  final Session _db;

  static const _columns =
      'reservation_id, state, guest_email, CAST(amount * 100 AS integer), '
      'charge_request, refund_request, outcome, note';

  @override
  Future<void> start(SagaRun run) async {
    await _db.execute(
      Sql.named(
        'INSERT INTO saga_runs (reservation_id, state, guest_email, amount, charge_request) '
        'VALUES (@id, @state, @guest, @cents / 100.0, @charge)',
      ),
      parameters: {
        'id': run.reservationId,
        'state': run.state.value,
        'guest': run.guestEmail,
        'cents': run.amountCents,
        'charge': run.chargeRequest,
      },
    );
  }

  @override
  Future<bool> move(SagaRun run, SagaState fromState) async {
    final changed = await _db.execute(
      Sql.named(
        'UPDATE saga_runs SET state = @state, refund_request = @refund, '
        'outcome = @outcome, note = @note, updated_at = now() '
        'WHERE reservation_id = @id AND state = @fromState',
      ),
      parameters: {
        'state': run.state.value,
        'refund': run.refundRequest,
        'outcome': run.outcome?.value,
        'note': run.note,
        'id': run.reservationId,
        'fromState': fromState.value,
      },
    );
    return changed.affectedRows == 1;
  }

  @override
  Future<SagaRun?> find(String reservationId) async {
    final rows = await _db.execute(
      Sql.named('SELECT $_columns FROM saga_runs WHERE reservation_id = @id'),
      parameters: {'id': reservationId},
    );
    return rows.isEmpty ? null : _toRun(rows.first);
  }

  @override
  Future<List<SagaRun>> unfinished() async {
    final rows = await _db.execute(
      'SELECT $_columns FROM saga_runs '
      "WHERE state IN ('room_reserved', 'charged', 'compensating') ORDER BY reservation_id",
    );
    return [for (final row in rows) _toRun(row)];
  }
}

SagaRun _toRun(ResultRow row) {
  final [
    reservationId,
    state,
    guestEmail,
    amountCents,
    chargeRequest,
    refundRequest,
    outcome,
    note,
  ] = row;
  return SagaRun(
    reservationId as String,
    SagaState.values.firstWhere((known) => known.value == state),
    guestEmail as String,
    amountCents as int,
    chargeRequest as String,
    refundRequest: refundRequest as String?,
    outcome: outcome == null
        ? null
        : Outcome.values.firstWhere((known) => known.value == outcome),
    note: note as String?,
  );
}

class InMemorySagaLog implements SagaLog {
  final Map<String, SagaRun> runs = {};

  @override
  void start(SagaRun run) {
    runs[run.reservationId] = run;
  }

  @override
  bool move(SagaRun run, SagaState fromState) {
    if (runs[run.reservationId]!.state != fromState) return false;
    runs[run.reservationId] = run;
    return true;
  }

  @override
  SagaRun? find(String reservationId) => runs[reservationId];

  @override
  List<SagaRun> unfinished() =>
      runs.values.where((run) => unfinishedStates.contains(run.state)).toList()
        ..sort((a, b) => a.reservationId.compareTo(b.reservationId));
}
