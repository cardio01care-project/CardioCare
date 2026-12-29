class OfflineGrantLifetime {
  OfflineGrantLifetime({
    required this.expiresAt,
    DateTime Function()? clock,
    Duration Function()? elapsed,
  })  : _clock = clock ?? DateTime.now,
        _elapsed = elapsed ?? _stopwatchReader() {
    _startWall = _clock().toUtc();
    _startElapsed = _elapsed();
    _lastWall = _startWall;
  }

  final DateTime expiresAt;
  final DateTime Function() _clock;
  final Duration Function() _elapsed;

  late final DateTime _startWall;
  late final Duration _startElapsed;
  late DateTime _lastWall;

  bool _invalidated = false;

  static const _tolerance = Duration(seconds: 2);

  static Duration Function() _stopwatchReader() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  bool get isExpired {
    if (_invalidated) return true;

    final now = _clock().toUtc();
    final passed = _elapsed() - _startElapsed;
    final estimated = _startWall.add(passed);

    final rollback = now.isBefore(_lastWall.subtract(_tolerance)) ||
        now.isBefore(estimated.subtract(_tolerance));

    if (passed.isNegative ||
        rollback ||
        !now.isBefore(expiresAt) ||
        !estimated.isBefore(expiresAt)) {
      _invalidated = true;
      return true;
    }

    if (now.isAfter(_lastWall)) {
      _lastWall = now;
    }

    return false;
  }
}
