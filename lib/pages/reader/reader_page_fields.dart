part of '../reader_page.dart';

/// State storage for [ReaderPage]: chapter text, paging layout, selection,
/// listening and device state.
mixin _ReaderPageFields on State<ReaderPage> {
  // Resolved once in initState: `ref` must not be touched from dispose() or
  // after an await that outlives the page.
  late final ApiClient _apiClient;
  final _joinedKey = GlobalKey<ReaderJoinedScrollState>();
  late int _index;
  final ScrollController _scrollController = ScrollController();
  Timer? _saveTimer;
  // 小米公平运行内存 KILL 广播的刷盘注销函数：dispose 时注销，避免 KILL
  // 到达时调用已 dispose 页面的保存。
  VoidCallback? _unregisterFairMemoryFlush;

  /// 滚动模式下拖过边界的累计量：超过阈值才触发连续阅读跨章，避免轻微
  /// 回弹误触（与分页视图的 32px 边界阈值一致）。带符号：拖过底部为正，
  /// 拖过顶部为负；同一拖拽内反向会抵消累计量。
  double _scrollOverscroll = 0;

  /// In-flight chapter fetches keyed by chapter id: prefetching a neighbour or
  /// refreshing a cached chapter must not cancel the chapter being read.
  final ChapterRequestTracker _chapterRequestHandles = ChapterRequestTracker();

  String _content = '';
  ChapterContent _chapterContent = ChapterContent(blocks: const []);
  TextReplacementResult? _replacement;
  AiChapterView? _aiView;
  int _aiRevision = -1;
  bool _aiChangeRunning = false;
  bool _aiChangeQueued = false;
  bool _aiTemporaryOriginal = false;
  int? _aiPreviewSourceStart;
  int? _aiPreviewSourceEnd;
  String? _aiAutoRequestedKey;
  final _aiPrefetchScheduled = <String>{};
  Timer? _aiRefreshTimer;
  Timer? _aiDeferTimer;
  Timer? _joinedAiRefreshTimer;
  TextReplacementCancellation? _replacementCancellation;
  int _replacementGeneration = 0;

  ChapterIdeas _ideas = ChapterIdeas.empty;
  final _ideasCache = <String, ({String version, ChapterIdeas ideas})>{};
  final _underlineCache =
      <
        String,
        ({String version, Set<int> ids, List<ReaderRangeUnderline> ranges})
      >{};

  /// True after entering a chapter backwards. Keeps the chapter end pinned
  /// while late idea/underline data changes the page count.
  bool _keepChapterEndAnchor = false;
  bool _loading = true;
  bool _progressReady = false;
  double _lastPosition = 0;
  double _lastMaxScroll = 0;
  String? _error;
  ReaderPreferences _preferences = const ReaderPreferences();
  late final EinkHardwareRepository _einkHardware;
  bool _ownsEinkHardware = false;
  late final ReaderEinkCoordinator _einkCoordinator;
  late final ReaderChromeViewModel _chromeViewModel;

  bool get _controlsVisible => _chromeViewModel.controlsVisible;
  ReaderDeviceStatus get _deviceStatus => _chromeViewModel.deviceStatus;
  set _readerPanelOpen(bool value) =>
      _chromeViewModel.setReaderPanelOpen(value);
  set _ideasSheetOpen(bool value) => _chromeViewModel.setIdeasSheetOpen(value);
  late final AnimationController _chrome;
  bool _reduceReaderMotion = false;
  bool _settingsPreviewActive = false;
  int? _settingsPreviewSourceOffset;
  int _settingsPreviewRevision = 0;
  int _readerNavigationGeneration = 0;
  Future<void>? _bookmarkNavigationTask;
  bool _progressPreviewActive = false;
  double? _pendingChapterPreview;
  int? _previewLoadGeneration;
  late final ReaderLocationHighlight<ReaderTextSelection> _locationMark =
      ReaderLocationHighlight(
        onExpired: () {
          if (mounted) setState(() {});
        },
      );

  /// 自动翻页: flips forward every [ReaderPreferences.autoTurnSeconds] seconds;
  /// any tap or drag stops it. See
  /// .agents/notes/implemented/feature/2026-09-11-reader-paragraph-bubble.md
  final ReaderAutoTurnController _autoTurn = ReaderAutoTurnController();

  int _loadGeneration = 0;
  // Legado-style reading time: deltas are settled at scroll stops, chapter
  // switches and dispose, so no background timer is needed.
  final ReaderSessionClock _session = ReaderSessionClock();
  bool _appActive = true;
  bool _routeCurrent = false;
  bool _changingChapter = false;
  Completer<void>? _chapterNavigationCompletion;

  final ReaderChapterTextCache _chapterTexts = ReaderChapterTextCache();
  final InFlightRequests<_LoadedChapter> _chapterRequests = InFlightRequests();
  final InFlightRequests<void> _chapterRefreshes = InFlightRequests();
  final Map<String, Future<void>> _pendingDiskWrites = {};
  Future<void>? _catalogFuture;
  late final ReaderHistory _history = ReaderHistory(_readerStore);
  late final ReaderDevice _device = widget.readerDevice ?? ReaderDevice();
  late final Future<void> _preferencesFuture;
  // Cancelled in `_ReaderPageState.dispose` (reader_page.dart); the lint only
  // looks inside this mixin.
  // ignore: cancel_subscriptions
  StreamSubscription<ReaderDeviceStatus>? _deviceSubscription;
  bool _deviceAvailable = false;
  bool _preferencesReady = false;
  bool _preferencesDirty = false;
  int _deviceGeneration = 0;
  int _brightnessGeneration = 0;
  int _fontGeneration = 0;
  String? _fontFamily;
  final _viewportKey = GlobalKey();
  final _bottomControlsKey = GlobalKey();
  final _classicControlsKey = GlobalKey();
  final ReaderNoticeController _notice = ReaderNoticeController();
  final _pagedKey = GlobalKey<ReaderPagedViewState>();
  ReaderChapterLayout? _chapterLayout;
  int _layoutDisplayRevision = -1;
  ReaderPageMode? _layoutMode;
  int _layoutRevision = 0;

  /// Bumped whenever [_ideas] changes. Cached layouts remember the revision they
  /// were measured with, so a chapter is re-measured once its paragraph bubbles
  /// arrive even though the text, font and viewport are unchanged.
  int _ideasRevision = 0;
  int _layoutIdeasRevision = -1;

  /// Whether the cached layout was measured with bubbles visible. Toggling
  /// the 段评气泡 switch must re-measure: the bubble placeholders change
  /// the text layout, so the cached layout is not reusable across a toggle.
  bool _layoutBubblesVisible = true;

  /// Paragraph ids of this chapter carrying a locally saved 划线.
  Set<int> _underlines = const {};

  /// Locally saved character-range 划线 of this chapter (the selection-model
  /// records; paragraph ones live in [_underlines]).
  List<ReaderRangeUnderline> _rangeUnderlines = const [];

  /// The live text selection — a whole paragraph right after a long press,
  /// then reshaped character-by-character by dragging a handle. Cleared on an
  /// outside tap, a scroll or a page turn, like the official selection.
  // Note: 选区模型（坐标空间、几何注册表、非模态操作条）—
  // 见 .agents/notes/implemented/feature/2026-09-19-reader-selection-model.md
  ReaderTextSelection? _selection;

  /// Palette plus hit-test registry, rebuilt per layout so stale blocks can
  /// never answer a drag from the previous chapter.
  ReaderSelectionScope? _marksScope;
  ReaderChapterLayout? _marksScopeLayout;
  final _selectionOverlayKey = GlobalKey();

  /// True while the action bar is up in the page overlay. It is non-modal —
  /// the official PopupWindow is too — so the drag handles stay touchable
  /// while it shows, and a tap outside it cancels the selection.
  bool _selectionBarOpen = false;

  /// The long-press point or the handle position at drag end.
  Offset _selectionBarAnchor = Offset.zero;

  /// True while a long-press drag is reshaping the selection without the
  /// finger ever having grabbed a handle (官方不抬手拖动).
  bool _longPressDragging = false;

  int _underlineRevision = 0;
  int _layoutUnderlineRevision = -1;
  int _textOffset = 0;
  int _pageIndex = 0;
  Map<String, dynamic>? _savedPosition;
  bool _needsRestore = true;
  bool _requestedStartAtEnd = false;

  List<ReaderBookmark> _pageBookmarks = const [];
  int _pageBookmarksGeneration = 0;
  Future<BookDetail>? _readerBookDetailFuture;

  ReaderBookmarkStore get _bookmarkStore =>
      widget.bookmarkStore ?? ReaderBookmarkStore.instance;

  ReaderStore get _readerStore => widget.readerStore ?? LibraryStore.instance;
}
