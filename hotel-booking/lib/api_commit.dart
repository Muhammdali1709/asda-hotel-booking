library;

import 'dart:async';
import 'dart:io';

import 'package:postgres/postgres.dart';

const undefinedObject = '42704';

enum Outcome { committed, aborted }

abstract interface class Participant {
  String get name;

  FutureOr<bool> prepare(String gid);

  FutureOr<bool> commitPrepared(String gid);

  FutureOr<void> rollbackPrepared(String gid);
}

abstract interface class DecisionLog {
  FutureOr<bool> write(String transaction, String decision);
}

class DecisionNotWritten implements Exception {
  DecisionNotWritten(this.transaction);

  final String transaction;

  @override
  String toString() => 'DecisionNotWritten: $transaction';
}

class TwoPhaseCommit {
  TwoPhaseCommit(this._log, [this._betweenPhases]);

  final DecisionLog _log;

  final void Function(String transaction)? _betweenPhases;

  Future<Outcome> commit(
    String transaction,
    List<Participant> participants,
  ) async {
    final asked = <Participant>[];
    for (final participant in participants) {
      asked.add(participant);
      if (!await participant.prepare('${participant.name}-$transaction')) {
        await _abort(transaction, asked);
        return Outcome.aborted;
      }
    }

    if (!await _log.write(transaction, 'commit')) {
      final names = participants
          .map((participant) => '${participant.name}-$transaction')
          .join(' and ');
      print(
        'Not finished: $names are prepared and the decision for $transaction may not be '
        'written; read the decisions table and finish both by hand (docs/two-databases.md).',
      );
      throw DecisionNotWritten(transaction);
    }
    _betweenPhases?.call(transaction);

    for (final participant in participants) {
      final gid = '${participant.name}-$transaction';
      if (!await participant.commitPrepared(gid)) {
        print(
          "Not finished: COMMIT PREPARED '$gid' did not go through. The decision is commit, "
          'so finish it by hand (docs/two-databases.md).',
        );
      }
    }
    return Outcome.committed;
  }

  Future<void> _abort(String transaction, List<Participant> asked) async {
    await _log.write(transaction, 'abort');

    for (final participant in asked) {
      await participant.rollbackPrepared('${participant.name}-$transaction');
    }
  }
}

bool _cameFromPostgres(Object error) =>
    error is PgException ||
    error is SocketException ||
    error is TimeoutException;

String reason(Object error) => error is PgException ? error.message : '$error';

typedef Connect = Future<Connection> Function();

Future<void> _onItsOwnConnection(
  Connect connect,
  Future<void> Function(Connection) work,
) async {
  final connection = await connect();
  try {
    await work(connection);
  } finally {
    await connection.close();
  }
}

class PostgresParticipant implements Participant {
  PostgresParticipant(this.name, this._transaction, this._commits);

  @override
  final String name;

  final Session _transaction;

  final Connect _commits;

  bool _answeredNo = false;

  @override
  Future<bool> prepare(String gid) async {
    try {
      await _transaction.execute("PREPARE TRANSACTION '$gid'");
      return true;
    } catch (error) {
      if (!_cameFromPostgres(error)) rethrow;

      final code = error is ServerException ? error.code : null;
      _answeredNo =
          code != null && !code.startsWith('08') && !code.startsWith('57');
      print('$gid did not promise (${reason(error)}).');
      return false;
    }
  }

  @override
  Future<bool> commitPrepared(String gid) async {
    try {
      await _finish("COMMIT PREPARED '$gid'");
      return true;
    } catch (error) {
      if (!_cameFromPostgres(error)) rethrow;
      print("COMMIT PREPARED '$gid' failed (${reason(error)}).");
      return false;
    }
  }

  @override
  Future<void> rollbackPrepared(String gid) async {
    if (_answeredNo) return;
    try {
      await _finish("ROLLBACK PREPARED '$gid'");
    } catch (error) {
      if (!_cameFromPostgres(error)) rethrow;
      if (error is ServerException && error.code == undefinedObject) {
        return;
      }
      print(
        "Not finished: ROLLBACK PREPARED '$gid' failed (${reason(error)}); undo it by hand.",
      );
    }
  }

  Future<void> _finish(String statement) => _onItsOwnConnection(
    _commits,
    (connection) => connection.execute(statement),
  );
}

class PostgresDecisionLog implements DecisionLog {
  PostgresDecisionLog(this._commits);

  final Connect _commits;

  @override
  Future<bool> write(String transaction, String decision) async {
    try {
      await _onItsOwnConnection(
        _commits,
        (connection) => connection.runTx(
          (session) => session.execute(
            Sql.named(
              'INSERT INTO decisions (reservation_id, decision) VALUES (@id, @decision)',
            ),
            parameters: {'id': transaction, 'decision': decision},
          ),
        ),
      );
      return true;
    } catch (error) {
      if (!_cameFromPostgres(error)) rethrow;
      print(
        'The decision $decision for $transaction was not written (${reason(error)}).',
      );
      return false;
    }
  }
}
