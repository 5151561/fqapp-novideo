import '../models/media_item.dart';

/// Where a saved history entry resumes in [chapters]: by the stable chapter id
/// when the entry has one, otherwise by its stored index.
int? resumeChapterIndex(Map<String, dynamic>? saved, List<Chapter> chapters) {
  final id = saved?['chapterId'];
  if (id is String && id.isNotEmpty) {
    final index = chapters.indexWhere((chapter) => chapter.itemId == id);
    return index < 0 ? null : index;
  }
  final index = saved?['episode'];
  if (index is! num ||
      !index.isFinite ||
      index != index.truncateToDouble() ||
      index < 0 ||
      index >= chapters.length) {
    return null;
  }
  return index.toInt();
}
