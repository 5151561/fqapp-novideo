import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/providers.dart';
import '../../../models/media_item.dart';

ProviderContainer? _maybeContainer(BuildContext context) {
  try {
    return ProviderScope.containerOf(context, listen: false);
  } on StateError {
    return null;
  }
}

/// 「加入书架」的共用查询与动作（issue #103）。
///
/// 详情页有自己的实现（`book_detail_notifier.dart`）。阅读器、漫画阅读器这类
/// 没有详情页的界面也要能加书架，提示语与「书架没起来」的兜底保持一致，
/// 所以收在这里，并通过 [shelfRepositoryProvider] / [fanqieSyncProvider] 注入依赖。
bool inShelf(BuildContext context, MediaItem item) {
  final container = _maybeContainer(context);
  if (container == null) return false;
  return container.read(shelfRepositoryProvider).containsItem(item);
}

/// 切换 [item] 的书架状态并提示结果。
///
/// 书架不可用（Hive 没起来）时只提示、不抛异常，也不假装成功。
Future<void> toggleShelf(
  BuildContext context,
  MediaItem item, {
  ValueChanged<String>? onMessage,
}) async {
  void say(String message, {Duration? duration}) {
    if (onMessage != null) {
      onMessage(message);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      duration == null
          ? SnackBar(content: Text(message))
          : SnackBar(content: Text(message), duration: duration),
    );
  }

  final container = ProviderScope.containerOf(context, listen: false);
  final shelf = container.read(shelfRepositoryProvider);
  final fanqieSync = container.read(fanqieSyncProvider);

  if (!shelf.isReady) {
    if (context.mounted) say('本地书架暂不可用，请重试');
    return;
  }
  // 反馈不等落盘：书架在内存里已经变了（见 [ShelfStore.toggleNow]），按钮和提示
  // 立刻跟上，磁盘写入在后面走完。
  final toggled = shelf.toggleNow(item);
  say(
    toggled.onShelf ? '已加入书架' : '已移出书架',
    duration: const Duration(seconds: 2),
  );
  try {
    await toggled.persisted;
  } catch (_) {
    // 内存已回滚，按钮随 listenable 变回去；这里补一句说明。
    if (context.mounted) say('书架保存失败，请重试');
    return;
  }
  fanqieSync.shelfChanged(item, onShelf: toggled.onShelf);
}
