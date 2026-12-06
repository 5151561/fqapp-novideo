part of '../reader_page.dart';

/// 自动翻页：按偏好里的秒数定时翻到下一页，可跨章，读到最后一页自动停止。
extension _ReaderPageAutoTurn on _ReaderPageState {
  void _toggleAutoTurn({bool keepControls = false}) {
    if (_autoTurnTimer != null) {
      _stopAutoTurn();
      return;
    }
    _autoTurnKeepsControls = keepControls;
    if (!keepControls) _setControlsVisible(false);
    _autoTurnTimer = Timer.periodic(
      Duration(seconds: _preferences.autoTurnSeconds),
      (_) => _autoTurnStep(),
    );
    if (mounted) _setState(() {});
  }

  void _stopAutoTurn() {
    _autoTurnTimer?.cancel();
    _autoTurnTimer = null;
    _autoTurnKeepsControls = false;
    if (mounted) _setState(() {});
  }

  void _autoTurnStep() {
    if (!mounted) return _stopAutoTurn();
    if (_controlsVisible) return;
    if (_loading || !_progressReady || _changingChapter) return;
    if (_index == widget.chapters.length - 1) {
      final atEnd = _paged
          ? _pagedKey.currentState?.isAtEndPage == true
          : _scrollController.hasClients &&
                _scrollController.position.pixels >=
                    _scrollController.position.maxScrollExtent - 2;
      if (atEnd) return _stopAutoTurn();
    }
    // Share the manual page-turn path so scrolling also crosses chapters.
    unawaited(_turnPage(1));
  }
}
