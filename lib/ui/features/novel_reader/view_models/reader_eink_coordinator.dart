import 'dart:async';

import '../../../../data/repositories/eink_hardware_repository.dart';

/// Coordinates E-Ink display refresh scheduling and physical page-turn key
/// handling for novel and comic readers.
///
/// Pure logic layer with zero widget/UI imports so refresh cadence, chapter
/// switching, modal ghosting cleanup, and hardware key routing can be tested
/// headlessly with a fake [EinkHardwareRepository].
class ReaderEinkCoordinator {
  /// Default number of page turns between periodic full refreshes.
  static const int defaultRefreshInterval = 10;

  /// Default number of viewport lengths scrolled before triggering a full
  /// refresh in continuous-scroll mode.
  static const int defaultScrollViewportRefreshThreshold = 3;

  ReaderEinkCoordinator({
    required EinkHardwareRepository hardwareRepository,
    int Function()? refreshInterval,
    bool Function()? isEinkEnabled,
    this.scrollViewportRefreshThreshold =
        defaultScrollViewportRefreshThreshold,
    String? initialChapterId,
  }) : _hardware = hardwareRepository,
       _refreshInterval = refreshInterval ?? _defaultInterval,
       _isEinkEnabled = isEinkEnabled ?? _alwaysEnabled,
       _lastChapterId = initialChapterId;

  static int _defaultInterval() => defaultRefreshInterval;
  static bool _alwaysEnabled() => true;

  final EinkHardwareRepository _hardware;
  final int Function() _refreshInterval;
  final bool Function() _isEinkEnabled;

  /// Number of scrolled viewports required to trigger a full refresh.
  final int scrollViewportRefreshThreshold;

  int _pageTurnCount = 0;
  double _scrollViewportCount = 0;
  double _lastScrollOffset = 0;
  String? _lastChapterId;

  bool _physicalKeyTurnEnabled = false;
  void Function(int direction)? _onPhysicalKeyTurn;
  // Cancelled through a local alias after the field is cleared (see
  // `_syncVolumeKeys` / `dispose`), which the lint cannot follow.
  // ignore: cancel_subscriptions
  StreamSubscription<int>? _volumeKeySubscription;
  bool _disposed = false;

  /// Current accumulated page turns since the last full refresh.
  int get pageTurnCount => _pageTurnCount;

  /// Current accumulated scrolled viewports since the last full refresh.
  double get scrollViewportCount => _scrollViewportCount;

  /// Last chapter id observed by [onChapterChanged] or seeded at construction.
  String? get lastChapterId => _lastChapterId;

  /// Whether physical page-turn key interception is currently active.
  bool get physicalKeyTurnEnabled => _physicalKeyTurnEnabled;

  /// Resets the periodic page-turn counter (for example after the user edits
  /// `einkRefreshInterval`).
  void resetPageTurnCounter() {
    _pageTurnCount = 0;
  }

  /// Resets continuous-scroll tracking state.
  void resetScrollTracking() {
    _scrollViewportCount = 0;
    _lastScrollOffset = 0;
  }

  /// Records a single discrete page turn.
  ///
  /// Triggers [EinkHardwareRepository.requestFullRefresh] every
  /// `einkRefreshInterval` turns when E-Ink mode is active and interval > 0.
  /// Returns `true` if a full refresh was triggered.
  bool recordPageTurn() {
    if (_disposed || !_isEinkEnabled()) return false;
    final interval = _refreshInterval();
    if (interval <= 0) return false;
    _pageTurnCount++;
    if (_pageTurnCount >= interval) {
      _pageTurnCount = 0;
      unawaited(_hardware.requestFullRefresh());
      return true;
    }
    return false;
  }

  /// Records a scroll viewport jump (defaults to 1 viewport).
  ///
  /// Triggers [EinkHardwareRepository.requestFullRefresh] once accumulated
  /// scroll reaches [scrollViewportRefreshThreshold] viewports (default 3).
  /// Returns `true` if a full refresh was triggered.
  bool recordScrollViewportJump({double viewports = 1.0}) {
    if (_disposed || !_isEinkEnabled()) return false;
    if (scrollViewportRefreshThreshold <= 0 ||
        !viewports.isFinite ||
        viewports <= 0) {
      return false;
    }
    _scrollViewportCount += viewports;
    if (_scrollViewportCount >= scrollViewportRefreshThreshold) {
      _scrollViewportCount = 0;
      unawaited(_hardware.requestFullRefresh());
      return true;
    }
    return false;
  }

  /// Convenience helper for scroll listeners reporting absolute scroll offsets.
  ///
  /// Converts offset deltas into viewport fractions and forwards to
  /// [recordScrollViewportJump].
  bool recordScrollOffset({
    required double offset,
    required double viewportDimension,
  }) {
    if (_disposed || !_isEinkEnabled()) return false;
    final delta = (offset - _lastScrollOffset).abs();
    _lastScrollOffset = offset;
    if (!viewportDimension.isFinite || viewportDimension <= 0) return false;
    return recordScrollViewportJump(viewports: delta / viewportDimension);
  }

  /// Notifies the coordinator that the reader switched chapters.
  ///
  /// When [chapterId] is provided and matches [lastChapterId] (including the
  /// initial chapter seeded via `initialChapterId`), no refresh is triggered.
  /// Otherwise triggers a full refresh and resets periodic page/scroll
  /// counters. Returns `true` if a full refresh was triggered.
  bool onChapterChanged([String? chapterId]) {
    if (_disposed) return false;
    if (chapterId != null) {
      if (_lastChapterId == chapterId) return false;
      _lastChapterId = chapterId;
    }
    if (!_isEinkEnabled()) return false;
    _pageTurnCount = 0;
    _scrollViewportCount = 0;
    _lastScrollOffset = 0;
    unawaited(_hardware.requestFullRefresh());
    return true;
  }

  /// Triggers a hardware-only EPD refresh after a modal sheet or dialog closes
  /// to clear overlay ghosting without firing the software white-flash overlay
  /// (which would blank unchanged page content).
  Future<bool> onModalClosed() async {
    if (_disposed || !_isEinkEnabled()) return false;
    return _hardware.refreshHardwareIfSupported();
  }

  /// Triggers an explicit user-requested full screen refresh and resets
  /// periodic refresh counters.
  Future<void> triggerManualRefresh() {
    if (_disposed) return Future<void>.value();
    _pageTurnCount = 0;
    _scrollViewportCount = 0;
    return _hardware.requestFullRefresh();
  }

  /// Enables or disables physical page-turn key interception
  /// (`KEYCODE_VOLUME_DOWN/UP`, `KEYCODE_PAGE_DOWN/UP`,
  /// `KEYCODE_DPAD_RIGHT/LEFT`) and registers [onTurn] to receive turn
  /// directions (`+1` next, `-1` previous).
  Future<void> setPhysicalKeyTurnEnabled(
    bool enabled, [
    void Function(int direction)? onTurn,
  ]) {
    if (_disposed) return Future<void>.value();
    if (onTurn != null || !enabled) {
      _onPhysicalKeyTurn = enabled ? onTurn : null;
    }
    final active = enabled && _onPhysicalKeyTurn != null;
    _physicalKeyTurnEnabled = active;
    if (active) {
      _volumeKeySubscription ??= _hardware.volumeKeyDirections.listen(
        _handlePhysicalKey,
      );
    } else {
      final sub = _volumeKeySubscription;
      _volumeKeySubscription = null;
      if (sub != null) {
        unawaited(sub.cancel());
      }
    }
    return _hardware.setVolumeKeyEnabled(active);
  }

  void _handlePhysicalKey(int direction) {
    if (_disposed || !_physicalKeyTurnEnabled || direction == 0) return;
    _onPhysicalKeyTurn?.call(direction);
  }

  /// Releases physical key subscriptions and disables native interception.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _physicalKeyTurnEnabled = false;
    _onPhysicalKeyTurn = null;
    final sub = _volumeKeySubscription;
    _volumeKeySubscription = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    unawaited(_hardware.setVolumeKeyEnabled(false));
  }
}
