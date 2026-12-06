import 'package:material_ui/material_ui.dart';

import '../../models/home_cell.dart';
import '../../models/media_item.dart';
import '../../models/supported_media.dart';
import 'classic_home_rank_rail.dart';
import 'home_archive.dart';

// 流尾已拆到独立文件，这里保留导出，页面沿用原 import 即可。
export 'home_stream_footer.dart';

/// Bookstore blocks that the shelf still renders.
///
/// 2026-11 首页重做后只剩排行榜（511）有独立的区块结构，卡片流（384/385）
/// 仍由 `home_page.dart` 统一排成网格，流尾在 `home_stream_footer.dart`。
/// 排行榜的预览从「横向封面轨道」换成了立体书架（见 `home_rank_shelf.dart`）。

/// 「完整榜单」入口。
class HomeBlockMore extends StatelessWidget {
  const HomeBlockMore({super.key, required this.onTap, this.label = '完整榜单'});

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) =>
      HomeSectionAction(label: label, onTap: onTap);
}

// ── Rank block ─────────────────────────────────────────────────────────────

/// The rank boards shipped with the block
/// (`rank_with_category_data.rank_algo_list[]`).
List<Map<String, dynamic>> _rankAlgos(HomeCell cell) {
  final data = cell.extra['rank_with_category_data'];
  if (data is! Map) return const [];
  final list = data['rank_algo_list'];
  if (list is! List) return const [];
  final out = <Map<String, dynamic>>[];
  for (final entry in list) {
    if (entry is! Map) continue;
    final name = (entry['rank_name'] ?? '').toString();
    if (name.isEmpty) continue;
    out.add(Map<String, dynamic>.from(entry));
  }
  return out;
}

/// Rank board names shipped with the block
/// (`rank_with_category_data.rank_algo_list[name].rank_name`).
List<String> homeRankNames(HomeCell cell) => [
  for (final entry in _rankAlgos(cell)) entry['rank_name'].toString(),
];

/// `rank_algo` of every board, passed back as `algo_type` when the strip
/// switches boards (`m0.W0` → `RankListAlgoInfo.rankAlgo`).
List<int> homeRankAlgos(HomeCell cell) => [
  for (final entry in _rankAlgos(cell))
    int.tryParse('${entry['rank_algo']}') ?? -1,
];

/// The rank list id this block previews (`cell_id_str`).
String homeRankId(HomeCell cell) => cell.id;

/// Loads one rank board for the preview: `(rankId, algo) → books`.
///
/// Injected so the block stays testable; the page wires it to
/// `ApiClient.rankBoard`.
typedef HomeRankLoader =
    Future<List<MediaItem>> Function(String rankId, int algo);

/// `RankCellV3`(511) entry point for the renderer registry.
Widget buildRankCell(
  BuildContext context,
  HomeCell cell, {
  required ValueChanged<MediaItem> onOpen,
  required VoidCallback onMore,
  HomeRankLoader? loadBoard,
}) => HomeRankCell(
  cell: cell,
  onOpen: onOpen,
  onMore: onMore,
  loadBoard: loadBoard,
);

/// `RankCellV3`(511): 分区标签、榜单名、一排立体书脊。
///
/// 榜名切换仍是原地换数据（`RankMixContentHolder.K7`）；书脊阵列由
/// [HomeRankShelf] 绘制，墨水屏和「减少动效」下按整本切换。
class HomeRankCell extends StatefulWidget {
  const HomeRankCell({
    super.key,
    required this.cell,
    required this.onOpen,
    required this.onMore,
    this.loadBoard,
  });

  final HomeCell cell;
  final ValueChanged<MediaItem> onOpen;
  final VoidCallback onMore;
  final HomeRankLoader? loadBoard;

  @override
  State<HomeRankCell> createState() => _HomeRankCellState();
}

class _HomeRankCellState extends State<HomeRankCell> {
  /// Board picked from the names row; 0 is what the upstream previews
  /// (`first_show=false`).
  int _index = 0;

  /// Books of [_index] once loaded; null means "still the upstream preview".
  List<MediaItem>? _loaded;
  bool _loading = false;

  /// Guards against a slow response for an older board overwriting a newer one.
  int _generation = 0;

  Future<void> _select(int index) async {
    if (index == _index) return;
    final algos = homeRankAlgos(widget.cell);
    final loader = widget.loadBoard;
    final rankId = homeRankId(widget.cell);
    setState(() {
      _index = index;
      _loading = false;
      _loaded = null;
    });
    // Nothing to fetch with: fall back to the rank page like 「更多」 does.
    if (loader == null ||
        index >= algos.length ||
        algos[index] < 0 ||
        rankId.isEmpty) {
      widget.onMore();
      return;
    }
    final generation = ++_generation;
    setState(() => _loading = true);
    try {
      final books = await loader(rankId, algos[index]);
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loaded = books.isEmpty ? null : books;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      // Keep whatever the preview already had rather than blanking the block.
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cell = widget.cell;
    final allNames = homeRankNames(cell);
    final visibleBoards = [
      for (final (index, name) in allNames.indexed)
        if (SupportedMedia.allowsBoardName(name)) index,
    ];
    final names = [for (final index in visibleBoards) allNames[index]];
    final selected = visibleBoards.indexOf(_index);
    final books = (selected < 0 ? null : _loaded) ?? cell.flatten();
    if (books.isEmpty && names.length <= 1) return const SizedBox.shrink();
    final loading = _loading && selected >= 0;
    void selectVisible(int index) => _select(visibleBoards[index]);
    final title = cell.name.isEmpty ? '排行榜' : cell.name;
    return ClassicHomeRankRail(
      title: title,
      names: names,
      selectedIndex: selected,
      books: books,
      loading: loading,
      onSelect: selectVisible,
      onOpen: widget.onOpen,
      onMore: widget.onMore,
    );
  }
}
