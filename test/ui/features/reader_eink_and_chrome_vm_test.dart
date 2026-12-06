import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/data/repositories/eink_hardware_repository.dart';
import 'package:fqapp/services/reader_device.dart';
import 'package:fqapp/ui/features/novel_reader/view_models/reader_chrome_view_model.dart';
import 'package:fqapp/ui/features/novel_reader/view_models/reader_eink_coordinator.dart';

void main() {
  group('ReaderEinkCoordinator', () {
    late _FakeEinkHardwareRepository hardware;

    setUp(() {
      hardware = _FakeEinkHardwareRepository();
    });

    tearDown(() {
      hardware.close();
    });

    test('triggers full refresh every N page turns and resets counter', () {
      var interval = 3;
      final coordinator = ReaderEinkCoordinator(
        hardwareRepository: hardware,
        refreshInterval: () => interval,
      );
      addTearDown(coordinator.dispose);

      expect(coordinator.recordPageTurn(), isFalse);
      expect(coordinator.pageTurnCount, 1);
      expect(coordinator.recordPageTurn(), isFalse);
      expect(coordinator.pageTurnCount, 2);
      expect(hardware.fullRefreshCalls, 0);

      expect(coordinator.recordPageTurn(), isTrue);
      expect(coordinator.pageTurnCount, 0);
      expect(hardware.fullRefreshCalls, 1);

      // Next cycle respects updated interval after reset.
      interval = 2;
      coordinator.resetPageTurnCounter();
      expect(coordinator.recordPageTurn(), isFalse);
      expect(coordinator.recordPageTurn(), isTrue);
      expect(hardware.fullRefreshCalls, 2);
    });

    test('interval 0 disables periodic page-turn refresh', () {
      final coordinator = ReaderEinkCoordinator(
        hardwareRepository: hardware,
        refreshInterval: () => 0,
      );
      addTearDown(coordinator.dispose);

      for (var i = 0; i < 20; i++) {
        expect(coordinator.recordPageTurn(), isFalse);
      }
      expect(coordinator.pageTurnCount, 0);
      expect(hardware.fullRefreshCalls, 0);
    });

    test('triggers full refresh every 3 scroll viewports', () {
      final coordinator = ReaderEinkCoordinator(hardwareRepository: hardware);
      addTearDown(coordinator.dispose);

      expect(coordinator.recordScrollViewportJump(), isFalse);
      expect(coordinator.recordScrollViewportJump(), isFalse);
      expect(hardware.fullRefreshCalls, 0);

      expect(coordinator.recordScrollViewportJump(), isTrue);
      expect(hardware.fullRefreshCalls, 1);
      expect(coordinator.scrollViewportCount, 0);

      // Fractional scroll offsets accumulate to 3 viewports as well.
      expect(
        coordinator.recordScrollOffset(offset: 1000, viewportDimension: 500),
        isFalse,
      ); // 2.0 viewports
      expect(
        coordinator.recordScrollOffset(offset: 1500, viewportDimension: 500),
        isTrue,
      ); // +1.0 = 3.0 viewports
      expect(hardware.fullRefreshCalls, 2);
    });

    test('chapter switch triggers full refresh and skips initial chapter', () {
      final coordinator = ReaderEinkCoordinator(
        hardwareRepository: hardware,
        refreshInterval: () => 5,
        initialChapterId: 'ch-1',
      );
      addTearDown(coordinator.dispose);

      // Initial chapter load does not flash.
      expect(coordinator.onChapterChanged('ch-1'), isFalse);
      expect(hardware.fullRefreshCalls, 0);

      // Accumulate some turns, then switch chapter.
      coordinator.recordPageTurn();
      coordinator.recordPageTurn();
      expect(coordinator.pageTurnCount, 2);

      expect(coordinator.onChapterChanged('ch-2'), isTrue);
      expect(hardware.fullRefreshCalls, 1);
      expect(coordinator.pageTurnCount, 0);
      expect(coordinator.lastChapterId, 'ch-2');

      // Re-reporting the same chapter does not flash again.
      expect(coordinator.onChapterChanged('ch-2'), isFalse);
      expect(hardware.fullRefreshCalls, 1);

      // Unkeyed chapter switch triggers directly.
      expect(coordinator.onChapterChanged(), isTrue);
      expect(hardware.fullRefreshCalls, 2);
    });

    test('modal close invokes hardware-only refresh without software flash', () async {
      hardware.hardwareRefreshResult = true;
      final coordinator = ReaderEinkCoordinator(hardwareRepository: hardware);
      addTearDown(coordinator.dispose);

      final refreshed = await coordinator.onModalClosed();
      expect(refreshed, isTrue);
      expect(hardware.hardwareOnlyRefreshCalls, 1);
      expect(hardware.fullRefreshCalls, 0);
    });

    test('manual refresh triggers full refresh and resets counters', () async {
      final coordinator = ReaderEinkCoordinator(
        hardwareRepository: hardware,
        refreshInterval: () => 5,
      );
      addTearDown(coordinator.dispose);

      coordinator.recordPageTurn();
      coordinator.recordScrollViewportJump();
      expect(coordinator.pageTurnCount, 1);
      expect(coordinator.scrollViewportCount, 1);

      await coordinator.triggerManualRefresh();
      expect(hardware.fullRefreshCalls, 1);
      expect(coordinator.pageTurnCount, 0);
      expect(coordinator.scrollViewportCount, 0);
    });

    test('suppresses automatic refreshes when e-ink mode is disabled', () async {
      var eink = false;
      final coordinator = ReaderEinkCoordinator(
        hardwareRepository: hardware,
        refreshInterval: () => 1,
        isEinkEnabled: () => eink,
      );
      addTearDown(coordinator.dispose);

      expect(coordinator.recordPageTurn(), isFalse);
      expect(coordinator.recordScrollViewportJump(viewports: 4), isFalse);
      expect(coordinator.onChapterChanged('ch-2'), isFalse);
      expect(await coordinator.onModalClosed(), isFalse);
      expect(hardware.fullRefreshCalls, 0);
      expect(hardware.hardwareOnlyRefreshCalls, 0);

      // Enabling e-ink re-activates refreshes.
      eink = true;
      expect(coordinator.recordPageTurn(), isTrue);
      expect(hardware.fullRefreshCalls, 1);
    });

    test('routes physical key events only while enabled and cleans up on dispose', () async {
      final coordinator = ReaderEinkCoordinator(hardwareRepository: hardware);
      final turns = <int>[];

      // Before enabling, key events are ignored.
      hardware.emitVolumeKey(1);
      await Future<void>.delayed(Duration.zero);
      expect(turns, isEmpty);

      await coordinator.setPhysicalKeyTurnEnabled(true, turns.add);
      expect(coordinator.physicalKeyTurnEnabled, isTrue);
      expect(hardware.volumeKeyEnabledHistory, [true]);

      hardware.emitVolumeKey(1);
      hardware.emitVolumeKey(-1);
      hardware.emitVolumeKey(0); // Zero direction is ignored.
      await Future<void>.delayed(Duration.zero);
      expect(turns, [1, -1]);

      await coordinator.setPhysicalKeyTurnEnabled(false);
      expect(coordinator.physicalKeyTurnEnabled, isFalse);
      expect(hardware.volumeKeyEnabledHistory, [true, false]);

      hardware.emitVolumeKey(1);
      await Future<void>.delayed(Duration.zero);
      expect(turns, [1, -1]);

      // Re-enable and verify dispose tears down interception.
      await coordinator.setPhysicalKeyTurnEnabled(true, turns.add);
      coordinator.dispose();
      hardware.emitVolumeKey(1);
      await Future<void>.delayed(Duration.zero);
      expect(turns, [1, -1]);
      expect(hardware.volumeKeyEnabledHistory.last, isFalse);
    });
  });

  group('ReaderChromeViewModel', () {
    test('manages toolbar visibility toggles without duplicate notifications', () {
      final vm = ReaderChromeViewModel(
        initialDeviceStatus: ReaderDeviceStatus(
          time: DateTime(2026, 12, 7, 10, 15, 0),
          battery: 80,
        ),
      );
      addTearDown(vm.dispose);

      var notifications = 0;
      vm.addListener(() => notifications++);

      expect(vm.controlsVisible, isFalse);
      expect(vm.hideControls(), isFalse);
      expect(notifications, 0);

      expect(vm.showControls(), isTrue);
      expect(vm.controlsVisible, isTrue);
      expect(notifications, 1);

      // Idempotent set does not notify.
      expect(vm.setControlsVisible(true), isFalse);
      expect(notifications, 1);

      expect(vm.toggleControls(), isFalse);
      expect(vm.controlsVisible, isFalse);
      expect(notifications, 2);

      expect(vm.toggleControls(), isTrue);
      expect(vm.controlsVisible, isTrue);
      expect(notifications, 3);
    });

    test('deduplicates device status broadcasts without visible changes', () {
      final initial = ReaderDeviceStatus(
        time: DateTime(2026, 12, 7, 10, 15, 0),
        battery: 80,
        charging: false,
        systemBrightness: 0.4,
      );
      final vm = ReaderChromeViewModel(initialDeviceStatus: initial);
      addTearDown(vm.dispose);

      var notifications = 0;
      vm.addListener(() => notifications++);

      // Same minute, same battery, same charging — only seconds & brightness differ.
      final silentUpdate = ReaderDeviceStatus(
        time: DateTime(2026, 12, 7, 10, 15, 42),
        battery: 80,
        charging: false,
        systemBrightness: 0.75,
      );
      expect(vm.updateDeviceStatus(silentUpdate), isFalse);
      expect(notifications, 0);
      // Latest non-visual snapshot is still retained.
      expect(vm.deviceStatus.systemBrightness, 0.75);

      // Minute ticks -> visible change -> notifies.
      final minuteTick = ReaderDeviceStatus(
        time: DateTime(2026, 12, 7, 10, 16, 0),
        battery: 80,
        charging: false,
        systemBrightness: 0.75,
      );
      expect(vm.updateDeviceStatus(minuteTick), isTrue);
      expect(notifications, 1);
      expect(vm.deviceStatus.time.minute, 16);

      // Battery changes -> visible change -> notifies.
      final batteryDrop = ReaderDeviceStatus(
        time: DateTime(2026, 12, 7, 10, 16, 10),
        battery: 79,
        charging: false,
      );
      expect(vm.updateDeviceStatus(batteryDrop), isTrue);
      expect(notifications, 2);

      // Charging state changes -> visible change -> notifies.
      final pluggedIn = ReaderDeviceStatus(
        time: DateTime(2026, 12, 7, 10, 16, 20),
        battery: 79,
        charging: true,
      );
      expect(vm.updateDeviceStatus(pluggedIn), isTrue);
      expect(notifications, 3);
    });

    test('coordinates open panels with immersive mode state', () {
      final vm = ReaderChromeViewModel(
        appActive: true,
        routeCurrent: true,
        hasChapters: true,
      );
      addTearDown(vm.dispose);

      expect(vm.immersiveEnabled, isTrue);
      expect(vm.hasOpenPanel, isFalse);

      // Opening a reader panel keeps immersive active even when the modal route
      // causes routeCurrent to flip false.
      vm.setReaderPanelOpen(true);
      vm.updateSessionContext(routeCurrent: false);
      expect(vm.hasOpenPanel, isTrue);
      expect(vm.immersiveEnabled, isTrue);

      // Releasing panels while route is not current drops immersive.
      vm.releaseOpenPanels();
      expect(vm.hasOpenPanel, isFalse);
      expect(vm.immersiveEnabled, isFalse);

      // Ideas sheet holds immersive independently, and app backgrounding drops it.
      vm.setIdeasSheetOpen(true);
      expect(vm.immersiveEnabled, isTrue);

      vm.updateSessionContext(appActive: false);
      expect(vm.immersiveEnabled, isFalse);

      vm.updateSessionContext(appActive: true, routeCurrent: true);
      vm.releaseOpenPanels();
      expect(vm.immersiveEnabled, isTrue);
    });
  });
}

class _FakeEinkHardwareRepository implements EinkHardwareRepository {
  final ValueNotifier<int> _flash = ValueNotifier<int>(0);
  final StreamController<int> _volumeController =
      StreamController<int>.broadcast();

  int fullRefreshCalls = 0;
  int hardwareOnlyRefreshCalls = 0;
  bool hardwareRefreshResult = true;
  final List<bool> volumeKeyEnabledHistory = <bool>[];

  void emitVolumeKey(int direction) {
    if (!_volumeController.isClosed) {
      _volumeController.add(direction);
    }
  }

  void close() {
    _flash.dispose();
    if (!_volumeController.isClosed) {
      unawaited(_volumeController.close());
    }
  }

  @override
  Future<bool> isHardwareRefreshSupported() async => hardwareRefreshResult;

  @override
  Future<String> vendorName() async => 'fake';

  @override
  Future<bool> refreshHardwareIfSupported() async {
    hardwareOnlyRefreshCalls++;
    return hardwareRefreshResult;
  }

  @override
  Future<void> requestFullRefresh() async {
    fullRefreshCalls++;
    _flash.value++;
  }

  @override
  ValueListenable<int> get flashRequestListenable => _flash;

  @override
  Stream<int> get volumeKeyDirections => _volumeController.stream;

  @override
  void setOnVolumeKey(void Function(int direction)? callback) {}

  @override
  Future<void> setVolumeKeyEnabled(bool enabled) async {
    volumeKeyEnabledHistory.add(enabled);
  }

  @override
  ReaderDevice createDeviceSession() => ReaderDevice();

  @override
  Future<void> keepScreenOn(bool on) async {}
}
