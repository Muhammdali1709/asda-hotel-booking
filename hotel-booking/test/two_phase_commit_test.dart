import 'package:hotel_booking/api_commit.dart';
import 'package:test/test.dart';

class RecordingDatabase implements Participant {
  RecordingDatabase(this.name, this._events, {this._votesYes = true});

  @override
  final String name;
  final List<String> _events;
  final bool _votesYes;

  @override
  bool prepare(String gid) {
    _events.add("PREPARE TRANSACTION '$gid'");
    return _votesYes;
  }

  @override
  bool commitPrepared(String gid) {
    _events.add("COMMIT PREPARED '$gid'");
    return true;
  }

  @override
  void rollbackPrepared(String gid) {
    _events.add("ROLLBACK PREPARED '$gid'");
  }
}

class RecordingLog implements DecisionLog {
  RecordingLog(this._events);

  final List<String> _events;

  @override
  bool write(String transaction, String decision) {
    _events.add('decisions: $transaction $decision');
    return true;
  }
}

void main() {
  test('the decision is written before anybody is told to commit', () async {
    final events = <String>[];
    final coordinator = TwoPhaseCommit(RecordingLog(events));

    final outcome = await coordinator.commit('R101', [
      RecordingDatabase('booking', events),
      RecordingDatabase('payment', events),
    ]);

    expect(outcome, Outcome.committed);
    expect(events, [
      "PREPARE TRANSACTION 'booking-R101'",
      "PREPARE TRANSACTION 'payment-R101'",
      'decisions: R101 commit',
      "COMMIT PREPARED 'booking-R101'",
      "COMMIT PREPARED 'payment-R101'",
    ]);
  });

  test('a no from payments undoes the promise of bookings', () async {
    final events = <String>[];
    final coordinator = TwoPhaseCommit(RecordingLog(events));

    final outcome = await coordinator.commit('R101', [
      RecordingDatabase('booking', events),
      RecordingDatabase('payment', events, votesYes: false),
    ]);

    expect(outcome, Outcome.aborted);

    expect(events, [
      "PREPARE TRANSACTION 'booking-R101'",
      "PREPARE TRANSACTION 'payment-R101'",
      'decisions: R101 abort',
      "ROLLBACK PREPARED 'booking-R101'",
      "ROLLBACK PREPARED 'payment-R101'",
    ]);
  });
}
