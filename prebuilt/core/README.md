# 预编译核心：1.0.207+212

本目录是公开仓构建使用的核心成品来源。六个库、`manifest.json` 和 `SHA256SUMS` 原样取自私仓 `ch6vip/novel-core` 的 Release `core-v1.0.207+212`，不需要私仓访问权限即可构建 App 或 fork。

| 来源 | 值 |
| --- | --- |
| App 版本（`pubspec.yaml`） | `1.0.207+212` |
| 核心提交 | `6a46130f7a3878779e993efd5b5c0c9e1c96d0e9` |
| 构建工作流 run | `46804943290` |
| 对应公开仓提交 | `11f463a99b486b339192e5cdc8b9ff55d6ab5850` |
| 导入的核心 tree | `f48210889ecb28ff3468eb8e56e21097d5e9d24d` |
| Flutter Rust Bridge | `2.13.0` |

| 文件平台后缀 | 打包后位置 |
| --- | --- |
| `android-arm64.so` | Android ARM64 `libfqapi_core.so` |
| `android-armv7.so` | Android armeabi-v7a `libfqapi_core.so` |
| `windows-x64.dll` | Windows 可执行文件旁 `fqapi_core.dll` |
| `linux-x86_64.so` | Linux bundle 的 `lib/libfqapi_core.so` |
| `macos-arm64.dylib` / `macos-x86_64.dylib` | 对应架构 App 的 `Contents/Frameworks/libfqapi_core.dylib` |

完整文件名均为 `fqapi_core-1.0.207+212-<平台后缀>`。Android 两个成品的 ELF LOAD 对齐均为 16 KiB。本批不含 iOS 成品。

构建前运行 `node scripts/check_so_freshness.cjs`，核对六个平台的 SHA256、文件大小、App 版本及 FRB 版本。Android Gradle 会校验并复制到被忽略的 `jniLibs`；桌面打包脚本校验后按运行时名称安装。不得手改清单以掩盖成品不匹配。

更新成品时，维护者从私仓对应 App 版本的 Release 一起替换六库和两份原始清单，核验 Release digest、清单与落盘 SHA256 一致，并在同一个 PR 更新本文件的提交、版本和构建来源。公开 CI 只消费仓内成品，不登录或下载私仓内容。不要为迁移调整 App 版本号。

App 本体以 GPL-3.0 开源；本目录的核心以预编译二进制随仓分发，核心源码不公开。此说明不替代第三方组件的许可与署名。
