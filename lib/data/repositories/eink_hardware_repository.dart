import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../services/eink_refresh.dart';
import '../../services/reader_device.dart';
import '../../services/volume_key.dart';

/// Hardware abstraction for E-Ink display refresh, physical volume-key page
/// turns, and Android reader device sessions (brightness, immersive mode,
/// keep-screen-on, battery/clock status).
abstract interface class EinkHardwareRepository {
  // --- EPD refresh ----------------------------------------------------------

  Future<bool> isHardwareRefreshSupported();

  Future<String> vendorName();

  Future<bool> refreshHardwareIfSupported();

  Future<void> requestFullRefresh();

  ValueListenable<int> get flashRequestListenable;

  // --- Physical volume-key page turn ----------------------------------------

  /// Broadcast stream of physical volume-key page-turn directions
  /// (`+1` next page, `-1` previous page).
  Stream<int> get volumeKeyDirections;

  /// Legacy callback seam for incremental migration of existing reader code.
  void setOnVolumeKey(void Function(int direction)? callback);

  Future<void> setVolumeKeyEnabled(bool enabled);

  // --- Reader device session ------------------------------------------------

  /// Creates an isolated [ReaderDevice] session for an open reader screen.
  ReaderDevice createDeviceSession();

  Future<void> keepScreenOn(bool on);
}

/// Default [EinkHardwareRepository] backed by [EinkRefreshService],
/// [VolumeKeyService], and [ReaderDevice].
class PlatformEinkHardwareRepository implements EinkHardwareRepository {
  PlatformEinkHardwareRepository({
    EinkRefreshService? refreshService,
    VolumeKeyService? volumeKeyService,
    ReaderDevice Function()? deviceFactory,
  }) : _refreshService = refreshService ?? EinkRefreshService.instance,
       _volumeKeyService = volumeKeyService ?? VolumeKeyService.instance,
       _deviceFactory = deviceFactory ?? ReaderDevice.new {
    _volumeController = StreamController<int>.broadcast(
      onListen: _attachVolumeStream,
      onCancel: _detachVolumeStream,
    );
  }

  final EinkRefreshService _refreshService;
  final VolumeKeyService _volumeKeyService;
  final ReaderDevice Function() _deviceFactory;
  late final StreamController<int> _volumeController;
  bool _streamAttached = false;
  ReaderDevice? _sharedDevice;

  void _attachVolumeStream() {
    if (_streamAttached) return;
    _streamAttached = true;
    _volumeKeyService.setOnVolumeKey(_handleVolumeDirection);
  }

  void _detachVolumeStream() {
    if (!_streamAttached) return;
    _streamAttached = false;
    _volumeKeyService.setOnVolumeKey(null);
  }

  void _handleVolumeDirection(int direction) {
    if (!_volumeController.isClosed) {
      _volumeController.add(direction);
    }
  }

  @override
  Future<bool> isHardwareRefreshSupported() =>
      _refreshService.isHardwareSupported();

  @override
  Future<String> vendorName() => _refreshService.vendorName();

  @override
  Future<bool> refreshHardwareIfSupported() =>
      _refreshService.refreshIfSupported();

  @override
  Future<void> requestFullRefresh() => _refreshService.requestRefresh();

  @override
  ValueListenable<int> get flashRequestListenable =>
      _refreshService.flashRequest;

  @override
  Stream<int> get volumeKeyDirections => _volumeController.stream;

  @override
  void setOnVolumeKey(void Function(int direction)? callback) {
    _streamAttached = false;
    _volumeKeyService.setOnVolumeKey(callback);
  }

  @override
  Future<void> setVolumeKeyEnabled(bool enabled) =>
      _volumeKeyService.setEnabled(enabled);

  @override
  ReaderDevice createDeviceSession() => _deviceFactory();

  @override
  Future<void> keepScreenOn(bool on) {
    _sharedDevice ??= _deviceFactory();
    return _sharedDevice!.keepScreenOn(on);
  }

  /// Releases the internal stream controller when the provider container is
  /// disposed.
  void dispose() {
    if (_streamAttached) {
      _detachVolumeStream();
    }
    if (!_volumeController.isClosed) {
      unawaited(_volumeController.close());
    }
  }
}
