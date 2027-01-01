/// Monotonically increasing request identifiers used to correlate frontend
/// operations, errors and forwarded logs with Rust logs.
abstract final class RequestId {
  static int _counter = 0;

  /// Generate a new unique request id such as `req-172...-3`.
  static String next([String prefix = 'req']) {
    _counter += 1;
    return '$prefix-${DateTime.now().microsecondsSinceEpoch}-$_counter';
  }
}
