import 'package:shared_preferences/shared_preferences.dart';

/// 漫画阅读器的偏好。目前只有阅读模式（翻页 / 条漫）。
///
/// 模式是阅读习惯，不跟某一本书走，所以是一个全局键：在任何一本漫画里切过一次，
/// 之后打开的漫画都沿用。
class ComicReaderPreferences {
  ComicReaderPreferences._();

  static const pagedModeKey = 'comic_reader_paged_mode';

  /// 没存过时用翻页模式：墨水屏上逐页翻比连续滚动干净。
  static const defaultPagedMode = true;

  /// 读不到（存储不可用、值损坏）时按默认处理，不让偏好挡住阅读。
  static Future<bool> loadPagedMode() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      return preferences.getBool(pagedModeKey) ?? defaultPagedMode;
    } catch (_) {
      return defaultPagedMode;
    }
  }

  /// 写不进去时本次打开仍按用户选的模式走，只是下次不记得。
  static Future<void> savePagedMode(bool paged) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(pagedModeKey, paged);
    } catch (_) {
      // 见上：偏好丢了不影响当前阅读。
    }
  }
}
