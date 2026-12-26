import 'dart:async';

/// Serializes requests so concurrent callers never wake up together and burst
/// past the minimum [interval] between two network calls.
class RequestThrottle {
  RequestThrottle({required this.interval});

  final Duration interval;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> _gate = Future<void>.value();

  Future<void> wait() {
    final previous = _gate;
    final next = previous
        .then<void>((_) {}, onError: (Object _) {})
        .then<void>((_) async {
          final now = DateTime.now();
          final earliest = _last.add(interval);
          if (earliest.isAfter(now)) {
            await Future<void>.delayed(earliest.difference(now));
          }
          _last = DateTime.now();
        });
    _gate = next;
    return next;
  }
}
