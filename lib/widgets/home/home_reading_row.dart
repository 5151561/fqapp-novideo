import 'package:material_ui/material_ui.dart';

import '../../models/media_item.dart';
import '../../services/library_store.dart';
import '../../services/media_history_store.dart';
import 'classic_home_continue_row.dart';

/// 阅读史里的「在读」一本书，这一条要用的文案在这里一次算好。
class ReadingNow {
  final MediaItem item;

  /// 「继续阅读」/「继续收听」。
  final String verb;

  /// 「读到 第32章」/「已读 78%」/「上次阅读」。
  final String detail;

  final double progress;

  /// The fallback detail already contains the percentage when no chapter is saved.
  final bool detailIsProgress;

  const ReadingNow({
    required this.item,
    required this.verb,
    required this.detail,
    required this.progress,
    this.detailIsProgress = false,
  });

  factory ReadingNow.fromHistory(Map<String, dynamic> entry) {
    final value = ((entry['progress'] as num?)?.toDouble() ?? 0.0).clamp(
      0.0,
      1.0,
    );
    final chapter =
        (entry['lastChapterTitle'] ?? entry['chapterTitle'])?.toString() ?? '';
    final String detail;
    if (chapter.isNotEmpty) {
      detail = '读到 $chapter';
    } else if (value > 0) {
      detail = '已读 ${(value * 100).toInt()}%';
    } else {
      detail = '上次阅读';
    }
    return ReadingNow(
      item: MediaItem(
        id: historyContentId(entry),
        title: entry['title']?.toString() ?? '未知作品',
        cover: entry['cover']?.toString() ?? '',
        author: entry['author']?.toString() ?? '',
        badge: '',
        ep: entry['ep']?.toString() ?? '',
        kind: entry['kind']?.toString() ?? 'book',
        source: historySource(entry),
      ),
      verb: '继续阅读',
      detail: detail,
      progress: value,
      detailIsProgress: chapter.isEmpty && value > 0,
    );
  }
}

/// The most recent book in history. 推荐页以书为主，其它类型的记录直接
/// 跳过，取下一本书。
Map<String, dynamic>? latestHistoryBook() {
  final store = LibraryStore.instance;
  if (!store.isInitialized) return null;
  for (final entry in store.historySnapshot()) {
    final kind = entry['kind']?.toString() ?? 'book';
    if (kind == 'book') return entry;
  }
  return null;
}

/// The book to put on the continue row, or null when there is none.
ReadingNow? latestReadingNow() {
  final entry = latestHistoryBook();
  return entry == null ? null : ReadingNow.fromHistory(entry);
}

/// 推荐页顶上的「继续阅读」条。
///
/// 右端的关闭只关掉「这一本」：点它不再显示这一条，换书后重新出现。
class HomeContinueRow extends StatelessWidget {
  final ReadingNow now;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  const HomeContinueRow({
    super.key,
    required this.now,
    required this.onOpen,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return ClassicHomeContinueRow(
      now: now,
      onOpen: onOpen,
      onDismiss: onDismiss,
    );
  }
}
