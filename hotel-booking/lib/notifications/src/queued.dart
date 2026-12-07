import 'dart:async';
import 'dart:collection';

import '../notifications.dart';

class QueuedNotificationSender implements CountingNotificationSender {
  QueuedNotificationSender(
    this._sender, {
    this._capacity = 10,
    int workers = 1,
  }) {
    _workers = List.generate(workers, (_) => _drain());
  }

  final NotificationSender _sender;
  final int _capacity;
  final Queue<Confirmation> _jobs = Queue<Confirmation>();
  late final List<Future<void>> _workers;
  int _accepted = 0;
  int _rejected = 0;
  int _completed = 0;
  bool _stopping = false;

  @override
  void sendConfirmation(Confirmation confirmation) {
    if (_jobs.length >= _capacity) {
      _rejected++;
      return;
    }
    _jobs.add(confirmation);
    _accepted++;
  }

  @override
  NotificationCounts counts() =>
      NotificationCounts(_accepted, _rejected, _completed, _jobs.length);

  Future<void> close({bool drain = true}) async {
    if (drain) {
      while (_jobs.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
    _stopping = true;
    await Future.wait(_workers);
  }

  Future<void> _drain() async {
    while (!_stopping) {
      if (_jobs.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        continue;
      }
      final confirmation = _jobs.removeFirst();
      try {
        await _sender.sendConfirmation(confirmation);
        _completed++;
      } catch (failure) {
        continue;
      }
    }
  }
}
