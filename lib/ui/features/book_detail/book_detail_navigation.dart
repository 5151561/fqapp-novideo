import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../models/media_item.dart';
import '../../../models/shuqi_book.dart';
import '../../../pages/shuqi_detail_page.dart';
import '../../../services/book_open_preferences.dart';

/// 点书卡片的统一入口：默认进详情页；用户开了设置 → 阅读 →「点书直达阅读器」
/// 时，详情页加载完目录后自动按上次进度进阅读器（小说/漫画），返回时回到点书
/// 的页面。加载失败时仍停留在详情页。
///
/// [entry] 决定用哪条偏好（issue #103）：书架、阅读历史这类「我的书」入口要显式
/// 传 [BookOpenEntry.shelf]，发现入口用默认值即可。调用方不要绕过它直接推路由，
/// 否则开关对那个入口不生效。
Future<void> openBookDetail(
  BuildContext context,
  MediaItem item, {
  BookOpenEntry entry = BookOpenEntry.discover,
}) async {
  // 书旗条目走自己的详情页：它的 bookId 是另一套命名空间，番茄详情页会拿这个
  // id 去查番茄接口，必然查不到。
  if (isShuqiItem(item)) {
    await context.pushPage<void>(
      AppRoutes.shuqiDetail,
      ShuqiDetailPage(
        bookId: item.id,
        initialTitle: item.title,
        initialCover: item.cover,
      ),
    );
    return;
  }
  final preferences = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(preferencesRepositoryProvider);
  await preferences.loadBookOpenPreferences();
  if (!context.mounted) return;
  await pushBookDetail(
    context,
    item,
    autoOpenReader: preferences.directReaderFor(entry),
  );
}

/// Pushes [BookDetailPage] declaratively through `/book/:bookId` with an
/// explicit [autoOpenReader] flag, bypassing [BookOpenPreferences] lookup.
Future<void> pushBookDetail(
  BuildContext context,
  MediaItem item, {
  bool autoOpenReader = false,
}) => context.push<void>(
  AppRoutes.detailLocation(
    item.id,
    kind: item.kind,
    source: item.source,
    autoOpenReader: autoOpenReader,
  ),
  extra: item,
);
