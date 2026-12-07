import 'package:hotel_booking/reservations/reservations.dart';
import 'package:test/test.dart';

void main() {
  test('an edit that saw exactly what is stored is the same', () {
    expect(compare({'A': 2, 'B': 1}, {'A': 2, 'B': 1}), Comparison.same);
  });

  test('an edit that missed a stored change is older', () {
    expect(compare({'A': 1, 'B': 1}, {'A': 2, 'B': 1}), Comparison.older);
  });

  test(
    'an edit that saw everything and more is newer, and moves this machine on',
    () {
      expect(compare({'A': 1, 'B': 1}, {'A': 1}), Comparison.newer);
      expect(advance({'A': 1, 'B': 1}, {'A': 1}), {'A': 2, 'B': 1});
    },
  );

  test('two edits that never saw each other clash', () {
    expect(compare({'B': 1}, {'A': 1}), Comparison.clash);
  });
}
