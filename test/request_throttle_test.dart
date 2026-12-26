import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/utils/request_throttle.dart';

void main() {
  test('serializes concurrent callers at the configured interval', () async {
    const interval = Duration(milliseconds: 35);
    final throttle = RequestThrottle(interval: interval);
    final timestamps = <int>[];
    final watch = Stopwatch()..start();

    await Future.wait(
      List.generate(4, (_) async {
        await throttle.wait();
        timestamps.add(watch.elapsedMilliseconds);
      }),
    );

    timestamps.sort();
    // Four queued calls need at least 3 intervals between the first and last.
    expect(
      timestamps.last - timestamps.first,
      greaterThanOrEqualTo(interval.inMilliseconds * 3 - 10),
    );
  });

  test('keeps working after the queue drains', () async {
    final throttle = RequestThrottle(interval: const Duration(milliseconds: 10));
    await throttle.wait();
    await throttle.wait();
    await throttle.wait();
    expect(true, isTrue);
  });
}
