import 'dart:async';

import 'package:flutter/foundation.dart';

/// The reader's own short notice (「已加入书架」「设置保存失败」…).
///
/// Owns the message, its auto-hide timer and the "drop it without the fade"
/// flag the toast needs when the layout under it changes. Has no widget
/// imports, so the timing can be unit-tested headlessly.
class ReaderNoticeController extends ChangeNotifier {
  ReaderNoticeController({this.duration = const Duration(seconds: 2)});

  /// How long a notice stays up before it hides itself.
  final Duration duration;

  Timer? _timer;
  String? _message;
  bool _immediateDismiss = false;
  bool _disposed = false;

  /// The notice on screen, or null when there is none.
  String? get message => _message;

  /// True after [dismiss]: the toast must disappear without its exit motion.
  bool get immediateDismiss => _immediateDismiss;

  /// Shows [message], replacing any notice still up and restarting the timer.
  void show(String message) {
    if (_disposed) return;
    _timer?.cancel();
    _immediateDismiss = false;
    _message = message;
    notifyListeners();
    _timer = Timer(duration, () {
      if (_disposed) return;
      _message = null;
      notifyListeners();
    });
  }

  /// Drops the notice at once. Listeners hear about it only the first time, so
  /// repeated calls (every metrics change calls this) cost nothing.
  void dismiss() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = null;
    final changed = !_immediateDismiss;
    _immediateDismiss = true;
    _message = null;
    if (changed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
