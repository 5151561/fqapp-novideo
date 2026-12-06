import 'package:flutter/foundation.dart';

import '../../../../services/reader_device.dart';

/// Immutable UI state snapshot for reader chrome, status bar telemetry, and
/// immersive/panel coordination.
@immutable
class ReaderChromeState {
  const ReaderChromeState({
    this.controlsVisible = false,
    required this.deviceStatus,
    this.immersiveEnabled = false,
    this.readerPanelOpen = false,
    this.ideasSheetOpen = false,
  });

  /// Whether top/bottom reader toolbars are currently shown.
  final bool controlsVisible;

  /// Latest device status snapshot (clock, battery, charging, system
  /// brightness).
  final ReaderDeviceStatus deviceStatus;

  /// Whether system bars should be in reader immersive mode.
  final bool immersiveEnabled;

  /// Whether one of the reader's own modal panels (directory, appearance,
  /// search, bookmarks, cache, more) is currently open.
  final bool readerPanelOpen;

  /// Whether the paragraph-ideas bottom sheet is currently open.
  final bool ideasSheetOpen;

  /// Whether any reader-owned modal panel or sheet is open.
  bool get hasOpenPanel => readerPanelOpen || ideasSheetOpen;

  ReaderChromeState copyWith({
    bool? controlsVisible,
    ReaderDeviceStatus? deviceStatus,
    bool? immersiveEnabled,
    bool? readerPanelOpen,
    bool? ideasSheetOpen,
  }) => ReaderChromeState(
    controlsVisible: controlsVisible ?? this.controlsVisible,
    deviceStatus: deviceStatus ?? this.deviceStatus,
    immersiveEnabled: immersiveEnabled ?? this.immersiveEnabled,
    readerPanelOpen: readerPanelOpen ?? this.readerPanelOpen,
    ideasSheetOpen: ideasSheetOpen ?? this.ideasSheetOpen,
  );
}

/// Manages reader chrome visibility, E-Ink-friendly status bar deduplication,
/// and active reader panel / immersive bar coordination.
///
/// Contains zero widget/UI imports so it can be unit-tested headlessly.
class ReaderChromeViewModel extends ChangeNotifier {
  ReaderChromeViewModel({
    bool initialControlsVisible = false,
    ReaderDeviceStatus? initialDeviceStatus,
    bool? initialImmersiveEnabled,
    bool appActive = true,
    bool routeCurrent = false,
    bool hasChapters = true,
  }) : _appActive = appActive,
       _routeCurrent = routeCurrent,
       _hasChapters = hasChapters,
       _state = ReaderChromeState(
         controlsVisible: initialControlsVisible,
         deviceStatus: initialDeviceStatus ?? ReaderDeviceStatus(time: DateTime.now()),
         immersiveEnabled:
             initialImmersiveEnabled ??
             (appActive && routeCurrent && hasChapters),
       );

  bool _appActive;
  bool _routeCurrent;
  bool _hasChapters;
  ReaderChromeState _state;

  ReaderChromeState get state => _state;

  bool get controlsVisible => _state.controlsVisible;

  ReaderDeviceStatus get deviceStatus => _state.deviceStatus;

  bool get immersiveEnabled => _state.immersiveEnabled;

  bool get readerPanelOpen => _state.readerPanelOpen;

  bool get ideasSheetOpen => _state.ideasSheetOpen;

  bool get hasOpenPanel => _state.hasOpenPanel;

  /// Sets toolbar visibility. Returns `true` and notifies listeners only when
  /// the value actually changes.
  bool setControlsVisible(bool visible) {
    if (_state.controlsVisible == visible) return false;
    _state = _state.copyWith(controlsVisible: visible);
    notifyListeners();
    return true;
  }

  /// Toggles toolbar visibility and returns the new visibility state.
  bool toggleControls() {
    final next = !_state.controlsVisible;
    setControlsVisible(next);
    return next;
  }

  bool showControls() => setControlsVisible(true);

  bool hideControls() => setControlsVisible(false);

  /// Updates the cached [ReaderDeviceStatus].
  ///
  /// Always stores [next] (so non-visual fields such as `systemBrightness` stay
  /// fresh), but only notifies listeners when [ReaderDeviceStatus.hasVisibleChangeFrom]
  /// reports a visible status-bar difference (battery, charging, hour, or
  /// minute) or when [forceNotify] is `true`. This prevents redundant Android
  /// battery broadcasts within the same minute from causing E-Ink repaints.
  ///
  /// Returns `true` if listeners were notified.
  bool updateDeviceStatus(
    ReaderDeviceStatus next, {
    bool forceNotify = false,
  }) {
    final visibleChange = _state.deviceStatus.hasVisibleChangeFrom(next);
    _state = _state.copyWith(deviceStatus: next);
    if (visibleChange || forceNotify) {
      notifyListeners();
      return true;
    }
    return false;
  }

  /// Tracks whether a reader-owned modal panel is open and updates
  /// [immersiveEnabled].
  void setReaderPanelOpen(bool open) {
    final nextImmersive = _computeImmersive(
      readerPanelOpen: open,
      ideasSheetOpen: _state.ideasSheetOpen,
    );
    if (_state.readerPanelOpen == open &&
        _state.immersiveEnabled == nextImmersive) {
      return;
    }
    _state = _state.copyWith(
      readerPanelOpen: open,
      immersiveEnabled: nextImmersive,
    );
    notifyListeners();
  }

  /// Tracks whether the paragraph-ideas sheet is open and updates
  /// [immersiveEnabled].
  void setIdeasSheetOpen(bool open) {
    final nextImmersive = _computeImmersive(
      readerPanelOpen: _state.readerPanelOpen,
      ideasSheetOpen: open,
    );
    if (_state.ideasSheetOpen == open &&
        _state.immersiveEnabled == nextImmersive) {
      return;
    }
    _state = _state.copyWith(
      ideasSheetOpen: open,
      immersiveEnabled: nextImmersive,
    );
    notifyListeners();
  }

  /// Releases both reader-panel and ideas-sheet holds (called once the reader
  /// route regains current status after a modal closes).
  void releaseOpenPanels() {
    final nextImmersive = _computeImmersive(
      readerPanelOpen: false,
      ideasSheetOpen: false,
    );
    if (!_state.readerPanelOpen &&
        !_state.ideasSheetOpen &&
        _state.immersiveEnabled == nextImmersive) {
      return;
    }
    _state = _state.copyWith(
      readerPanelOpen: false,
      ideasSheetOpen: false,
      immersiveEnabled: nextImmersive,
    );
    notifyListeners();
  }

  /// Updates lifecycle/route inputs that drive [immersiveEnabled].
  void updateSessionContext({
    bool? appActive,
    bool? routeCurrent,
    bool? hasChapters,
  }) {
    if (appActive != null) _appActive = appActive;
    if (routeCurrent != null) _routeCurrent = routeCurrent;
    if (hasChapters != null) _hasChapters = hasChapters;
    final nextImmersive = _computeImmersive(
      readerPanelOpen: _state.readerPanelOpen,
      ideasSheetOpen: _state.ideasSheetOpen,
    );
    if (_state.immersiveEnabled == nextImmersive) return;
    _state = _state.copyWith(immersiveEnabled: nextImmersive);
    notifyListeners();
  }

  /// Explicitly overrides [immersiveEnabled].
  bool setImmersiveEnabled(bool enabled) {
    if (_state.immersiveEnabled == enabled) return false;
    _state = _state.copyWith(immersiveEnabled: enabled);
    notifyListeners();
    return true;
  }

  bool _computeImmersive({
    required bool readerPanelOpen,
    required bool ideasSheetOpen,
  }) =>
      _appActive &&
      (_routeCurrent || ideasSheetOpen || readerPanelOpen) &&
      _hasChapters;
}
