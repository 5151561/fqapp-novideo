/// 只保留书（小说/漫画/短篇）：短剧、漫剧、听书已从 App 中移除。
///
/// 上游接口（推荐流、搜索、榜单、番茄书架同步）以及旧版本存下的本地书架/
/// 历史仍可能带回这些类型，统一在展示和打开前按这里过滤掉。
class SupportedMedia {
  SupportedMedia._();

  static const _removedKinds = {'video', 'manju', 'audio'};

  static const _removedLabels = {'短剧', '漫剧', '视频', '有声漫画', '听书', '有声'};

  static bool allowsKind(String? kind) => !_removedKinds.contains(kind);

  static bool allowsLabel(String label) =>
      !_removedLabels.contains(label.trim());
}
