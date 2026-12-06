import '../models/media_item.dart';

/// Prefer the stable episode identity; older entries only stored an index.
int? resumeEpisodeIndex(Map<String, dynamic>? saved, List<Chapter> episodes) {
  final id = saved?['episodeId'] ?? saved?['chapterId'];
  if (id is String && id.isNotEmpty) {
    final index = episodes.indexWhere((episode) => episode.itemId == id);
    return index < 0 ? null : index;
  }
  final index = saved?['episode'];
  if (index is! num ||
      !index.isFinite ||
      index != index.truncateToDouble() ||
      index < 0 ||
      index >= episodes.length ||
      !episodes[index.toInt()].hasKnownIndex) {
    return null;
  }
  return index.toInt();
}
