part of '../reader_page.dart';

/// Reader scaffold: desktop chrome, surface, toolbar and error view.
extension _ReaderPageBuild on _ReaderPageState {
  void _onCustomBackgroundImageError() {
    if (!mounted || !_preferences.useCustomImage) return;
    _preferencesDirty = true;
    _setState(() {
      _preferences = _preferences.copyWith(
        useCustomImage: false,
        clearCustomImagePath: true,
        clearCustomBackground: true,
      );
    });
    unawaited(_savePreferences());
  }

  Widget _buildReader(BuildContext context) {
    if (!TabletLayout.activeOf(context)) return _buildReaderSurface(context);
    final viewport = MediaQuery.sizeOf(context);
    final spread =
        _paged && _displayPreferences.columnMode.resolveColumns(viewport) > 1;
    return ColoredBox(
      color: _effectiveBackgroundColor,
      child: TabletLayout.centered(
        context,
        maxWidth: spread ? 1360 : 760,
        child: _buildReaderSurface(context),
      ),
    );
  }

  Widget _buildReaderSurface(BuildContext context) {
    final preset = _effectivePreset;
    final windowPadding = MediaQuery.paddingOf(context);
    final overlayStyle = preset.isDark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;
    final surface = PopScope<Object?>(
      canPop: !_controlsVisible,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _controlsVisible) _toggleControls();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle.copyWith(
          statusBarColor: _effectiveBackgroundColor,
          systemNavigationBarColor: _effectiveBackgroundColor,
        ),
        child: Theme(
          data: preset.theme(Theme.of(context)),
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: _effectiveBackgroundColor,
            body: Stack(
              fit: StackFit.expand,
              children: [
                if (_displayPreferences.useCustomImage &&
                    _preferences.customImagePath.isNotEmpty)
                  Positioned.fill(
                    child: ReaderCustomBackground(
                      path: _preferences.customImagePath,
                      fallbackColor: _preferences.themePreset.backgroundColor,
                      overlayMode: _preferences.customImageOverlayMode,
                      overlayOpacity: _preferences.customImageOverlayOpacity,
                      lightText: _preferences.customImageLightText,
                      onError: _onCustomBackgroundImageError,
                    ),
                  ),
                SafeArea(
                  child: Column(
                    children: [
                      if (_preferences.readingInfoMode ==
                          ReaderInfoMode.detailed)
                        GestureDetector(
                          onTap: _toggleControls,
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    widget.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: preset.mutedTextColor,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Flexible(
                                  child: Text(
                                    _chapter.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.end,
                                    style: TextStyle(
                                      color: preset.mutedTextColor,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(
                              child: SizedBox.expand(
                                key: _viewportKey,
                                child: ColoredBox(
                                  color: _effectiveBackgroundColor,
                                  child: AnimatedBuilder(
                                    animation: _scrollController,
                                    child: _buildContent(preset, windowPadding),
                                    builder: (context, content) =>
                                        ReaderBookmarkPull(
                                          enabled:
                                              !_loading &&
                                              _error == null &&
                                              _progressReady &&
                                              _selection == null &&
                                              !_controlsVisible,
                                          paged: _paged,
                                          preset: preset,
                                          backgroundColor:
                                              _displayPreferences.useCustomImage
                                              ? _effectiveBackgroundColor
                                              : null,
                                          showSavedRibbon: !_paged,
                                          ribbonTextInset:
                                              _chapterLayout
                                                  ?.spec
                                                  .horizontalPadding ??
                                              _preferences.horizontalPadding,
                                          locationKey: (
                                            widget.bookId,
                                            _chapter.itemId,
                                            _paged ? _pageIndex : _textOffset,
                                          ),
                                          isBookmarked: _currentPageBookmarked,
                                          onAdd: _addCurrentBookmark,
                                          onRemove: _removeVisiblePageBookmarks,
                                          child: content!,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                            if (_preferences.showReadingInfo)
                              ListenableBuilder(
                                listenable: _scrollController,
                                builder: (context, _) => ReaderStatusBar(
                                  key: const ValueKey('reader-status-bar'),
                                  preset: preset,
                                  compact:
                                      _preferences.readingInfoMode ==
                                      ReaderInfoMode.compact,
                                  showProgress: !_controlsVisible,
                                  status: _deviceStatus,
                                  progress: _chapterProgress(),
                                  chapterIndex: _index,
                                  chapterCount: widget.chapters.length,
                                  paged: _paged,
                                  pageIndex: _chapterLayout == null
                                      ? null
                                      : _pageIndex,
                                  pageCount: _chapterLayout?.pages.length,
                                ),
                              )
                            else
                              SizedBox(
                                height: math.max(
                                  32,
                                  MediaQuery.textScalerOf(context).scale(20) +
                                      12,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                _menuEdge(
                  top: true,
                  child: _buildClassicToolbar(preset),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: AnimatedBuilder(
                    animation: _chrome,
                    child: _buildReaderControls(preset),
                    builder: (context, child) => Offstage(
                      offstage: _chrome.value == 0 || _settingsPreviewActive,
                      child: child,
                    ),
                  ),
                ),
                ReaderToast(
                  message: _readerToastMessage,
                  immediateDismiss: _readerToastImmediateDismiss,
                  reduceMotion: preset.isEink || _reduceReaderMotion,
                ),
                // 墨水屏软件白闪：盖全屏白帧，迫使 EPD 控制器全量刷新。
                if (_einkFlashVisible)
                  const Positioned.fill(child: ColoredBox(color: Colors.white)),
              ],
            ),
          ),
        ),
      ),
    );
    // Keep ancestry stable when paper changes while a panel is open: only the
    // performance policy changes, not the pager/scroll controller identity.
    return PerformanceScope(
      preferences: preset.isEink
          ? const PerformancePreferences(enabled: true)
          : PerformanceScope.of(context),
      explicitReduceMotion: preset.isEink || _reduceReaderMotion,
      child: surface,
    );
  }

  Widget _menuEdge({required bool top, required Widget child}) => Positioned(
    top: top ? 0 : null,
    bottom: top ? null : 0,
    left: 0,
    right: 0,
    child: ReaderChromeLayer(
      animation: _settingsPreviewActive || _progressPreviewActive
          ? const AlwaysStoppedAnimation(0)
          : _chrome,
      interactionThreshold: 0,
      slide: Offset(0, top ? -1 : 1),
      child: child,
    ),
  );

  Widget _buildClassicToolbar(ReaderThemePreset preset) {
    // The shelf icon must follow shelf writes without rebuilding the page.
    return ValueListenableBuilder<int>(
      valueListenable: ShelfStore.instance.listenable,
      builder: (context, _, _) => ReaderClassicToolbar(
        preset: preset,
        showCache: !widget.localOnly && !_readerBookIsImported,
        showComments:
            !_readerBookIsImported &&
            !_loading &&
            _error == null &&
            _ideas.total > 0 &&
            _chapterEndParagraph() != null,
        inShelf: inShelf(_shelfEntry),
        onBack: () => Navigator.of(context).pop(),
        onCache: () => unawaited(_showCache()),
        onComments: () =>
            unawaited(_showIdeas(focusParaIndex: _chapterEndParagraph())),
        onShelf: () => unawaited(
          toggleShelf(context, _shelfEntry, onMessage: _showMessage),
        ),
        onShare: widget.localOnly || _readerBookIsImported
            ? null
            : () => unawaited(_shareBook()),
        onMore: () => unawaited(_showClassicMore()),
      ),
    );
  }

  Widget _buildReaderControls(ReaderThemePreset preset) => Column(
    key: _bottomControlsKey,
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListenableBuilder(
        listenable: _scrollController,
        builder: (context, _) => ReaderChromeLayer(
          key: _classicControlsKey,
          animation: _chrome,
          interactionThreshold: 0,
          maintainSize: true,
          slide: const Offset(0, 1),
          clip: false,
          child: ReaderClassicControls(
            key: const ValueKey('reader-classic-controls'),
            preset: preset,
            chapterIndex: _index,
            chapterCount: widget.chapters.length,
            chapterTitleAt: (index) => widget
                .chapters[index.clamp(0, widget.chapters.length - 1)]
                .title,
            onPrevious: _index > 0 && !_loading ? _prev : null,
            onNext: _index < widget.chapters.length - 1 && !_loading
                ? _next
                : null,
            onSeekEnd: (index) => unawaited(_jumpToChapter(index)),
            onDirectory: _showDirectory,
            onAppearance: _showAppearanceSettings,
            onSettings: () => _showAppearanceSettings(
              section: ReaderSettingsSection.operations,
            ),
            onSearch: _loading || !_progressReady ? null : _showFullSearch,
            onAutoTurn: () => _toggleAutoTurn(keepControls: true),
            autoTurnActive: _autoTurnTimer != null,
            onReplace: _showTextReplacement,
            onAi: _showAiPanel,
            aiLabel: _currentAiView?.hasCache == true ? 'AI 已校对' : 'AI 校对',
          ),
        ),
      ),
    ],
  );

  Widget _errorView({Color? textColor}) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _error ?? '加载失败',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textColor ?? Theme.of(context).colorScheme.error,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => _load(startAtEnd: _requestedStartAtEnd),
            child: const Text('重试'),
          ),
          // 空版权页和暂不可用章节不应把整本书困在重试页。
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              if (_index > 0)
                TextButton(onPressed: _prev, child: const Text('上一章')),
              TextButton(onPressed: _showDirectory, child: const Text('目录')),
              if (_index < widget.chapters.length - 1)
                TextButton(onPressed: _next, child: const Text('下一章')),
            ],
          ),
        ],
      ),
    ),
  );
}

ImageFilter _readerWhitePointFilter(double negativeBrightness) {
  final whitePoint =
      1 -
      negativeBrightness
          .clamp(
            ReaderPreferences.minNegativeBrightness,
            ReaderPreferences.maxNegativeBrightness,
          )
          .toDouble();
  final linearScale = ColorFilter.matrix(<double>[
    whitePoint,
    0,
    0,
    0,
    0,
    0,
    whitePoint,
    0,
    0,
    0,
    0,
    0,
    whitePoint,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);
  // Scale in linear light: black stays black while the selected paper/highlight
  // colors lose emitted intensity without a translucent veil over the controls.
  return ImageFilter.compose(
    outer: const ColorFilter.linearToSrgbGamma(),
    inner: ImageFilter.compose(
      outer: linearScale,
      inner: const ColorFilter.srgbToLinearGamma(),
    ),
  );
}
