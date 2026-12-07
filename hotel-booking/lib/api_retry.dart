library;

import 'dart:async';
import 'dart:math';

const baseMs = 100;
const ceilingMs = 3200;

final _random = Random();
final _stopwatch = Stopwatch()..start();

int anyWaitUpTo(int ceiling) => _random.nextInt(ceiling + 1);

Future<void> pauseFor(int milliseconds) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

int monotonicNow() => _stopwatch.elapsedMilliseconds;

Future<T> withBackoff<T>(
  FutureOr<T> Function() operation,
  int deadlineMs, {
  int Function(int ceiling) wait = anyWaitUpTo,
  FutureOr<void> Function(int milliseconds) sleep = pauseFor,
  int Function() now = monotonicNow,
}) async {
  final start = now();
  var ceiling = baseMs;
  while (true) {
    try {
      return await operation();
    } catch (failure) {
      final pause = wait(ceiling);

      if (now() - start + pause > deadlineMs) rethrow;
      await sleep(pause);

      ceiling = min(ceiling * 2, ceilingMs);
    }
  }
}
