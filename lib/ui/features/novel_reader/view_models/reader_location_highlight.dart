import 'dart:async';

import 'package:flutter/foundation.dart';

/// A short-lived mark on the text a jump landed on (search hit, bookmark).
///
/// [T] is the reader's selection range type; this file stays free of widget
/// imports. The mark clears itself after [duration] and reports that through
/// [onExpired] so the page can repaint.
class ReaderLocationHighlight<T extends Object> {
  ReaderLocationHighlight({
    this.duration = const Duration(seconds: 3),
    this.onExpired,
  });

  final Duration duration;

  /// Called when the mark times out (not when [clear] removes it).
  final VoidCallback? onExpired;

  Timer? _timer;
  T? _range;

  /// The marked range, or null.
  T? get range => _range;

  /// Marks [range] and (re)starts the timeout. A null range only cancels the
  /// previous mark.
  void show(T? range) {
    _timer?.cancel();
    _timer = null;
    _range = range;
    _timer = Timer(duration, () {
      _timer = null;
      if (_range == null) return;
      _range = null;
      onExpired?.call();
    });
  }

  /// Removes the mark now. Returns whether there was one to remove.
  bool clear() {
    _timer?.cancel();
    _timer = null;
    final had = _range != null;
    _range = null;
    return had;
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
