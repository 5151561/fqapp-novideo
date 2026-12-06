/// 只保留书（小说/漫画/短篇）：短剧、漫剧、听书已从 App 中移除。
///
/// 上游接口（推荐流、搜索、榜单、分类）仍会带回这些媒介。卡片本身由
/// `MediaItem.tryFromRaw` 丢弃；以它们命名的 tab、频道、榜单和区块没有类型
/// 字段，只能按名字在解析入口丢弃，页面层不再过滤。
class SupportedMedia {
  SupportedMedia._();

  static const _removedLabels = {'短剧', '漫剧', '视频', '看剧', '有声漫画', '听书', '有声'};

  static const _removedWords = ['短剧', '漫剧', '听书', '有声'];

  /// 名字整个就是已移除媒介：首页区块、搜索 tab。按全名匹配，避免误伤
  /// 「短剧原著小说」这类书的区块。
  static bool allowsLabel(String label) =>
      !_removedLabels.contains(label.trim());

  /// 名字里带已移除媒介：榜单（短剧榜 / 听书榜）、分类频道（有声书）。
  static bool allowsBoardName(String name) => !_removedWords.any(name.contains);
}
