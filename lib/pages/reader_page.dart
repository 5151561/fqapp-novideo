import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../app/routes.dart';
import '../data/repositories/eink_hardware_repository.dart';
import '../models/book_comment.dart';
import '../models/book_detail.dart';
import '../models/chapter_ideas.dart';
import '../models/comment_reply.dart';
import '../models/media_item.dart';
import '../models/shuqi_book.dart';
import '../services/ai_reading/ai_controller.dart';
import '../services/ai_reading/ai_coordinator.dart';
import '../services/ai_reading/ai_models.dart';
import '../services/api_client.dart';
import '../services/app_log.dart';
import '../services/chapter_cache_store.dart';
import '../services/chapter_request_tracker.dart';
import '../services/chapter_text_formatter.dart';
import '../services/fair_memory.dart';
import '../services/fanqie_sync_service.dart';
import '../services/imported_book_store.dart';
import '../services/library_store.dart';
import '../services/reader_background_store.dart';
import '../services/reader_bookmark_store.dart';
import '../services/reader_device.dart';
import '../services/reader_full_search.dart';
import '../services/reader_history.dart';
import '../services/reader_preferences.dart';
import '../services/reader_tap_zones.dart';
import '../services/reader_underline_store.dart';
import '../services/shelf_store.dart';
import '../services/shuqi_reader_source.dart';
import '../services/system_share.dart';
import '../services/text_replacement_engine.dart';
import '../services/text_replacement_store.dart';
import '../ui/core/eink/eink_loading.dart';
import '../ui/features/book_detail/book_detail_navigation.dart';
import '../ui/features/novel_reader/view_models/reader_auto_turn_controller.dart';
import '../ui/features/novel_reader/view_models/reader_chapter_text_cache.dart';
import '../ui/features/novel_reader/view_models/reader_chrome_view_model.dart';
import '../ui/features/novel_reader/view_models/reader_eink_coordinator.dart';
import '../ui/features/novel_reader/view_models/reader_location_highlight.dart';
import '../ui/features/novel_reader/view_models/reader_notice_controller.dart';
import '../ui/features/novel_reader/view_models/reader_session_clock.dart';
import '../ui/features/shelf/shelf_toggle.dart';
import '../widgets/ai_reading/ai_ui.dart';
import '../widgets/chapter_cache_sheet.dart';
import '../widgets/reader/eink_reading.dart';
import '../widgets/reader/reader_appearance_sheet.dart';
import '../widgets/reader/reader_book_notes.dart';
import '../widgets/reader/reader_book_panel.dart';
import '../widgets/reader/reader_bookmark_pull.dart';
import '../widgets/reader/reader_bookmarks_panel.dart';
import '../widgets/reader/reader_bubble.dart';
import '../widgets/reader/reader_chapter_layout.dart';
import '../widgets/reader/reader_chrome.dart';
import '../widgets/reader/reader_classic_chrome.dart';
import '../widgets/reader/reader_classic_more_sheet.dart';
import '../widgets/reader/reader_custom_background.dart';
import '../widgets/reader/reader_cutout_insets.dart';
import '../widgets/reader/reader_directory_sheet.dart';
import '../widgets/reader/reader_full_search_panel.dart';
import '../widgets/reader/reader_ideas_panel.dart';
import '../widgets/reader/reader_ideas_sheet.dart';
import '../widgets/reader/reader_illustration.dart';
import '../widgets/reader/reader_joined_scroll.dart';
import '../widgets/reader/reader_paged_view.dart';
import '../widgets/reader/reader_paragraph_menu.dart';
import '../widgets/reader/reader_status_bar.dart';
import '../widgets/reader/reader_text_selection.dart';
import '../widgets/reader/reader_theme.dart';
import '../widgets/reader/reader_toast.dart';
import '../widgets/tablet_layout.dart';
import '../widgets/wenku/wenku_ui.dart';
import 'ai_reading/ai_edit_detail_sheet.dart';
import 'ai_reading/ai_reader_sheet.dart';
import 'ai_reading/feedback/ai_missed_sheet.dart';
import 'author_page.dart';
import 'shuqi_detail_page.dart';
import 'text_replacement_page.dart';

part 'reader/reader_page_auto_turn.dart';
part 'reader/reader_page_book_panel.dart';
part 'reader/reader_page_build.dart';
part 'reader/reader_page_chapter_loading.dart';
part 'reader/reader_page_content.dart';
part 'reader/reader_page_fields.dart';
part 'reader/reader_page_full_search.dart';
part 'reader/reader_page_ideas.dart';
part 'reader/reader_page_joined_content.dart';
part 'reader/reader_page_navigation.dart';
part 'reader/reader_page_preferences.dart';
part 'reader/reader_page_progress.dart';
part 'reader/reader_page_selection.dart';
part 'reader/reader_page_selection_overlay.dart';

typedef ChapterTextLoader = Future<String> Function(Chapter chapter);
typedef _LoadedChapter = ({String text, bool fetched});

/// Loads a chapter's paragraph ideas (段评).
typedef ChapterIdeasLoader = Future<ChapterIdeas> Function(String itemId);

/// Resolves the comment bodies for one paragraph's idea bucket. [cursor] is
/// the previous page's offset while paging, null on the first request.
typedef ParagraphCommentResolver =
    Future<BookCommentPage> Function(
      String itemId,
      ParagraphIdeas paragraph,
      String? cursor,
    );

class ReaderPage extends ConsumerStatefulWidget {
  final String bookId;
  final String title;
  final String cover;
  final List<Chapter> chapters;
  final int startIndex;

  /// Disable Fanqie-specific online reader actions (comments, listening/video,
  /// manual downloads and share). This is not a source identifier or a blanket
  /// disk-cache switch: imported files stay local, while Shuqi uses its own
  /// loader and source-scoped encrypted automatic cache.
  final bool localOnly;
  final ChapterTextLoader? chapterLoader;
  final ReaderStore? readerStore;
  final ReaderBookmarkStore? bookmarkStore;
  final ChapterCache? chapterCache;
  final ReaderDevice? readerDevice;
  final EinkHardwareRepository? einkHardwareRepository;
  final ReaderImageProviderFactory? imageProviderFactory;

  /// Local 划线 storage. Defaults to the device-wide box.
  final ReaderUnderlineStore? underlineStore;
  final TextReplacementStore? replacementStore;
  final TextReplacementEngine? replacementEngine;

  /// Paragraph ideas for the current chapter. When both this and
  /// [commentResolver] are null the reader fetches them itself, unless a
  /// [chapterCache] was injected (an injected cache marks the caller as
  /// driving its own data).
  final ChapterIdeasLoader? ideasLoader;

  /// Resolves one paragraph's comment bodies. See [ParagraphCommentResolver].
  final ParagraphCommentResolver? commentResolver;

  /// 加入书架时用的条目（issue #103）。详情页传入原 `MediaItem`，书架卡片因此
  /// 保留作者/徽标等字段；其他入口省略，按 [bookId]/[title]/[cover] 兜底成小说。
  final MediaItem? shelfItem;
  final BookDetail? bookDetail;
  final Future<BookDetail> Function()? bookDetailLoader;

  const ReaderPage({
    super.key,
    required this.bookId,
    required this.title,
    this.cover = '',
    required this.chapters,
    required this.startIndex,
    this.localOnly = false,
    this.chapterLoader,
    this.readerStore,
    this.bookmarkStore,
    this.chapterCache,
    this.readerDevice,
    this.einkHardwareRepository,
    this.imageProviderFactory,
    this.ideasLoader,
    this.commentResolver,
    this.shelfItem,
    this.bookDetail,
    this.bookDetailLoader,
    this.underlineStore,
    this.replacementStore,
    this.replacementEngine,
  });

  @visibleForTesting
  static bool debugHasPendingDiskWrites(State<StatefulWidget> state) =>
      state is _ReaderPageState && state._pendingDiskWrites.isNotEmpty;

  @override
  ConsumerState<ReaderPage> createState() => _ReaderPageState();
}

// Note: 菜单覆盖层与正文布局分离；见
// .agents/notes/implemented/feature/2026-09-10-reader-interface.md
class _ReaderPageState extends ConsumerState<ReaderPage>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        _ReaderPageFields {
  /// Calls [setState] on behalf of the logic split into the `reader/` parts.
  ///
  /// Those extensions are methods of this State at runtime, but the analyzer
  /// does not model that and rejects `setState` inside them as a protected
  /// member use, so they call through here instead.
  void _setState(VoidCallback fn) => setState(fn);

  @visibleForTesting
  ReaderPreferences get debugPreferences => _preferences;

  @visibleForTesting
  ReaderPreferences get debugDisplayPreferences => _displayPreferences;

  @visibleForTesting
  Color get debugEffectiveBackgroundColor => _effectiveBackgroundColor;

  Future<void> _onReplacementChanged() async {
    if (!mounted || _loading || _error != null) return;
    final generation = ++_replacementGeneration;
    final loadGeneration = _loadGeneration;
    final chapter = _chapter;
    _captureScrollProgress();
    final text = _chapterTexts[chapter.itemId] ?? _content;
    final content = text == _content
        ? _chapterContent
        : ChapterContent.fromCacheText(text);
    final legacyRefresh = text != _content && !_chapterContent.hasImages;
    final position = _needsRestore
        ? _savedPosition
        : <String, dynamic>{
            'chapterId': chapter.itemId,
            'positionVersion': legacyRefresh ? 1 : 2,
            'textOffset': legacyRefresh
                ? _chapterLayout?.legacyOffsetForText(_textOffset) ??
                      _textOffset
                : _chapterLayout?.sourceOffsetForDisplay(_textOffset) ??
                      _textOffset,
          };
    final result = await _replaceContent(content, chapter.title);
    if (!mounted ||
        generation != _replacementGeneration ||
        loadGeneration != _loadGeneration) {
      return;
    }
    setState(() {
      _content = text;
      _chapterContent = content;
      _replacement = result;
      _savedPosition = position;
      _locationMark.clear();
      _selection = null;
      _selectionBarOpen = false;
      _chapterLayout = null;
      _needsRestore = true;
      _progressReady = false;
    });
    if (result.error != null) _showMessage('本章替换失败，已显示原文：${result.error}');
  }

  /// Height of the reader's own bottom toolbar (目录/夜间/听书/设置) as measured
  /// on device, including its safe-area inset. The paragraph action bar keeps
  /// clear of it so a long press near the page foot flips above the line
  /// instead of landing on top of the controls.
  static const _bottomBarHeight = 74.0;

  /// Gap between the selection's last line bottom and the bar's arrow tip:
  /// the end caret's dot protrudes 6dp, plus 4dp of air.
  static const _barSelectionClearance = 10.0;

  // The toast is part of this page's overlay stack; a notice appearing or
  // leaving repaints it. `didChangeDependencies` can be the caller (through
  // `_dismissReaderNotice`), where marking this element dirty is still legal.
  void _onNoticeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _apiClient = ref.read(apiClientProvider);
    _notice.addListener(_onNoticeChanged);
    _chrome = AnimationController(
      vsync: this,
      duration: WenkuMotion.enter,
      reverseDuration: WenkuMotion.exit,
    );
    _appActive =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _index = widget.chapters.isEmpty
        ? 0
        : widget.startIndex.clamp(0, widget.chapters.length - 1);
    final providedHardware = widget.einkHardwareRepository;
    if (providedHardware != null) {
      _einkHardware = providedHardware;
      _ownsEinkHardware = false;
    } else {
      _einkHardware = PlatformEinkHardwareRepository();
      _ownsEinkHardware = true;
    }
    _einkCoordinator = ReaderEinkCoordinator(
      hardwareRepository: _einkHardware,
      refreshInterval: () => _preferences.einkRefreshInterval,
      initialChapterId: widget.chapters.isEmpty
          ? null
          : widget.chapters[_index].itemId,
    );
    _chromeViewModel = ReaderChromeViewModel(
      appActive: _appActive,
      routeCurrent: _routeCurrent,
      hasChapters: widget.chapters.isNotEmpty,
    );
    _syncVolumeKeyEnabled();
    _replacementStore.changes.addListener(_onReplacementChanged);
    AiReadingController.instance.addListener(_onAiChanged);
    WidgetsBinding.instance.addObserver(this);
    // 小米公平运行内存：KILL 广播到达时刷一次阅读进度，避免被杀丢进度。
    _unregisterFairMemoryFlush = FairMemoryService.instance
        .registerFlushHandler(_persistProgress);
    _scrollController.addListener(_onScroll);
    _bookmarkStore.changes.addListener(_refreshPageBookmarks);
    unawaited(_refreshPageBookmarks());
    _preferencesFuture = _loadPreferences();
    if (widget.chapters.isEmpty) {
      _loading = false;
      _error = '暂无可阅读章节';
    } else {
      if (_usesChapterDiskCache) {
        unawaited(_ensureCatalog().catchError((_) {}));
      }
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant ReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.chapters, widget.chapters) ||
        widget.chapters.isEmpty ||
        oldWidget.chapters.isEmpty) {
      return;
    }
    final chapterId = oldWidget.chapters[_index].itemId;
    final next = widget.chapters.indexWhere((c) => c.itemId == chapterId);
    _index = next < 0 ? _index.clamp(0, widget.chapters.length - 1) : next;
    _catalogFuture = null;
    if (_usesChapterDiskCache) unawaited(_ensureCatalog().catchError((_) {}));
    if (next < 0) unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceReaderMotion =
        _effectivePreset.isEink ||
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context) ||
        !PerformanceScope.of(context).motion;
    if (_reduceReaderMotion) _chrome.value = _controlsVisible ? 1 : 0;
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (_routeCurrent != current) {
      _routeCurrent = current;
      if (!current) {
        _dismissReaderNotice();
      }
      // The ideas sheet (#57) holds immersive while it is open. Once this
      // route is current again the sheet is gone, so the hold is released
      // here — the sheet's own finally runs before this notification lands
      // (the sheet route is still present until its close animation ends),
      // and releasing there would briefly show the status bar (one flash).
      if (current) {
        _chromeViewModel.releaseOpenPanels();
      }
      _syncSystemBars();
      _syncVolumeKeyEnabled();
    }
  }

  @override
  void dispose() {
    _bookmarkStore.changes.removeListener(_refreshPageBookmarks);
    _pageBookmarksGeneration++;
    _notice
      ..removeListener(_onNoticeChanged)
      ..dispose();
    _chrome.dispose();
    _locationMark.dispose();
    _progressPreviewActive = false;
    _pendingChapterPreview = null;
    _chromeViewModel.dispose();
    _chapterRequestHandles.cancelAll();
    _einkCoordinator.dispose();
    if (_ownsEinkHardware && _einkHardware is PlatformEinkHardwareRepository) {
      _einkHardware.dispose();
    }
    _replacementStore.changes.removeListener(_onReplacementChanged);
    AiReadingController.instance.removeListener(_onAiChanged);
    _aiRefreshTimer?.cancel();
    _aiDeferTimer?.cancel();
    _joinedAiRefreshTimer?.cancel();
    _replacementCancellation?.cancel();
    ++_replacementGeneration;
    _unregisterFairMemoryFlush?.call();
    _unregisterFairMemoryFlush = null;
    _autoTurn.dispose();
    WidgetsBinding.instance.removeObserver(this);
    ++_deviceGeneration;
    unawaited(_deviceSubscription?.cancel());
    // The save must not re-apply keepScreenOn after the explicit clear below,
    // or the screen would stay awake after leaving the reader.
    unawaited(_savePreferences(applyKeepScreenOn: false));
    unawaited(_device.keepScreenOn(false));
    unawaited(_device.close());
    _saveTimer?.cancel();
    _settleReadTime();
    _session.stop();
    unawaited(_persistProgress());
    FanqieSync.instance.flushSoon();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    // Keyboard and orientation changes invalidate a transient notice's margin.
    _dismissReaderNotice();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (!resumed && _appActive) {
      _finishChapterPreview();
      _stopAutoTurn();
      ++_deviceGeneration;
      unawaited(_device.suspend());
      _settleReadTime();
      _session.stop();
      _appActive = false;
      unawaited(_persistProgress());
    } else if (resumed && !_appActive) {
      _appActive = true;
      _syncSystemBars();
      unawaited(_refreshDevice());
      if (!_loading && _content.isNotEmpty) {
        _session.start();
        if (_chapterContent.needsRefresh()) {
          unawaited(_refreshCachedChapter(_chapter));
        }
      }
    }
    // 前台/后台切换不影响原生层音量键拦截（在 Activity 层，与 Flutter 生命周期
    // 无关），故此处无需重挂监听；仅同步一次状态即可。
    _syncVolumeKeyEnabled();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.chapters.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: _errorView(),
      );
    }
    return MediaQuery(
      data: readerMediaQueryWithCutoutInsets(MediaQuery.of(context)),
      child: Builder(builder: _buildReader),
    );
  }
}
