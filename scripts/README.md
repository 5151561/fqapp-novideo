# 构建与维护脚本

除单独注明工作目录外，下列命令从仓库根目录执行。脚本路径被 CI、Gradle 或测试引用；调整位置时同时更新调用方。

## 常用入口

| 脚本 | 用途 | 依赖与输出 |
| --- | --- | --- |
| [format_all.sh](format_all.sh) | 格式化 Dart 和 `scripts/` 中的 JavaScript；支持只检查与按改动范围执行 | Git、Node.js 22+、Dart、锁定的 Prettier；安装与范围见下文 |
| [verify_android_apk.py](verify_android_apk.py) | 检查 APK 签名、库、版本、资源及 16 KiB 对齐 | Python 3、Android Build-Tools；报告目录由参数指定 |
| [check_native_alignment.cjs](check_native_alignment.cjs) | 检查一个或多个 ELF 库的 LOAD 段对齐 | Node.js；只读取指定 `.so` |
| [check_line_budget.sh](check_line_budget.sh) | 仅供参考的源码行数报告，无固定上限，不判断通过/失败 | Bash、Python 3、Git；只读已跟踪源码，列出最大的 20 个文件；无预算更新操作，CI 不因此阻塞 |
| [prepare_core.cjs](prepare_core.cjs) | 按 App 版本列出核心成品路径（仅 Android arm64-v8a）；`--stage-android` 把它复制到 `jniLibs/arm64-v8a/` | Node.js；直接使用 `prebuilt/core/` 中的库 |
| [generate_app_icons.py](generate_app_icons.py) | 从品牌源图生成 Android 图标及应用 Logo | Python 3、Pillow ≥ 9.1；修改已提交图片，普通构建直接使用现有图片 |

## 成品准备

无需 Rust 工具链或私仓访问权限。公开仓构建直接使用 `prebuilt/core/` 中唯一的成品（Android arm64-v8a）：

```bash
flutter pub get --enforce-lockfile
node scripts/prepare_core.cjs --stage-android
```

Android Gradle 构建时会自动执行同样的复制，手动预备只在需要提前检查 `jniLibs` 时才用。仓内没有宿主（桌面）核心成品，因此不再有 Dart → FRB → 核心的宿主集成测试；核心行为由私仓测试覆盖，壳侧通过 APK 构建与设备验证确认。

FRB 生成的 `lib/src/rust/` 属于壳，仍随仓保留，不手改。接口变更由核心维护者同步绑定与成品，成品直接存放在 [prebuilt/core/](../prebuilt/core/)。

## 统一代码格式

首次安装使用 `npm ci --ignore-scripts`（只安装开发工具 Prettier，不影响 App 依赖），
并运行 `flutter pub get --enforce-lockfile`，使 Dart 格式器读到与包一致的语言版本。
CI 固定 Flutter 3.50.0 / Dart 3.14.0 和 Node.js 22；Prettier 3.10.0
由 `package.json` 与 `package-lock.json` 锁定。本地建议使用相同版本，入口会打印实际工具版本。

```bash
bash scripts/format_all.sh
bash scripts/format_all.sh --check
bash scripts/format_all.sh --since origin/master
bash scripts/format_all.sh --check --language dart
```

入口调用 `format_all.cjs`，可从任意工作目录调用；也可使用 `npm run format`、
`npm run format:check -- --since origin/master`。`--language` 可选
`all`、`dart`、`javascript`。`--since` 以指定引用与 HEAD 的
merge base 为起点，同时包含暂存、未暂存和未被 Git 忽略的新文件；删除文件不处理，
引用不存在则报错。文件按 NUL 分隔读取并分批传给工具，支持空格路径。
共享入口的工具准备或参数错误退出 2，检查发现格式问题退出 1，格式器自身错误也以非零
退出；成功（或增量范围内无匹配文件）退出 0。
全量范围为空时报错，所需工具会在写入前统一检查，脚本不会自行下载依赖。

首阶段范围遵循 [#326 的维护者说明](https://github.com/ch6vip/novel-sound/issues/326#issuecomment-6805536952)：

| 语言 | 文件范围 | 固定规则 |
| --- | --- | --- |
| Dart | `lib/`、`test/`、`integration_test/`、`scripts/` 中的 `.dart` | `analysis_options.yaml` 的 `formatter`：80 列、自动尾逗号 |
| JavaScript | `scripts/` 中的 `.js`、`.cjs`、`.mjs` | `.prettierrc.json`：80 列、2 空格、单引号、分号、尾逗号 |

`lib/src/rust/`、Dart 的 `.g.dart` / `.freezed.dart`、第三方代码、
构建目录及 Git 忽略的本地资料不在范围内。Rust 格式检查在私仓执行。
`.editorconfig` 与 `.gitattributes` 保持支持语言的缩进和 LF 换行一致；旧 Windows
工作区保留的 CRLF 也会被 `--check` 报告，格式化后统一为 LF。
Dart 原生格式器保留原换行，因此入口会额外检查，并在格式化成功后规范为 LF；
该步骤同样遵守增量范围和生成文件排除规则。
Kotlin/Java、Python、Shell 的自动格式化留待各自规则确定后扩展。

`.github/workflows/format.yml` 在 PR 与 master push 中检查本次改动的文件，并全量检查
已有 JavaScript 格式基线；手动触发检查该全量基线。
历史 Dart 格式随相关文件后续修改逐步收敛；当前全量 `--check` 可能报告已有差异，
本次工具接入不批量改写 Dart 或既有测试。CI 始终只检查，不写入、不自动提交格式修改。

## 常规验证

```bash
bash scripts/format_all.sh --check --language dart
flutter analyze --no-pub
flutter test --no-pub --concurrency=2
node --test test/build_rust_backend_scripts_test.cjs test/check_native_alignment_test.cjs test/check_so_freshness_test.cjs
python3 test/verify_android_apk_test.py
```

Android JVM 测试须在 `android/` 目录中执行：`./gradlew :app:testDebugUnitTest`。

## APK、诊断与资源

### 上游身份参数

`version_name`/`version_code`/UA 这类**设备注册**用的值改
`assets/config/config.json` 的 `upstream` 段、重新打包即可（缺省值与改动前一致）。范围仅限
设备注册：正文 / 目录 / 搜索端点的版本号由私仓核心实现维护，通用请求 UA
由核心的 `DEFAULT_USER_AGENT` 决定。`config.json` 随包发布，设备上的部署
副本每次启动都会被包内副本覆盖；身份在后端每次启动时重新读取，但要换配置仍需重新打包并重启
App。上游改的是签名算法或注册协议（逻辑）时同样要发版。

改的时候注意三点（细节见 `DEVELOPMENT.md`）：`version_name` 和 `version_code` 是同一个版本的两种
写法、无法互相推导，**必须一起写**，只写一个后端会当作配置错误拒绝启动；段内字段名写错
（`useragent` 而不是 `user_agent`）同样会让 `Config::load` 失败，不会被静默忽略；改了版本号后，
**用旧版本号注册的设备会在后端启动时退役**，不会继续被发出去。

### 番茄采集的本机转换

将应用导出的原始 ZIP 解包到独立目录后，可直接使用 Dart 转换为兼容本机备份格式的 JSON：

```bash
dart scripts/convert_fanqie_capture.dart <解包目录> <新输出文件.json> [目录响应缓存目录]
```

转换器与 Android 导入共用小说筛选、去重和章节 ID 匹配代码；输出包含书架和历史。
可选缓存目录中的 `<bookId>.json` 为现有 `/api/directory` 接口的完整响应。
没有目录时保留章节 ID，不猜章节序号；不会下载正文或访问账号。输出含个人阅读数据，请勿入库。

```bash
flutter build apk --release --target-platform android-arm64
python3 scripts/verify_android_apk.py --help
node scripts/check_native_alignment.cjs android/app/src/main/jniLibs/arm64-v8a/libfqapi_core.so
node scripts/prepare_core.cjs
python3 scripts/generate_app_icons.py
```

产物是单个 `build/app/outputs/flutter-apk/app-release.apk`；`build.gradle.kts` 用 `abiFilters` 固定 `arm64-v8a`，不要加 `--split-per-abi`。

APK 校验须传入 `--apk`、`--build-tools`、`--report-dir` 以及预期签名指纹，完整示例见本地
`docs/release-signing.md`（不入库）。只在没有正式签名材料的场景（fork、本地检视构建）才加
`--allow-unsigned`，此时报告里 `signature.signed` 为 `false`，其余检查照常执行。
`--help` 只显示参数，不算通过 APK 验证。

图标生成细节见 [品牌资源说明](../assets/branding/README.md)。诊断输出放在 `build/`；经用户验收的发布资料按版本存入 `release-archives/`。
