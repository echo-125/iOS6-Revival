# iOS6 Revival

> Native Objective-C / C applications, reusable Theos project templates, and real-device engineering notes for **jailbroken iPhone 4s (`iOS 6.1.3` / `armv7`)**.
>
> 面向 **已越狱 iPhone 4s（`iOS 6.1.3` / `armv7`）** 的原生 Objective-C / C 应用、可复用 Theos 脚手架模板与真机开发实战记录。

[中文说明](#zh) · [English](#en)

## Screenshots / 真机截图 (640×960)

| KumoneIOS6 — Playlists & 3×2 Grid / 歌单首页与宫格 | KumoneIOS6 — Now Playing / 正在播放与私人 FM |
| :-- | :-- |
| ![KumoneIOS6 Playlists](docs/screenshots/IMG_0153.PNG) | ![KumoneIOS6 Now Playing](docs/screenshots/IMG_0154.PNG) |

| KumoneIOS6 — Bilingual Lyrics / 双语滚动歌词 | MyWeather — Live Weather & 24h Curve / 实时天气与 24 小时曲线 |
| :-- | :-- |
| ![KumoneIOS6 Lyrics](docs/screenshots/IMG_0155.PNG) | ![MyWeather Live](docs/screenshots/IMG_0156.PNG) |

---

<a id="zh"></a>

## 中文版

仓库包含**两个已上真机验证的完整原生应用**、一个可复用的脚手架模板，以及在经典 iOS 6 设备上做原生开发的完整方法学文档。

> iOS 6 上不存在 Swift / SwiftUI / Flutter / React Native 运行时；本项目全部采用 Objective-C / C / C++。
> 设备内置命令行 OpenSSL 为 `0.9.8zg`（不支持 TLS 1.2，现代 Cloudflare 等严格 HTTPS 站点易握手失败），因此 [WeatherIOS6](WeatherIOS6/) 采用纯 HTTP 数据源以保证最大兼容性；而 [kumone-ios6](kumone-ios6/) 通过系统 `NSURLConnection`（CFNetwork / SecureTransport）实测可直接直连 `interface.music.163.com` HTTPS 接口。

### 项目一览

| 项目 | 可执行文件 / Bundle ID | URL Scheme | 状态 | 简介 |
| :--- | :--- | :--- | :--- | :--- |
| [LegacyNetworkKit](LegacyNetworkKit/) | 静态库 | — | 已上真机，21 项验收全通 | **现代 HTTPS 网络库**。自带 OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2 静态链接，绕开 iOS 6 只支持 TLS 1.0 的系统栈。TLS 错误细分、手动重定向、断点续传、SSE 流式 |
| [lumone-ios6](lumone-ios6/) | `LumoneIOS6` / `com.lumone.ios6` | `lmone://` | **v2.0.0 已封版装机**，`suite=all` 140/140、门禁全绿 | **网易云音乐客户端**。本地回环音频代理（`127.0.0.1`）解决 iOS 6 无法直连现代 TLS CDN；单播放器复用切歌（8.13 ms）；三源解锁 + RTC 音乐闹钟（含 `LumoneAlarmHook.dylib`）。Obsidian Studio 暗夜 UI |
| [WeatherIOS6](WeatherIOS6/) | `MyWeather` / `com.you.myweather` | `myweather://` | 已上真机，62 项自测全通 | 天气 App。**6 个 HTTPS 数据源**（Open-Meteo / 中国天气网 / MET Norway / wttr.in / NWS）、多城市管理、日出日落弧线、24h / 7 日温度曲线 |
| [kumone-ios6](kumone-ios6/) | `KumoneIOS6` / `com.kumone.ios6` | `kumone://` | 已上真机，v1.3.1 全量回归 68/68 通过 | 独立直连网易云音乐客户端（`eapi` AES-128-ECB + 二维码扫码登录）。双 `AVPlayer` 待命预加载、个人云盘、本地曲库三层歌词、睡眠定时与熄屏 RTC 音乐闹钟（含 `KumoneAlarmHook.dylib`）。Lumone 的前身，与 Lumone 同机共存 |
| [templates/project](templates/project/) | `APPNAME` 占位 | — | 模板 | 新项目脚手架模板，配合 [scripts/new-project.sh](scripts/new-project.sh) 使用 |

### 环境要求

构建环境基于 **Windows + WSL2 (`Ubuntu-26.04-LTS`)**：

- Theos（`/root/theos`）、`iPhoneOS6.1.sdk`、`clang 11.1.0`（L1ghtmann/llvm-project）
- `otool`、`ldid`、`dm.pl`，以及 `sshpass dpkg-deb fakeroot xmllint curl git unzip zip make`
- 一台已越狱、安装 OpenSSH 的 iPhone 4s（iOS 6.1.3）

> **LegacyNetworkKit 的依赖库需在 WSL 原生 ext4 编译**（`~/lnk-build`），不要放
> `/mnt/d` —— DrvFS 的 0777 权限会让 OpenSSL 的打包流程失败。只把 `.a` 和头文件
> 拷回工作区。详见 [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md)。

从零搭建工具链与真机测试方法的权威步骤见 [skill-ios6-jailbreak-app.md](skill-ios6-jailbreak-app.md)（876 行 / 11 节）。

### 快速开始

#### 1. 新增项目

```bash
bash scripts/new-project.sh MyApp com.you.myapp
```

脚手架会在 `MyApp/` 下生成 `Makefile`、`control`、`main.m`、`AppDelegate`、`RootViewController`、`Resources`、`scripts` 等完整骨架。项目名须为纯 ASCII 字母数字，并将成为 `.app` 目录名与可执行文件名。

#### 2. 构建与门禁验证

每个工程的 `Makefile` 均强制开启以下 4 条 iOS 6 编译与打包门禁（缺一不可）：

```makefile
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S                 # SHA-1 代码签名，否则内核 Killed: 9
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip        # iOS 6 Cydia dpkg 仅支持 gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh  # 适配 WSL DrvFS 0777 权限
```

```bash
cd WeatherIOS6   # 或 cd kumone-ios6
bash scripts/build.sh
bash scripts/verify.sh
```

`verify.sh` 需确认五项全绿：`ARM V7`、`LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1`、`Hash choices=sha1`、禁用 iOS 7+ 符号全 `0`、`.deb` 为 `gzip` 压缩（注意仅以从 `.deb` 解包出的二进制签名结果为准）。

#### 3. 部署到真机

```bash
export DEVICE_IP=192.168.1.x   # 替换为设备局域网 IP
export DEVICE_PW=alpine        # 替换为设备 root 密码
bash scripts/dev.sh            # WeatherIOS6: 增量热替换可执行文件
# 或使用完整 .deb 部署：
bash scripts/deploy.sh         # kumone-ios6: 安装 App + KumoneAlarmHook.dylib
```

说明：
- iOS 6 OpenSSH 需指定 `-o KexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 -o HostKeyAlgorithms=+ssh-rsa` 与 `ConnectTimeout=25`，且 `scp` 必须带 `-O`（传统协议）；
- `uiopen` 需在设备**亮屏解锁**状态下触发；
- 修改 `Info.plist`、图标、新增资源或安装/更新 `KumoneAlarmHook.dylib` 后，必须走完整 `.deb` 安装并执行 `su mobile -c /usr/bin/uicache`（插件首次装入需 Respring 一次）。

#### 4. 真机自测机制

iOS 6.1.3 真机无法运行 XCUITest / instruments，项目采用「App 内置测试跑者」模式：

1. **触发器**：冷启动读取 `/var/mobile/<app>_autotest.trigger`（或特定 URL Scheme）；
2. **断言**：记录 `PASS` / `FAIL`，汇总 `summary: checks=N failures=0` 与 `autotest: DONE`；
3. **宿主驱动**：通过 `scripts/autotest.sh` 下发 trigger、拉起 App、轮询日志回传校验，并比对 `CrashReporter`。

> 说明：`kumone-ios6` 正式版默认开启测试代码剥离（`ENABLE_AUTOTEST=0`），仅当传 `ENABLE_AUTOTEST=1 bash scripts/build.sh` 时编入自测套件。

### 目录结构

```text
.
├── README.md                       ← 本文件（中英双语）
├── skill-ios6-jailbreak-app.md     ← 从零到真机的开发方法学权威文档（876 行）
├── scripts/new-project.sh          ← 新项目脚手架生成器
├── templates/project/              ← 新项目模板骨架
├── LegacyNetworkKit/               ← 现代 HTTPS 网络库（给 iOS 6 用）
│   ├── README.md                   ← 接口、TLS 策略、构建四个坑
│   ├── REPORT.md                   ← P0–P4 实施报告与 21 项验收数据
│   ├── THIRD_PARTY_NOTICES.txt     ← 第三方许可证声明
│   ├── include/ src/               ← 公开头文件与实现
│   ├── prebuilt/lib/armv7/         ← OpenSSL + curl + zlib 静态库
│   ├── resources/ca-bundle.crt     ← 根证书（运行时资源）
│   ├── scripts/                    ← 可复现构建脚本
│   └── LegacyNetworkKit.mk         ← 一键接入片段
├── WeatherIOS6/                    ← 天气 App（MyWeather），6 个 HTTPS 数据源
│   └── README.md                   ← 数据源表、自测模式、迁移要点
├── lumone-ios6/                    ← 网易云音乐客户端（v2.0.0 封版）+ 熄屏闹钟插件
│   ├── README.md                   ← 架构、硬门禁实测、图标管线、构建与部署
│   ├── ACCEPTANCE.md               ← 总验收与上线交接（P4/P5/P6 + 封版轮）
│   ├── Sources/                    ← App / Providers / Media / Library / Lyrics / Alarm / UI
│   ├── Resources/                  ← 四档 App 图标 + UI 矢量图标 + CA 证书 + 闹铃
│   ├── tweak/                      ← LumoneAlarmHook.dylib（SpringBoard 插件）
│   └── scripts/                    ← build / verify / ui_gate / autotest / make_app_icon
├── kumone-ios6/                    ← 网易云音乐独立客户端 + 熄屏闹钟插件（Lumone 前身）
│   ├── README.md                   ← kumone-ios6 专项架构、构建与部署说明
│   ├── Sources/                    ← Models / Core / UI / Debug
│   └── tweak/                      ← KumoneAlarmHook.dylib（SpringBoard 插件）
├── docs/screenshots/               ← README 展示用真机截图
└── .gitignore                      ← 忽略构建缓存、安装包与本地运行日志
```

### 文档与组件说明

- [skill-ios6-jailbreak-app.md](skill-ios6-jailbreak-app.md) — 工具链搭建、iOS 6 ABI/UI 限制与真机自动化自测方法学
- [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md) — 现代 HTTPS 库的接口、TLS 校验策略与依赖构建的四个坑
- [LegacyNetworkKit/REPORT.md](LegacyNetworkKit/REPORT.md) — P0–P4 实施报告：体积数据、真机验收、已知局限
- [WeatherIOS6/README.md](WeatherIOS6/README.md) — 6 个数据源对照表、`net:<idx>` 自测模式、NSURLConnection 迁移要点
- [lumone-ios6/README.md](lumone-ios6/README.md) — 音频代理架构、硬门禁实测值、图标生成管线、构建与部署
- [lumone-ios6/ACCEPTANCE.md](lumone-ios6/ACCEPTANCE.md) — 封版验收：装机状态、P0 回归断言表、遗留局限、提交清单
- [kumone-ios6/README.md](kumone-ios6/README.md) — 网易云音乐客户端直连、双 `AVPlayer` 预载与 RTC 音乐闹钟详情
- **第三方组件**：天气图标 [meteocons](https://github.com/basmilius/meteocons)（Bas Milius，MIT）仅用于本地预览缓存目录 `WeatherIOS6/evidence/`（已被 `.gitignore` 排除，不随源码仓库分发）；LegacyNetworkKit 内含 OpenSSL(Apache-2.0) / curl(MIT 类) / zlib / Mozilla CA bundle(MPL-2.0)，详见其 `THIRD_PARTY_NOTICES.txt`；其余代码均为原创。
- **开源许可**：待定 —— 具体开源许可证由维护者后续确定。

### 仓库状态

- 远程：`https://github.com/echo-125/iOS6-Revival.git`（`origin/main`）
- 本地 `main` 领先远程 **54 个提交**、落后 0，尚未推送。
- 与远程相比：新增 305 个文件（`lumone-ios6/` 226、`MorningHubIOS6/` 76、`LegacyNetworkKit/` 3）、删除 20（`LNKPoC/`）、修改 10。
- 查看差异：`python scripts/remote_diff.py`

---

<a id="en"></a>

## English

This repository hosts **two device-verified native iOS 6 applications**, a modern HTTPS networking library, a reusable Theos project scaffold, and practical engineering documentation for developing modern-feeling apps on classic 32-bit hardware.

> No Swift, SwiftUI, Flutter, or React Native runtime exists on iOS 6; everything here is written in Objective-C / C / C++.
> The device ships OpenSSL `0.9.8zg` (no TLS 1.2), so modern strict HTTPS endpoints fail handshake — verified: `api.met.no`, `wttr.in`, `api.weather.gov` and `api.open-meteo.com` all answer `tlsv1 alert protocol version` to the system stack.
> [LegacyNetworkKit](LegacyNetworkKit/) solves this by statically linking its own OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2. Both applications above now use it, and all four hosts work through it.

### Projects

| Project | Executable / Bundle ID | URL Scheme | Status | Summary |
| :--- | :--- | :--- | :--- | :--- |
| [LegacyNetworkKit](LegacyNetworkKit/) | static library | — | Verified on device (21/21 checks passed) | **Modern HTTPS library**. Self-contained OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2, statically linked to bypass the TLS 1.0-only system stack. Refined TLS error classification, manual redirects, resume downloads, SSE streaming |
| [lumone-ios6](lumone-ios6/) | `LumoneIOS6` / `com.lumone.ios6` | `lmone://` | **v2.0.0 sealed & installed**, `suite=all` 140/140, all gates green | **NetEase Cloud Music client**. A loopback audio proxy (`127.0.0.1`) bridges iOS 6 to modern-TLS CDNs; single-reused-`AVPlayer` track switching (8.13 ms); 3-source unlock + RTC music alarm (`LumoneAlarmHook.dylib`). Obsidian Studio dark UI |
| [WeatherIOS6](WeatherIOS6/) | `MyWeather` / `com.you.myweather` | `myweather://` | Verified on device (62/62 checks passed) | Native weather app with **6 HTTPS sources** (Open-Meteo / Weather China / MET Norway / wttr.in / NWS), multi-city management, sunrise/sunset arc, 24h & 7-day temperature curves |
| [kumone-ios6](kumone-ios6/) | `KumoneIOS6` / `com.kumone.ios6` | `kumone://` | Verified on device (`v1.3.1`, 68/68 checks passed) | Standalone direct-connect NetEase Cloud Music client (`eapi` AES-128-ECB + QR login) with dual-`AVPlayer` standby preloading, Cloud Disk, 3-tier local lyrics, sleep timer, and screen-off RTC Music Alarm (`KumoneAlarmHook.dylib`). Predecessor of Lumone; coexists with it |
| [templates/project](templates/project/) | `APPNAME` placeholder | — | Template | Project scaffold used by [scripts/new-project.sh](scripts/new-project.sh) |

### Requirements

Builds run inside **Windows + WSL2 (`Ubuntu-26.04-LTS`)**:

- Theos (`/root/theos`), `iPhoneOS6.1.sdk`, and `clang 11.1.0` (`L1ghtmann/llvm-project` toolchain)
- `otool`, `ldid`, `dm.pl`, `sshpass`, `dpkg-deb`, `fakeroot`, `xmllint`, `curl`, `git`, `unzip`, `zip`, `make`
- A jailbroken iPhone 4s (`iOS 6.1.3`) with OpenSSH installed

> **LegacyNetworkKit's dependencies must be built on native ext4** (e.g. `~/lnk-build`), never under `/mnt/d` — DrvFS reports 0777 permissions, which breaks OpenSSL's packaging step. Only the `.a` files and headers are copied back into the workspace. See [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md).

See [skill-ios6-jailbreak-app.md](skill-ios6-jailbreak-app.md) for the complete toolchain setup and verification methodology.

### Quick Start

#### 1. Scaffold a New Project

```bash
bash scripts/new-project.sh MyApp com.you.myapp
```

This generates a complete project skeleton under `MyApp/` (`Makefile`, `control`, `main.m`, `AppDelegate`, `RootViewController`, `Resources`, and `scripts`). The project name must be alphanumeric ASCII and becomes both the `.app` bundle name and executable name.

#### 2. Build & Gate Verification

Every project enforces four mandatory iOS 6 build rules in its `Makefile`:

```makefile
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S                 # Required; SHA-256 fails with Killed: 9
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip        # iOS 6 Cydia dpkg rejects xz/zstd
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh  # Normalizes WSL DrvFS 0777 permissions
```

```bash
cd WeatherIOS6   # or cd kumone-ios6
bash scripts/build.sh
bash scripts/verify.sh
```

`verify.sh` extracts the built `.deb` and verifies: `ARM V7`, `LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1`, `Hash choices=sha1`, zero forbidden iOS 7+ symbols, and `gzip` `.deb` compression. (Always inspect the binary extracted from `.deb`, as `.theos/obj/` binaries are unsigned.)

#### 3. Deploy to Device

```bash
export DEVICE_IP=192.168.1.x   # Your iPhone 4s LAN IP
export DEVICE_PW=alpine        # Root SSH password
bash scripts/dev.sh            # WeatherIOS6: incremental binary hot-swap
# Or full .deb deployment:
bash scripts/deploy.sh         # kumone-ios6: installs App + KumoneAlarmHook.dylib
```

Notes:
- Legacy iOS 6 OpenSSH requires `-o KexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 -o HostKeyAlgorithms=+ssh-rsa`, `ConnectTimeout=25`, and `scp -O` (legacy protocol).
- `uiopen` only launches foreground UI while the screen is awake and unlocked.
- Changes to `Info.plist`, icons, resources, or `KumoneAlarmHook.dylib` require a full `.deb` install (`dpkg -i` + `su mobile -c /usr/bin/uicache`; respring once after first installing or updating the MobileSubstrate tweak).

#### 4. On-Device Self-Testing

Because XCUITest and modern `instruments` do not run on iOS 6.1.3, each app embeds a lightweight self-test runner driven from the host via `scripts/autotest.sh`:

1. Writes a test mode trigger under `/var/mobile/` and launches the app via `uiopen`.
2. App executes UI/audio/persistence assertions and writes `summary: checks=N failures=0` and `autotest: DONE`.
3. Host polls the app log and verifies zero new entries in `/var/mobile/Library/Logs/CrashReporter`.

> Note: `kumone-ios6` strips all test code (`KMM3Autotest`) by default (`ENABLE_AUTOTEST=0`); pass `ENABLE_AUTOTEST=1 bash scripts/build.sh` when building for automated regression runs.

### Repository Layout

```text
.
├── README.md                       ← Bilingual overview (this file)
├── skill-ios6-jailbreak-app.md     ← End-to-end iOS 6 toolchain & testing guide
├── scripts/new-project.sh          ← New project generator
├── templates/project/              ← Reusable iOS 6 project template
├── LegacyNetworkKit/               ← Modern HTTPS library for iOS 6
│   ├── README.md                   ← API, TLS policy, four build pitfalls
│   ├── REPORT.md                   ← P0–P4 implementation report, 21 device checks
│   ├── THIRD_PARTY_NOTICES.txt     ← License notices
│   ├── include/ src/               ← Public headers and implementation
│   ├── prebuilt/lib/armv7/         ← OpenSSL + curl + zlib static archives
│   ├── resources/ca-bundle.crt     ← Root bundle (runtime resource)
│   ├── scripts/                    ← Reproducible build scripts
│   └── LegacyNetworkKit.mk         ← One-line integration fragment
├── WeatherIOS6/                    ← Native weather app (MyWeather), 6 HTTPS sources
│   └── README.md                   ← Source table, test modes, migration notes
├── lumone-ios6/                    ← NetEase Cloud Music client (v2.0.0, sealed) + alarm tweak
│   ├── README.md                   ← Architecture, gate numbers, icon pipeline, build & deploy
│   ├── ACCEPTANCE.md               ← Release acceptance: install state, P0 assertions, limits
│   ├── Sources/                    ← App / Providers / Media / Library / Lyrics / Alarm / UI
│   ├── Resources/                  ← 4 icon sizes + UI vector icons + CA bundle + alarm sound
│   ├── tweak/                      ← LumoneAlarmHook.dylib (SpringBoard hook)
│   └── scripts/                    ← build / verify / ui_gate / autotest / make_app_icon
├── kumone-ios6/                    ← Standalone NetEase Cloud Music client + alarm tweak (predecessor)
│   ├── README.md                   ← kumone-ios6 architecture, build & deploy guide
│   ├── Sources/                    ← Models / Core / UI / Debug
│   └── tweak/                      ← KumoneAlarmHook.dylib (SpringBoard hook)
├── docs/screenshots/               ← Real-device screenshots
└── .gitignore                      ← Excludes build caches, packages, and local logs
```

### Docs & Licensing

- [skill-ios6-jailbreak-app.md](skill-ios6-jailbreak-app.md) — Toolchain setup, iOS 6 API/UI constraints, and on-device testing methodology
- [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md) — API, TLS verification policy, and the four dependency-build pitfalls
- [LegacyNetworkKit/REPORT.md](LegacyNetworkKit/REPORT.md) — Sizes, device acceptance results, known limits
- [WeatherIOS6/README.md](WeatherIOS6/README.md) — Six-source comparison, `net:<idx>` test mode, NSURLConnection migration notes
- [lumone-ios6/README.md](lumone-ios6/README.md) — Audio-proxy architecture, measured gate numbers, icon pipeline, build & deploy
- [lumone-ios6/ACCEPTANCE.md](lumone-ios6/ACCEPTANCE.md) — Release acceptance: install state, P0 regression table, known limits, commit log
- [kumone-ios6/README.md](kumone-ios6/README.md) — Direct-connect engine, dual-`AVPlayer` preloading, and RTC Music Alarm details
- **Third-Party Assets**: Weather icons by [meteocons](https://github.com/basmilius/meteocons) (Bas Milius, MIT) were only used in local preview/evidence folders (`WeatherIOS6/evidence/`), which are excluded by `.gitignore`. All remaining code is original.
- **License**: TBD — to be selected by the maintainer.

---

*Built as a practical log of writing native software for classic iOS 6 hardware. Hopefully these notes save you a few late nights.*
