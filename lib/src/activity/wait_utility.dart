import 'dart:async';
import 'dart:math';

/// The wait utility class provides methods to wait for fixed duration, random duration, or wait til a condition is met, or timeout reached.
class WaitUtility {
  WaitUtility._();

  static final Random _random = Random(DateTime.now().millisecondsSinceEpoch);

  /// Wait for a fixed duration
  /// [timeout] - default timeout is 30 seconds.
  static Future<void> wait({
    Duration timeout = const Duration(seconds: 30),
  }) async {
    await Future.delayed(timeout);
  }

  /// Poll for a [condition] at regular intervals ([interval]) up to [timeout].
  /// [condition] optionally takes elapsedTime, and percentage of timeout elapsed as information parameters
  /// If condition return true, the wait operation is aborted, else it continues to wait
  /// [interval] is the polling interval in which the condition is checked
  /// [timeout] is the total duration the wait operation will wait for condition to be met before aborting.
  /// [throwExceptionOnTimeout], if true will throw an exception if timeout reached.
  static Future<void> waitForCondition(
    bool Function(Duration elapsedTime, double elapsedPercentage) condition, {
    Duration interval = const Duration(milliseconds: 100),
    Duration timeout = const Duration(seconds: 30),
    bool throwExceptionOnTimeout = false,
  }) async {
    final stopwatch = Stopwatch()..start();
    // check condition
    while (!condition(
      stopwatch.elapsed,
      (stopwatch.elapsedMicroseconds / timeout.inMicroseconds).clamp(0.0, 1.0),
    )) {
      // check if timeout has elapsed
      if (stopwatch.elapsed >= timeout) {
        if (throwExceptionOnTimeout) {
          throw TimeoutException('Condition was not met');
        } else {
          break;
        }
      }
      // wait for a short interval (before re-trying)
      await Future.delayed(interval);
    }
  }

  /// Wait for a random duration between [duration1] and [duration2]
  static Future<void> waitForRandomDuration({
    Duration duration1 = const Duration(seconds: 30),
    Duration duration2 = const Duration(seconds: 60),
  }) async {
    await Future.delayed(
      randomDuration(duration1: duration1, duration2: duration2),
    );
  }

  /// Get a random duration between two duration values
  static Duration randomDuration({
    Duration duration1 = const Duration(seconds: 30),
    Duration duration2 = const Duration(seconds: 60),
  }) {
    int durationUSec;
    if (duration1.inMicroseconds < duration2.inMicroseconds) {
      durationUSec =
          duration1.inMicroseconds +
          _random.nextInt(duration2.inMicroseconds - duration1.inMicroseconds);
    } else {
      durationUSec =
          duration2.inMicroseconds +
          _random.nextInt(duration1.inMicroseconds - duration2.inMicroseconds);
    }
    return Duration(microseconds: durationUSec);
  }
}
