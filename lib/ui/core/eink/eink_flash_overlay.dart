import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../services/eink_refresh.dart';

/// Root-level software full-refresh white flash overlay.
///
/// Mounted once above the app navigator so Novel Reader, Comic Reader, and
/// manual full-refresh triggers share a single software EPD refresh flash when
/// no hardware vendor EPD interface is available.
class EinkFlashOverlay extends StatefulWidget {
  const EinkFlashOverlay({
    super.key,
    required this.child,
    this.flashRequest,
    this.flashDuration = const Duration(milliseconds: 150),
  });

  final Widget child;

  /// Optional test seam; defaults to [EinkRefreshService.instance.flashRequest].
  final ValueListenable<int>? flashRequest;

  /// Duration of the full-screen white flash frame.
  final Duration flashDuration;

  @override
  State<EinkFlashOverlay> createState() => _EinkFlashOverlayState();
}

class _EinkFlashOverlayState extends State<EinkFlashOverlay> {
  bool _visible = false;
  Timer? _timer;

  ValueListenable<int> get _notifier =>
      widget.flashRequest ?? EinkRefreshService.instance.flashRequest;

  @override
  void initState() {
    super.initState();
    _notifier.addListener(_onFlashRequest);
  }

  @override
  void didUpdateWidget(covariant EinkFlashOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldNotifier =
        oldWidget.flashRequest ?? EinkRefreshService.instance.flashRequest;
    if (!identical(oldNotifier, _notifier)) {
      oldNotifier.removeListener(_onFlashRequest);
      _notifier.addListener(_onFlashRequest);
    }
  }

  @override
  void dispose() {
    _notifier.removeListener(_onFlashRequest);
    _timer?.cancel();
    super.dispose();
  }

  void _onFlashRequest() {
    if (!mounted) return;
    _timer?.cancel();
    if (!_visible) {
      setState(() => _visible = true);
    }
    _timer = Timer(widget.flashDuration, () {
      if (!mounted) return;
      setState(() => _visible = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.topLeft,
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (_visible)
          const Positioned.fill(
            key: ValueKey('eink-flash-overlay-scrim'),
            child: IgnorePointer(
              child: ColoredBox(color: Colors.white),
            ),
          ),
      ],
    );
  }
}
