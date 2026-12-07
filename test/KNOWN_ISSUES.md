# 测试侧已知问题（待产品逻辑修复）

记录于 2026-12-07，基于 `78ce8a76` 之后的测试基线清理。这里的条目都**不该在测试里绕过**，
要在 `lib/` 里修；修完后把对应测试的等待/断言收紧，并从本文件删掉。

## 一、偶发失败（1 处，共 2 条用例）

全量并发跑时偶发，单文件跑稳定通过。**清理时没能复现**。失败频次来自清理前的 16 次全量运行。

| 测试 | 频次 | 失败现象 |
|------|------|----------|
| `reader_shuqi_encrypted_cache_test.dart:175` `Shuqi reader persists eight plaintext chapters…`<br>`reader_shuqi_encrypted_cache_test.dart:318` `failed Shuqi chapter retries once…` | 3/16<br>1/16 | 阅读器首章正文迟迟不出现（`must finish loading the first cached chapter`） |

### 书旗阅读器首章加载：正文显示排在磁盘读写之后

失败点是 `test/reader_shuqi_encrypted_cache_test.dart` 的 `_pumpUntil`：用真实时钟轮询，
等首章正文出现，超时即红。目前只把等待上限放宽到约 6 秒（改完没有再跑过全量，不保证根治）。

读代码能确定的部分：

- 走真实 IO 的就是用例注入的 `chapterCache` 本身。它是 `_RealIoChapterCacheStore`
  （同文件 381 行），故意让 `read` / `write` / `saveBook` 落到真实 Hive 上，因为这组用例
  验的就是明文落盘。所以「让它可注入」不是出路。
- `lib/pages/reader/reader_page_chapter_loading.dart:652` 的 `_loadChapterText` 依次
  `await` 磁盘读 → （未命中时）取正文 → `_ensureCatalog()` → `_diskCache.write`，这些都在它
  返回正文之前。首次打开因此至少排在一次真实磁盘读和一次真实磁盘写之后；离线重开命中缓存时
  只有磁盘读。有没有别的路径更早把正文推给界面，没有逐一排查。

仍是推测的部分：全量并发下这几次 IO 是否真的慢到超出等待预算，没有打点确认过。

修复方向：取到正文就先显示，目录与正文的落盘放到后面（失败只影响离线缓存，不影响当前阅读）；
或者给首章加载一个可等待的完成信号，测试等信号而不是等时间。

### 已处理：入架反馈等 Hive 落盘（原 1–3）

`reader_shelf_test.dart`「漫画阅读器里可以直接加入书架」、`reader_classic_chrome_test.dart`
的两条入架用例、`detail_classic_test.dart` 的 `a real tap on 入架…` 原先都要拿真实时钟等
`await box.put` 落盘后才出现的提示和按钮状态。现在 `ShelfStore.toggleNow` 在落盘前就更新内存并
通知界面，提示同步弹出，三处测试改成点完推一帧断言。

落盘慢是不是当初偶发失败的原因始终没有复现确认，改完也没有跑过全量并发。这几条如果再红，
说明原因不在这里，需要重新查。

## 二、保留为红的用例（2 条，真实产品问题）

| 测试 | 问题 |
|------|------|
| `reader_pagination_test.dart:476` `paged reader fits Size(280.0, 600.0) at 2.0 scale`<br>`reader_page_test.dart:478` `appearance sheet fits a narrow screen with large text` | `lib/widgets/reader/reader_appearance_sheet.dart:362` 背景色板那一行 `Row` 在 280dp 宽 × 文字缩放 2.0 下溢出 19px（圆点直径下限 24 × 数量 > 可用宽度） |

## 三、顺带发现（没有红用例）

- 无动画翻页落位后，进度保存仍延后 250ms，与代码里「落位即保存」的注释不符。
- `lib/pages/reader/reader_page_content.dart:156` 的注释写「滚到顶后继续往下拉，把上一章接上」，
  代码只处理了 `overscroll > 0`（接下一章），上一章那半句没有实现。要么补实现，要么删注释。
- `lib/pages/library_backup_page.dart:91` 恢复预览出现在懒加载 `ListView` 的缓存范围之外时不会自动滚到可见。
- `lib/` 内无调用方的代码：`showGlassMenu`（`wenku_overlay.dart:98`）、`SearchNovelRow` /
  `SearchBookGridTile` / `BookCollectionSliver`。删的时候注意：`showGlassMenu` 还被
  `wenku_overlay_test.dart`、`app_ui_overlay_test.dart` 直接调用，`SearchNovelRow` 被
  `classic_search_result_row.dart:11` 的文档注释引用。
