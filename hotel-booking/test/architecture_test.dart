import 'dart:io';

import 'package:test/test.dart';

typedef Use = ({String file, String import, String module, bool internal});

List<Use> importsOf(String module) {
  final uses = <Use>[];
  for (final entity in Directory('lib/$module').listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final file = entity.path.replaceAll(r'\', '/');
    final imports = RegExp(r"^import '([^']+)'", multiLine: true);
    for (final match in imports.allMatches(entity.readAsStringSync())) {
      final target = match[1]!;
      final ours = target.startsWith('package:hotel_booking/');
      if (!ours && target.contains(':')) continue;
      final path = ours
          ? 'lib/${target.substring('package:hotel_booking/'.length)}'
          : Uri.parse(file).resolve(target).path;
      final parts = path.split('/');
      uses.add((
        file: file,
        import: target,
        module: parts[1],
        internal: parts.length > 3 && parts[2] == 'src',
      ));
    }
  }
  return uses;
}

void main() {
  test('Reservations uses only the public contracts of other modules', () {
    for (final use in importsOf('reservations')) {
      expect(
        use.module == 'reservations' || !use.internal,
        isTrue,
        reason: '${use.file} imports ${use.import}',
      );
    }
  });

  test('Rooms does not depend on any other module', () {
    for (final use in importsOf('rooms')) {
      expect(
        ['reservations', 'payments', 'notifications'],
        isNot(contains(use.module)),
        reason: '${use.file} imports ${use.import}',
      );
    }
  });

  test('Payments and Notifications do not depend on Reservations', () {
    for (final use in [
      ...importsOf('payments'),
      ...importsOf('notifications'),
    ]) {
      expect(
        use.module,
        isNot('reservations'),
        reason: '${use.file} imports ${use.import}',
      );
    }
  });
}
