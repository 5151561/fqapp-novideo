import 'dart:async';

import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

import '../app/routes.dart';
import '../data/repositories/eink_hardware_repository.dart';
import '../models/chapter_media.dart';
import '../models/media_item.dart';
import '../services/api_client.dart';
import '../services/backend_transport.dart';
import '../services/chapter_cache_store.dart';
import '../services/comic_page_layout.dart';
import '../services/comic_reader_preferences.dart';
import '../services/fair_memory.dart';
import '../services/library_store.dart';
import '../services/media_history_store.dart';
import '../services/reader_history.dart';
import '../services/reader_preferences.dart';
import '../services/shelf_store.dart';
import '../services/user_facing_error.dart';
import '../ui/core/eink/eink_loading.dart';
import '../ui/features/novel_reader/view_models/reader_eink_coordinator.dart';
import '../ui/features/shelf/shelf_toggle.dart';
import '../widgets/comic/comic_chapter_bar.dart';
import '../widgets/comic/comic_chrome_button.dart';
import '../widgets/comic/comic_directory_sheet.dart';
import '../widgets/comic/comic_image_tile.dart';
import '../widgets/comic/comic_image_viewer.dart';
import '../widgets/comic/comic_reader_toolbar.dart';
import '../widgets/comic/comic_reader_viewport.dart';
import '../widgets/home/home_back_button.dart';
import '../widgets/home/home_design.dart';
import '../widgets/home/home_feed_states.dart';
import '../widgets/tablet_layout.dart';

// 漫画图的默认提供方放在 ComicImageTile 里（墨水屏包装也在那），这里转出
// 给既有调用方 / 测试继续从本页面导入。
export '../widgets/comic/comic_image_tile.dart' show defaultComicImageProvider;

part 'comic/comic_reader_build.dart';
part 'comic/comic_reader_session.dart';

typedef ComicChapterLoader = Future<List<ComicImage>> Function(Chapter chapter);
typedef ComicImageProviderFactory =
    ImageProvider<Object> Function(ComicImage image);

class ComicReaderPage extends StatefulWidget {
  final String bookId;
  final String title;
  final String cover;
  final List<Chapter> chapters;
  final int startIndex;
  final ReaderStore? readerStore;
  final ComicChapterLoader? chapterLoader;
  final ComicImageProviderFactory? imageProviderFactory;
  final EinkHardwareRepository? einkHardwareRepository;

  /// 目录缓存，供「最近阅读/书架」下次直接续读漫画用。
  ///
  /// 漫画没有正文缓存（图片带 per-launch 能力值，不能落盘），所以这里只存
  /// 目录本身；空表示用默认的 ChapterCacheStore。
  final ChapterCache? cache;

  /// 加入书架时用的条目（issue #103）。详情页传入原 `MediaItem`，书架卡片因此
  /// 保留作者/徽标；其他入口省略，按 [bookId]/[title]/[cover] 兜底成漫画条目。
  final MediaItem? shelfItem;

  const ComicReaderPage({
    super.key,
    required this.bookId,
    required this.title,
    this.cover = '',
    required this.chapters,
    required this.startIndex,
    this.readerStore,
    this.chapterLoader,
    this.imageProviderFactory,
    this.einkHardwareRepository,
    this.cache,
    this.shelfItem,
  });

  @override
  State<ComicReaderPage> createState() => _ComicReaderPageState();
}

class _ComicReaderPageState extends State<ComicReaderPage>
    with WidgetsBindingObserver {
  final _scroll = ScrollController(keepScrollOffset: false);
  // 翻页模式专用；条漫模式不用控制器，位置由 _scroll 负责。
  PageController? _pageController;
  late final ReaderStore _readerStore = scopedHistoryStore(
    widget.readerStore ?? LibraryStore.instance,
    'manga',
  );
  late final _history = ReaderHistory(_readerStore);

  /// 漫画阅读器自己的书架条目（issue #103）：详情页传了原 item 就用它，否则按
  /// 本页已有的书籍字段兜底。书架 key 是 `kind:id`，漫画固定 'manga'。
  MediaItem get _shelfEntry =>
      widget.shelfItem ??
      MediaItem(
        id: widget.bookId,
        title: widget.title,
        cover: widget.cover,
        author: '',
        badge: '',
        ep: '',
        kind: 'manga',
      );
  late int _chapterIndex;
  List<ComicImage> _images = const [];
  List<double> _ratios = const [];
  final Set<int> _readyImages = {};
  ComicPageLayout? _layout;
  double _layoutWidth = 0;
  int _layoutRevision = 0;
  int _builtLayoutRevision = -1;
  double? _restoreAnchor;
  int _restoreTicket = 0;
  int _loadGeneration = 0;

  /// In-flight comic image request; cancelled when a newer chapter load wins or
  /// the page is disposed.
  BackendRequest? _imageRequest;
  int _visiblePage = 0;
  double _lastPosition = 0;
  bool _restoring = true;
  bool _loading = true;
  bool _pagedMode = ComicReaderPreferences.defaultPagedMode;

  /// 本次打开里用户亲手切过模式：迟到的偏好读取不能再把它改回去。
  bool _pagedModeChosen = false;
  bool _progressReady = false;
  bool _appActive = true;
  bool _routeCurrent = false;
  bool _sessionActive = false;
  int _einkRefreshInterval = const ReaderPreferences().einkRefreshInterval;
  bool _volumeKeyTurn = const ReaderPreferences().volumeKeyTurn;
  late final EinkHardwareRepository _einkHardware;
  bool _ownsEinkHardware = false;
  late final ReaderEinkCoordinator _einkCoordinator;
  DateTime _readStart = DateTime.now();
  Timer? _saveTimer;
  // 小米公平运行内存 KILL 广播的刷盘注销函数，见 reader_page.dart。
  VoidCallback? _unregisterFairMemoryFlush;
  String? _error;

  Chapter get _chapter => widget.chapters[_chapterIndex];

  /// part 里的扩展不是 [State] 子类，不能直接调受保护的 `setState`，
  /// 统一转一层（与 reader_page 的 `_setState` 相同）。
  void _setState(VoidCallback fn) => setState(fn);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (_routeCurrent != current) {
      _routeCurrent = current;
      _syncVolumeKeyEnabled();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 小米公平运行内存：KILL 广播到达时刷一次漫画进度，避免被杀丢进度。
    _unregisterFairMemoryFlush = FairMemoryService.instance
        .registerFlushHandler(_saveProgress);
    _appActive =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _chapterIndex = widget.chapters.isEmpty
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
      refreshInterval: () => _einkRefreshInterval,
      initialChapterId: widget.chapters.isEmpty
          ? null
          : widget.chapters[_chapterIndex].itemId,
    );
    unawaited(_loadEinkPreferences());
    // 先于章节加载发起：偏好读取比取图快，正常情况下首帧就是记住的模式。
    unawaited(_restorePagedMode());
    _scroll.addListener(_onScroll);
    if (widget.chapters.isEmpty) {
      _loading = false;
      _error = '暂无可阅读章节';
    } else {
      unawaited(_rememberCatalogue());
      unawaited(_loadChapter());
    }
  }

  @override
  void dispose() {
    _imageRequest?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _unregisterFairMemoryFlush?.call();
    _unregisterFairMemoryFlush = null;
    _einkCoordinator.dispose();
    if (_ownsEinkHardware && _einkHardware is PlatformEinkHardwareRepository) {
      _einkHardware.dispose();
    }
    _saveTimer?.cancel();
    _settleReadTime();
    _sessionActive = false;
    unawaited(_saveProgress());
    _scroll.dispose();
    _pageController?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (!active && _appActive) {
      _settleReadTime();
      _sessionActive = false;
      _appActive = false;
      unawaited(_saveProgress());
    } else if (active && !_appActive) {
      _appActive = true;
      _startReadTime();
    }
    _syncVolumeKeyEnabled();
  }

  @override
  Widget build(BuildContext context) {
    return TabletLayout.centered(
      context,
      maxWidth: 920,
      child: _buildSurface(context),
    );
  }
}
