library;

import 'dart:async';

import 'package:shelf/shelf.dart';

import 'reservations/reservations.dart';

enum ReadFrom { replica, primary }

class ReadAnswer {
  ReadAnswer(this.answer, this.from);

  final Response answer;
  final ReadFrom from;
}

typedef ReadWork = Future<ReadAnswer> Function(
  ReadFrom wanted,
  FutureOr<Response> Function(BookingService service) work,
);

const cookieName = 'hotel-wrote-at';
const readFromHeader = 'hotel-read-from';

const _latestMs = 8640000000000000;
final _wholeMs = RegExp(r'^[0-9]{1,16}$');

String? _cookieValue(Request request, String name) {
  for (final pair in (request.headers['cookie'] ?? '').split(';')) {
    final separator = pair.indexOf('=');
    if (separator > 0 && pair.substring(0, separator).trim() == name) {
      return pair.substring(separator + 1).trim();
    }
  }
  return null;
}

Response answered(ReadAnswer read) =>
    read.answer.change(headers: {readFromHeader: read.from.name});

class ReadYourWrites {
  ReadYourWrites(this._now, this.window);

  final DateTime Function() _now;
  final Duration window;

  Response remember(Response response) => response.change(
    headers: {
      'set-cookie':
          '$cookieName=${_now().millisecondsSinceEpoch}; '
          'Max-Age=${window.inSeconds}; Path=/; SameSite=Lax; HttpOnly',
    },
  );

  ReadFrom choose(Request request) {
    final text = _cookieValue(request, cookieName);
    if (text == null ||
        !_wholeMs.hasMatch(text) ||
        int.parse(text) > _latestMs) {
      return ReadFrom.replica;
    }

    final wroteAt = DateTime.fromMillisecondsSinceEpoch(
      int.parse(text),
      isUtc: true,
    );
    final age = _now().difference(wroteAt);
    return age < window ? ReadFrom.primary : ReadFrom.replica;
  }
}
