import 'dart:async';

import 'package:flutter/foundation.dart';

/// 自动翻页的节拍器：按固定间隔回调一次，直到被停止。
///
/// What a tick does (turn the page, cross a chapter, stop at the last page) is
/// the reader's business and stays there; this only owns the timer and whether
/// the reader chrome was left up when the run started.
class ReaderAutoTurnController {
  Timer? _timer;
  bool _keepsControls = false;

  /// Whether a run is in progress.
  bool get active => _timer != null;

  /// Whether the run was started with the reader controls left visible, in
  /// which case showing the controls must not stop it.
  bool get keepsControls => _keepsControls;

  /// Starts ticking every [interval]. A run already in progress is replaced.
  void start({
    required Duration interval,
    required VoidCallback onTick,
    bool keepControls = false,
  }) {
    _timer?.cancel();
    _keepsControls = keepControls;
    _timer = Timer.periodic(interval, (_) => onTick());
  }

  /// Stops the run. Safe to call when nothing is running.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _keepsControls = false;
  }

  void dispose() => stop();
}
