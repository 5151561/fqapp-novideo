// Reading-state, source and sort filters for the shelf's filter sheet.

import 'package:material_ui/material_ui.dart';

import '../../models/shelf_view_state.dart';
import 'wenku_archive.dart';
import 'wenku_segments.dart';

/// Reading-state, source and sort filters for the shelf's lower collection.
class ShelfFilterOptions extends StatelessWidget {
  const ShelfFilterOptions({
    super.key,
    required this.sort,
    required this.reading,
    required this.source,
    required this.onSort,
    required this.onReading,
    required this.onSource,
    this.sourceOptions = const {
      'all': '全部',
      'local': '本地导入',
      'cached': '已缓存',
      'online': '在线收藏',
    },
    this.cachedAvailable = true,
  });
  final ShelfSort sort;
  final ShelfReadingFilter reading;
  final ShelfSourceFilter source;
  final ValueChanged<ShelfSort> onSort;
  final ValueChanged<ShelfReadingFilter> onReading;
  final ValueChanged<ShelfSourceFilter> onSource;
  final Map<String, String> sourceOptions;

  /// False while the offline-cache scan is running: the cached option stays
  /// visible but cannot be chosen.
  final bool cachedAvailable;

  @override
  Widget build(BuildContext context) {
    final sources = <ShelfSourceFilter, String>{};
    for (final entry in sourceOptions.entries) {
      final value = ShelfSourceFilter.tryParse(entry.key);
      if (value != null) sources[value] = entry.value;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const ArchiveSection(title: '筛选', code: 'LIBRARY / FILTER'),
        GlassChoiceGroup<ShelfReadingFilter>(
          name: 'shelf-filter-reading',
          label: '阅读状态',
          value: reading,
          options: const {
            ShelfReadingFilter.all: '全部',
            ShelfReadingFilter.unread: '未读',
            ShelfReadingFilter.reading: '阅读中',
            ShelfReadingFilter.finished: '已读完',
          },
          optionName: (value) => value.storageValue,
          onChanged: onReading,
        ),
        if (sources.isNotEmpty)
          GlassChoiceGroup<ShelfSourceFilter>(
            name: 'shelf-filter-source',
            label: '书籍来源',
            value: source,
            options: sources,
            optionName: (value) => value.storageValue,
            disabledOptions: cachedAvailable
                ? const {}
                : const {ShelfSourceFilter.cached},
            onChanged: onSource,
          ),
        GlassChoiceGroup<ShelfSort>(
          name: 'shelf-filter-sort',
          label: '排列顺序',
          value: sort,
          options: const {
            ShelfSort.recentRead: '最近阅读',
            ShelfSort.recentAdded: '最近加入',
            ShelfSort.title: '书名',
          },
          optionName: (value) => value.storageValue,
          onChanged: onSort,
        ),
      ],
    );
  }
}
