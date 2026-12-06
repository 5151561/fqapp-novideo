import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/shuqi_book.dart';
import '../services/api_client.dart';
import '../services/library_store.dart';
import '../services/reading_resume.dart';
import '../services/reader_history.dart';
import '../services/shuqi_reader_source.dart';
import '../services/user_facing_error.dart';
import '../ui/core/eink/eink_loading.dart';
import '../widgets/copyable_text.dart';
import '../widgets/detail/detail_style.dart';
import '../widgets/home/home_design.dart';
import 'reader_page.dart';

part 'detail/shuqi_detail_classic.dart';

/// 书旗书籍详情 + 目录。
class ShuqiDetailPage extends StatefulWidget {
  final String bookId;

  /// 搜索结果带过来的标题/封面，只用于首屏占位，加载完成后以详情为准。
  final String initialTitle;
  final String initialCover;

  /// 注入点：留空走后端，与 SearchPage 的 loader 约定一致。
  final Future<Map<String, dynamic>> Function(String bookId)? bookLoader;
  final Future<Map<String, dynamic>> Function(String bookId)? tocLoader;
  final ReaderStore? readerStore;
  final ChapterTextLoader? chapterLoader;

  const ShuqiDetailPage({
    super.key,
    required this.bookId,
    this.initialTitle = '',
    this.initialCover = '',
    this.bookLoader,
    this.tocLoader,
    this.readerStore,
    this.chapterLoader,
  });

  @override
  State<ShuqiDetailPage> createState() => _ShuqiDetailPageState();
}

class _ShuqiDetailPageState extends State<ShuqiDetailPage> {
  ShuqiBook? _book;
  ShuqiToc? _toc;
  bool _loading = true;
  String? _error;

  /// 目录的加载/错误状态独立于详情：目录失败时详情照常展示。
  bool _tocLoading = true;
  String? _tocError;
  Map<String, dynamic>? _savedHistory;

  ReaderStore get _readerStore => widget.readerStore ?? LibraryStore.instance;

  int? get _resumeIndex =>
      resumeChapterIndex(_savedHistory, _toc?.toReaderChapters() ?? const []);

  String get _readLabel => _resumeIndex == null ? '开始阅读' : '继续阅读';

  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _tocLoading = true;
      _tocError = null;
    });
    await Future.wait([_loadBook(), _loadToc(), _loadHistory()]);
  }

  Future<void> _loadHistory() async {
    Map<String, dynamic>? saved;
    try {
      saved = await ReaderHistory(
        _readerStore,
      ).load(shuqiReaderId(widget.bookId));
      if (saved?['kind'] != null && saved?['kind'] != 'book') saved = null;
    } catch (_) {
      // An unavailable history store must not prevent online reading.
    }
    if (mounted) setState(() => _savedHistory = saved);
  }

  Future<void> _openReading() async {
    await _loadHistory();
    if (mounted) await _openChapter(_resumeIndex ?? 0);
  }

  Future<void> _loadBook() async {
    try {
      final loader = widget.bookLoader ?? ApiClient.instance.shuqiBook;
      final payload = await loader(widget.bookId);
      if (!mounted) return;
      final detail = payload['data'];
      setState(() {
        _book = detail is Map
            ? ShuqiBook.fromJson(Map<String, dynamic>.from(detail))
            : null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(error);
        _loading = false;
      });
    }
  }

  Future<void> _loadToc() async {
    setState(() {
      _tocLoading = true;
      _tocError = null;
    });
    try {
      final loader = widget.tocLoader ?? ApiClient.instance.shuqiToc;
      final payload = await loader(widget.bookId);
      if (!mounted) return;
      final toc = payload['data'];
      setState(() {
        _toc = ShuqiToc.fromJson(
          toc is Map ? Map<String, dynamic>.from(toc) : null,
        );
        _tocLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _tocError = userFacingError(error);
        _tocLoading = false;
      });
    }
  }

  Future<void> _openChapter(int index) async {
    final book = _book;
    final toc = _toc;
    if (book == null || toc == null || toc.chapters.isEmpty) return;
    final start = index < 0 ? 0 : (index >= toc.chapters.length ? 0 : index);
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReaderPage(
          bookId: shuqiReaderId(widget.bookId),
          title: book.name,
          cover: book.coverUrl,
          shelfItem: book.toMediaItem(),
          chapters: toc.toReaderChapters(),
          startIndex: start,
          localOnly: true,
          readerStore: _readerStore,
          chapterLoader:
              widget.chapterLoader ??
              (chapter) => loadShuqiChapter(widget.bookId, chapter),
        ),
      ),
    );
    if (mounted) await _loadHistory();
  }

  String get _title => _book?.name.isNotEmpty == true
      ? _book!.name
      : (widget.initialTitle.isEmpty ? '书旗' : widget.initialTitle);

  @override
  Widget build(BuildContext context) {
    return _buildClassicPage(context, HomePalette.of(context));
  }
}
