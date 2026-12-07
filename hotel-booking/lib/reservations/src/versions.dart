import 'dart:math';

import 'domain.dart';

const machine = 'A';

enum Comparison { same, older, newer, clash }

Comparison compare(Map<String, int> basedOn, Map<String, int> stored) {
  final pairs = [
    for (final name in {...basedOn.keys, ...stored.keys})
      (mine: basedOn[name] ?? 0, theirs: stored[name] ?? 0),
  ];
  if (pairs.every((pair) => pair.mine == pair.theirs)) return Comparison.same;
  if (pairs.every((pair) => pair.mine <= pair.theirs)) return Comparison.older;
  if (pairs.every((pair) => pair.mine >= pair.theirs)) return Comparison.newer;
  return Comparison.clash;
}

Map<String, int> advance(Map<String, int> basedOn, Map<String, int> stored) {
  final merged = {
    for (final name in {...basedOn.keys, ...stored.keys})
      name: max(basedOn[name] ?? 0, stored[name] ?? 0),
  };
  merged[machine] = (merged[machine] ?? 0) + 1;
  return {for (final name in merged.keys.toList()..sort()) name: merged[name]!};
}

class SpecialRequestState {
  const SpecialRequestState(this.status, this.text, this.version);

  final ReservationStatus status;
  final String? text;
  final Map<String, int> version;
}

class SpecialRequestEdit {
  const SpecialRequestEdit(this.outcome, [this.text, this.version]);

  final String outcome;
  final String? text;
  final Map<String, int>? version;
}
