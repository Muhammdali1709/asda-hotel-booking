import 'dart:convert';
import 'dart:io';

const maya = {
  'guestName': 'Maya',
  'guestEmail': 'maya@example.com',
  'room': 'R7',
  'checkIn': '2026-11-12',
  'checkOut': '2026-11-14',
};
const omar = {
  'guestName': 'Omar',
  'guestEmail': 'omar@example.com',
  'room': 'R7',
  'checkIn': '2026-11-12',
  'checkOut': '2026-11-14',
};
const reasons = {
  201: '201 Created   ',
  409: '409 Conflict  ',
  400: '400 Bad Request  ',
};

Future<String> book(
  HttpClient client,
  String base,
  Map<String, String> body,
) async {
  final request = await client.postUrl(Uri.parse('$base/reservations'));
  request.headers.contentType = ContentType.json;
  request.write(jsonEncode(body));
  final response = await request.close();
  final text = await response.transform(utf8.decoder).join();
  return '${reasons[response.statusCode] ?? '${response.statusCode}  '}$text';
}

Future<void> main(List<String> args) async {
  const mayaBase = 'http://localhost:5080';
  final omarBase = args.isNotEmpty ? args[0] : mayaBase;
  final client = HttpClient();

  final warmUp = await (await client.getUrl(Uri.parse('$mayaBase/stats')))
      .close();
  await warmUp.drain<void>();

  print(
    'Two bookings for R7, 2026-11-12 to 2026-11-14, sent at the same moment.',
  );
  if (omarBase != mayaBase) print('Maya -> $mayaBase   Omar -> $omarBase');
  print('');

  final mayaRequest = book(client, mayaBase, maya);
  final omarRequest = Future<void>.delayed(const Duration(milliseconds: 500))
      .then((_) => book(client, omarBase, omar));
  final answers = await Future.wait([mayaRequest, omarRequest]);
  client.close();

  print('Maya -> ${answers[0]}');
  print('Omar -> ${answers[1]}');
  print('');

  final accepted = answers.where((answer) => answer.startsWith('201')).length;
  print('Confirmed reservations for R7 on 12-14 Nov: $accepted');
  print(
    accepted > 1
        ? 'DOUBLE BOOKED: the room has two confirmed reservations for the same nights.'
        : 'CORRECT: one booking was accepted and one was refused.',
  );
}
