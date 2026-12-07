/// Legado-style reading time: no background timer, just the gap between two
/// reading events (a scroll stop, a chapter switch, leaving the reader).
///
/// The clock runs only while a chapter is on screen and the app is in the
/// foreground; the reader calls [start] and [stop] at those edges and [lap] at
/// every event to collect the time since the previous one.
class ReaderSessionClock {
  ReaderSessionClock({this._now = DateTime.now});

  final DateTime Function() _now;
  late DateTime _lapStart = _now();
  bool _running = false;

  /// Whether reading time is currently being counted.
  bool get running => _running;

  /// Starts (or restarts) counting from now.
  void start() {
    _lapStart = _now();
    _running = true;
  }

  /// Starts counting unless it already is. Returns whether it started.
  bool startIfStopped() {
    if (_running) return false;
    start();
    return true;
  }

  /// Stops counting. Time since the last [lap] is discarded, so callers lap
  /// first when that time should count.
  void stop() => _running = false;

  /// The time read since the previous lap, and starts the next one.
  ///
  /// Returns null while stopped. Laps shorter than a second come back as
  /// [Duration.zero]-like small values; the caller decides what is worth
  /// recording.
  Duration? lap() {
    if (!_running) return null;
    final now = _now();
    final elapsed = now.difference(_lapStart);
    _lapStart = now;
    return elapsed;
  }
}
