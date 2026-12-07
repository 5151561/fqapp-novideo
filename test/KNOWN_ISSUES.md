# 测试侧已知问题（待产品逻辑修复）

记录于 2026-12-07，基于 `78ce8a76` 之后的测试基线清理。这里的条目都**不该在测试里绕过**，
要在 `lib/` 里修；修完后把对应测试的等待/断言收紧，并从本文件删掉。

## 一、偶发失败（4 处，共 6 条用例）

全量并发跑时偶发，单文件跑稳定通过。失败点都是「界面在等一次真实磁盘 IO 结束才给反馈」，
测试只能用真实时钟去等。本次只把测试里的等待上限放宽了（未复现、未验证能根治），根因在产品侧。

失败频次来自清理前的 16 次全量运行。

| # | 测试 | 频次 | 失败现象 |
|---|------|------|----------|
| 1 | `reader_shelf_test.dart:47` 「漫画阅读器里可以直接加入书架」 | 4/16 | 点入架后找不到「已加入书架」 |
| 2 | `reader_classic_chrome_test.dart:886` 「真实入口：缓存/章评/书签/设置/AI/入架」<br>`reader_classic_chrome_test.dart:550` 「经典入架提示替换旧提示并使用相同的顶部居中胶囊」 | 2/16<br>1/16 | 同上，入架提示没出现 |
| 3 | `detail_classic_test.dart:288` `a real tap on 入架 writes through the shared ShelfStore` | 3/16 | 点入架后按钮没变成「✓ 书架」 |
| 4 | `reader_shuqi_encrypted_cache_test.dart:175` `Shuqi reader persists eight plaintext chapters…`<br>`reader_shuqi_encrypted_cache_test.dart:318` `failed Shuqi chapter retries once…` | 3/16<br>1/16 | 阅读器首章正文迟迟不出现（`must finish loading the first cached chapter`） |

### 1–3：入架反馈被磁盘写入挡住

`lib/services/shelf_store.dart:144` 的 `toggle()`：

```dart
await box.put(key, _recordOf(item, DateTime.now()));  // 等落盘
_revision.value++;                                     // 之后才通知界面
return true;
```

`lib/ui/features/shelf/shelf_toggle.dart:33` 和 `lib/pages/detail_page.dart:273` 又在 `await toggle()`
之后才弹「已加入书架」/ 切按钮状态。Hive 的 `put` 是内存先更新、Future 等落盘才完成，所以
界面反馈的时延 = 一次磁盘写入的时延。测试机负载高时超过等待预算就红；真机上（墨水屏设备 eMMC 慢）
表现为点了入架、提示和按钮状态慢半拍。

修复方向：内存更新后立即 `_revision.value++` 并给出提示，落盘不挡界面反馈（落盘失败再回滚并提示）。
修完后这三处测试不再需要真实时钟轮询，可改回 `pump()` 一帧断言：

- `test/reader_shelf_test.dart` 的 `_settleShelfWrite`
- `test/reader_classic_chrome_test.dart` 的 `_settleShelfWrite`
- `test/detail_classic_test.dart` 里的 `tapAndSettle`

### 4：书旗阅读器首章加载等真实缓存 IO

`test/reader_shuqi_encrypted_cache_test.dart` 的 `_pumpUntil` 用真实时钟轮询首章正文。
阅读器打开 → 读加密章节缓存（真实文件 IO）→ 解密 → 排版，这条链路上没有可注入的时钟或
可等待的完成信号，测试只能猜时长。

修复方向：给阅读器首章加载暴露一个可等待的完成信号（或让缓存读取可注入），测试等信号而不是等时间。

## 二、保留为红的用例（3 条，真实产品问题）

| 测试 | 问题 |
|------|------|
| `reader_pagination_test.dart:476` `paged reader fits Size(280.0, 600.0) at 2.0 scale`<br>`reader_page_test.dart:478` `appearance sheet fits a narrow screen with large text` | `lib/widgets/reader/reader_appearance_sheet.dart:362` 背景色板那一行 `Row` 在 280dp 宽 × 文字缩放 2.0 下溢出 19px（圆点直径下限 24 × 数量 > 可用宽度） |
| `comic_reader_page_test.dart:91` `default provider fetches capability URLs and displays them` | 每张漫画图被下载 + 抖动处理两遍：`lib/widgets/comic/comic_image_tile.dart:112` 的 `_resolve()` 用 `createLocalImageConfiguration(context)`（size 为 null），而 161 行的 `Image(width/height: infinity)` 用的是另一个 size；`EinkImageKey` 含 configuration，两次解析缓存不命中 |

## 三、顺带发现（没有红用例）

- 无动画翻页落位后，进度保存仍延后 250ms，与代码里「落位即保存」的注释不符。
- `reader_page_content.dart` 里关于顶部越界回弹的注释已过时。
- `lib/pages/library_backup_page.dart:91` 恢复预览出现在懒加载 `ListView` 的缓存范围之外时不会自动滚到可见。
- 死代码：`showGlassMenu`（`wenku_overlay.dart:98`）、`SearchNovelRow` / `SearchBookGridTile` / `BookCollectionSliver`。

## 四、随旧界面一起失去覆盖的行为

删旧界面用例时，下面几条行为预期被改写或丢掉了，产品上要不要保留需要拍板：

- 漫画重新打开一律回到翻页模式，不恢复条漫模式和页内小数偏移。
- 360dp 手机（内容宽 328）书架为 2 列（经典界面的 3 列阈值是 360）。
- 「我的」页底部留白由 120 改为 96（`homeBottomClearance`）。
- 「书旗源下点分类会切回番茄」的用例已删（源切换由 `search_classic_ui_test` 覆盖）。
- 经典书架布局写入失败时的提示条没有用例覆盖了。
