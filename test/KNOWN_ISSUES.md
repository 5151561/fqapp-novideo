# 测试侧已知问题（待产品逻辑修复）

记录于 2026-12-07，基于 `78ce8a76` 之后的测试基线清理。这里的条目都**不该在测试里绕过**，
要在 `lib/` 里修；修完后把对应测试的等待/断言收紧，并从本文件删掉。

## 一、顺带发现（没有红用例）

- 无动画翻页落位后，进度保存仍延后 250ms，与代码里「落位即保存」的注释不符。
- `lib/pages/reader/reader_page_content.dart:156` 的注释写「滚到顶后继续往下拉，把上一章接上」，
  代码只处理了 `overscroll > 0`（接下一章），上一章那半句没有实现。要么补实现，要么删注释。
- `lib/pages/library_backup_page.dart:91` 恢复预览出现在懒加载 `ListView` 的缓存范围之外时不会自动滚到可见。
- `lib/` 内无调用方的代码：`showGlassMenu`（`wenku_overlay.dart:98`）、`SearchNovelRow` /
  `SearchBookGridTile` / `BookCollectionSliver`。删的时候注意：`showGlassMenu` 还被
  `wenku_overlay_test.dart`、`app_ui_overlay_test.dart` 直接调用，`SearchNovelRow` 被
  `classic_search_result_row.dart:11` 的文档注释引用。
