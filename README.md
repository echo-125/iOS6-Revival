# iOS6 Revival

> Native Objective-C / C applications, a reusable modern-TLS network library, Theos project templates, and real-device engineering notes for **jailbroken iPhone 4s (`iOS 6.1.3` / `armv7`)**.
>
> 面向 **已越狱 iPhone 4s（`iOS 6.1.3` / `armv7`）** 的原生 Objective-C / C 应用矩阵、现代 HTTPS 网络底座、可复用 Theos 脚手架与真机工程手册。

[中文说明](#zh) · [English](#en) · [文档索引](docs/README.md) · [Agent 协作规范](agent.md)

## Screenshots / 真机截图

| RetroRadio — 4 Landscape Skins / 四款横屏拟物机壳 | RetroRadio — Full-Canvas Map & 3-Detent Sheet / 全幅电波地图与三档抽屉 |
| :--: | :--: |
| ![RetroRadio Landscape Skins](RetroRadio-ios6/assets/landscape_skins_composite.png) | ![RetroRadio Wave Map & 3-Detent Sheet](RetroRadio-ios6/assets/sheet_3states_composite.png) |

| KumoneIOS6 — Playlists & 3×2 Grid / 歌单首页与宫格 | MyWeather — Live Weather & 24h Curve / 实时天气与 24 小时曲线 |
| :--: | :--: |
| ![KumoneIOS6 Playlists](docs/IMG_0153.PNG) | ![MyWeather Live](docs/IMG_0156.PNG) |

---

<a id="zh"></a>

## 中文版

### 项目简介

**iOS6 Revival** 是一个面向老旧越狱设备（iPhone 4s / `iOS 6.1.3` / `armv7` / 512 MB RAM）的原生应用 Monorepo：底层提供跨项目复用的现代 TLS 网络底座、Theos 脚手架与工程手册；上层包含 **6 个已上真机验证的独立原生应用**，彼此隔离、可独立构建与封版。

- iOS 6 上不存在 Swift / SwiftUI / Flutter / React Native 运行时，全部代码采用 **Objective-C / C / C++** 编写。
- 系统内置 OpenSSL `0.9.8zg` 不支持 TLS 1.2，无法直连现代 HTTPS 站点；[LegacyNetworkKit](LegacyNetworkKit/) 通过静态链接 **OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2** 解决这一根本瓶颈。

### 架构与应用矩阵

#### 底层公共基座

| 组件 | 角色 | 状态与约束 |
| :--- | :--- | :--- |
| [LegacyNetworkKit](LegacyNetworkKit/) | 现代 TLS/HTTP 静态网络库（OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2），支持 TLS 错误细分、手动重定向、断点续传、流式与 SSE | **冻结基线 `eb85009`**；真机核心与集成验证通过；变更需单独评估并全量回归所有接入 App |
| [templates/project](templates/project/) | iOS 6 Theos 工程脚手架模板（`APPNAME` 占位） | 配合 [scripts/new-project.sh](scripts/new-project.sh) 生成骨架，内置 iOS 6 编译与打包硬门禁 |
| [scripts/](scripts/) | 跨项目通用脚本：`new-project.sh`、`remote_diff.py`、`check_md_links.py`、`check_lnk_scripts.sh` | 不含硬编码设备地址或凭据 |
| [docs/](docs/) | 跨项目方法学、工具链指南与老机型工程手册 | 索引见 [docs/README.md](docs/README.md) |

#### 上层独立应用矩阵

| 应用 | 定位 | 当前版本 / Tag | 核心亮点 | LNK 依赖 |
| :--- | :--- | :--- | :--- | :---: |
| [PiliPlus-ios6](PiliPlus-ios6/) | 原生 B 站客户端（旗舰参考实现） | **v1.4.3**（`v1.4.3`） | 点播 MP4 + 只读 HLS 直播双回环代理、卡片化搜索、24 MB 视频 RAM LRU 与 48 MB 图片池、数据分区软链修复图标圆角 | 是（`eb85009`） |
| [MorningHubIOS6](MorningHubIOS6/) | 科技早报闹钟与资讯监控 | **v1.3.0**（前版 tag `morninghub-ios6-v1.2.2-sealed`） | 4-Tab 浅色原生 UI、纯 C `quirc` 扫码导入配置、全局迷你播放条、云主机/Docker 监控、床头滑动调光、launchd 锁屏自动播报 | 是（App + `mh_alarmd`） |
| [lumone-ios6](lumone-ios6/) | 网易云音乐客户端与音乐闹钟 | **v2.0.0**（已封版） | Obsidian Studio 暗夜 UI、本地回环音频代理、RTC 音乐闹钟（`LumoneAlarmHook.dylib`），与 Kumone 共存 | 是 |
| [kumone-ios6](kumone-ios6/) | 独立直连网易云客户端与闹钟 | **v1.3.1** | 系统 `NSURLConnection` + 自研 `eapi` 直连、双 `AVPlayer` 预载、云盘、三层歌词、RTC 闹钟 | 否 |
| [RetroRadio-ios6](RetroRadio-ios6/) | iOS 6 拟物网络收音机 | **v1.2.1**（`retroradio-ios6-v1.2.1-sealed`） | 全幅 3× 超采样电波地图 + 三档滑盖抽屉、独立卡带盲盒、胡桃木电波滚轮、4 款横屏机壳、1,479 华语 + 全球快流目录 | 是（TLS + HLS 中继） |
| [WeatherIOS6](WeatherIOS6/) | 原生天气 App（`MyWeather`） | **0.0.1** | 多外部 HTTPS 天气源自动切换、24 小时曲线、极简原生界面 | 是 |

> **`PiliPlus-ios6` 参考实现亮点**：
> - 双回环代理：点播 MP4（完整 206 续流、多候选容灾）与只读直播 HLS（`.m3u8` 实时重写、滑动窗口、`.ts` 零落盘直通）共存。
> - 系统化性能收口：控制面/点播/直播通道隔离，24 MB 视频 RAM LRU + 2 MB 头部预取，48 MB 图片池与后台 ImageIO 解码。
> - 双模式门禁：`ENABLE_AUTOTEST=0/1` 物理隔离，正式包零测试代码，覆盖架构/签名/禁用符号/图标尺寸/版本一致性检查。
> - 反向沉淀：将 `CURLSH` 递归锁仅共享 DNS、回调清理、日志轮转与图标缓存失效固化为跨项目规范。详见 [PiliPlus-ios6/docs/](PiliPlus-ios6/docs/) 与 [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md)。

#### 依赖关系与目录隔离

```text
底层公共基座
  LegacyNetworkKit (eb85009) ──静态链接──┬──> PiliPlus-ios6    (v1.4.3)
  templates/project + scripts/           ├──> MorningHubIOS6   (v1.3.0)
  docs/ (方法学 + 工程手册)              ├──> lumone-ios6      (v2.0.0)
                                         ├──> RetroRadio-ios6  (v1.2.1)
                                         └──> WeatherIOS6      (0.0.1)
  kumone-ios6 (v1.3.1) ── 系统 NSURLConnection + eapi（不接 LNK）
```

```text
.
├── README.md                       ← 本文件（中英双语总览）
├── agent.md                        ← 仓库协作、提交洁净红线与构建门禁规范
├── docs/                           ← 跨项目方法学、工具链指南、工程手册与展示截图
├── scripts/                        ← 通用工程脚本（脚手架、远端差异、链接校验）
├── templates/project/              ← 新 iOS 6 App 的 Theos 模板骨架
├── LegacyNetworkKit/               ← 现代 HTTPS 网络底座（冻结 eb85009）
├── PiliPlus-ios6/                  ← 原生 B 站客户端（v1.4.3）
├── MorningHubIOS6/                 ← 科技早报闹钟与监控（v1.3.0）
├── lumone-ios6/                    ← 网易云音乐客户端 + 闹钟（v2.0.0）
├── kumone-ios6/                    ← 直连网易云客户端 + 闹钟（v1.3.1）
├── RetroRadio-ios6/                ← 拟物网络收音机（v1.2.1，含 assets/ 展示图）
├── WeatherIOS6/                    ← 原生天气 App（0.0.1）
└── .gitignore                      ← 忽略构建缓存、安装包、证据日志、过程文档与凭据
```

- **一项目一目录**：每个子项目独立维护源码、资源、构建与验证脚本，互不越界修改。
- **底座冻结**：`LegacyNetworkKit` 保持 `eb85009` 基线；升级须单独立项并全量回归。
- **洁净仓库规则**：构建缓存（`.theos/`）、安装包（`packages/`、`*.deb`、`*.ipa`）、测试证据（`evidence/`）、过程文档与本地凭据（`.mh_secrets`）一律不入库，详见 [agent.md](agent.md)。

### 底层网络底座与快速构建

#### 环境要求

构建环境基于 **Windows + WSL2 (`Ubuntu-26.04-LTS`)**：

- Theos（`/root/theos`）、`iPhoneOS6.1.sdk`、`clang 11.1.0`（L1ghtmann/llvm-project）
- `otool`、`ldid`、`dm.pl`、`sshpass`、`dpkg-deb`、`fakeroot`、`xmllint`、`curl`、`git`、`unzip`、`zip`、`make`
- 一台已越狱并安装 OpenSSH 的 iPhone 4s（`iOS 6.1.3`）

> `LegacyNetworkKit` 的第三方依赖须在 **WSL 原生 ext4** 目录（如 `~/lnk-build`）下编译，避免 DrvFS 权限导致 OpenSSL 打包失败；仅将 `.a` 与头文件拷回仓库。详见 [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md) 与 [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md)。

#### 1. 新建项目

```bash
bash scripts/new-project.sh MyApp com.you.myapp
```

项目名须为纯 ASCII 字母数字，生成包含四项硬门禁的完整 Theos 工程骨架。

#### 2. 编译与门禁验证

所有工程 `Makefile` 强制开启以下 iOS 6 编译与打包门禁：

```makefile
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S                 # SHA-1 代码签名，防内核 Killed: 9
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip        # iOS 6 Cydia dpkg 仅支持 gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh  # 适配 WSL DrvFS 权限
```

```bash
cd RetroRadio-ios6   # 或 PiliPlus-ios6 / MorningHubIOS6 / lumone-ios6 / kumone-ios6 / WeatherIOS6
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh
```

`verify.sh` 统一验证从 `.deb` 解包出的已签名二进制（而非 `.theos/obj/` 未签名副本）：`ARM V7 EXECUTE PIE`、`LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1`、`sha1` 签名、禁用 iOS 7+ 符号清零、`gzip` 压缩以及正式版自测代码剥离。

#### 3. 真机部署与内置自测

```bash
export DEVICE_IP=192.168.1.x   # 替换为设备局域网 IP
export DEVICE_PW=<root密码>      # 替换为设备 root 密码
bash scripts/deploy.sh         # 完整 .deb 安装并刷新图标缓存
```

- iOS 6 OpenSSH 需启用 `diffie-hellman-group1-sha1,diffie-hellman-group14-sha1` 与 `ssh-rsa`，`scp` 须带 `-O`。
- iOS 6.1.3 无法运行 XCUITest；需要自动化验证时，以 `ENABLE_AUTOTEST=1` 编译自测版，通过 `/var/mobile/<app>_autotest.trigger` 驱动 App 内置 Runner 输出断言结果，并核对 CrashReporter 无新增崩溃。正式版必须切回 `ENABLE_AUTOTEST=0`。

### 文档索引

- **仓库总览与协作**：[docs/README.md](docs/README.md) · [agent.md](agent.md)
- **工具链与工程手册**：[docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md) · [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md)
- **网络底座**：[LegacyNetworkKit/README.md](LegacyNetworkKit/README.md)
- **旗舰参考实现**：[PiliPlus-ios6/README.md](PiliPlus-ios6/README.md) · [docs/ARCHITECTURE.md](PiliPlus-ios6/docs/ARCHITECTURE.md) · [docs/BENCHMARKS_AND_RELEASE.md](PiliPlus-ios6/docs/BENCHMARKS_AND_RELEASE.md) · [docs/LESSONS_AND_GUARDRAILS.md](PiliPlus-ios6/docs/LESSONS_AND_GUARDRAILS.md) · [docs/DEV_AND_TESTING.md](PiliPlus-ios6/docs/DEV_AND_TESTING.md) · [docs/FEATURE_SCOPE.md](PiliPlus-ios6/docs/FEATURE_SCOPE.md)
- **其他子项目**：[MorningHubIOS6/README.md](MorningHubIOS6/README.md) · [lumone-ios6/README.md](lumone-ios6/README.md) · [kumone-ios6/README.md](kumone-ios6/README.md) · [RetroRadio-ios6/README.md](RetroRadio-ios6/README.md) · [RetroRadio-ios6/CHANGELOG.md](RetroRadio-ios6/CHANGELOG.md) · [WeatherIOS6/README.md](WeatherIOS6/README.md)

### 第三方许可声明

- **LegacyNetworkKit** 内含静态构建的 OpenSSL（Apache-2.0）、libcurl（MIT 类）、zlib 与 Mozilla CA bundle（MPL-2.0），详见 `LegacyNetworkKit/THIRD_PARTY_NOTICES.txt`。
- 天气图标 [meteocons](https://github.com/basmilius/meteocons)（Bas Milius，MIT）仅用于本地预览缓存，不随源码仓库分发。
- 其余代码为原创；仓库整体开源许可证待维护者后续确定。

---

<a id="en"></a>

## English

### Overview

**iOS6 Revival** is a monorepo of native applications targeting **jailbroken iPhone 4s (`iOS 6.1.3` / `armv7` / 512 MB RAM)**: a shared modern-TLS networking layer, a Theos project scaffold, cross-project engineering playbooks, and **six device-verified native apps** maintained in isolated subdirectories.

- iOS 6 has no Swift, SwiftUI, Flutter, or React Native runtime; all code is written in **Objective-C / C / C++**.
- The bundled OpenSSL `0.9.8zg` lacks TLS 1.2 and fails modern HTTPS handshakes. [LegacyNetworkKit](LegacyNetworkKit/) resolves this by statically linking **OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2**.

### Architecture & App Matrix

#### Shared Base Layer

| Component | Role | Status & Constraints |
| :--- | :--- | :--- |
| [LegacyNetworkKit](LegacyNetworkKit/) | Static modern TLS/HTTP library (OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2) with TLS error classification, manual redirects, resume, streaming & SSE | **Frozen at `eb85009`**; core & integration device checks passed; changes require full cross-app regression |
| [templates/project](templates/project/) | Theos iOS 6 project scaffold (`APPNAME` placeholder) | Used by [scripts/new-project.sh](scripts/new-project.sh) with built-in iOS 6 compile/package gates |
| [scripts/](scripts/) | Shared utilities: `new-project.sh`, `remote_diff.py`, `check_md_links.py`, `check_lnk_scripts.sh` | No hardcoded device addresses or credentials |
| [docs/](docs/) | Cross-project methodology, toolchain setup, and legacy-client playbook | Indexed at [docs/README.md](docs/README.md) |

#### Application Matrix

| App | Role | Version / Tag | Key Highlights | Uses LNK |
| :--- | :--- | :--- | :--- | :---: |
| [PiliPlus-ios6](PiliPlus-ios6/) | Native Bilibili client (flagship reference) | **v1.4.3** (`v1.4.3`) | Dual loopback proxies (VOD MP4 + read-only HLS live), card-based search, 24 MB video RAM LRU & 48 MB image pool, LegacyApps symlink icon-mask fix | Yes (`eb85009`) |
| [MorningHubIOS6](MorningHubIOS6/) | Tech briefing alarm & host monitor | **v1.3.0** (prev tag `morninghub-ios6-v1.2.2-sealed`) | 4-tab light native UI, pure-C `quirc` QR config import, global mini player bar, cloud/Docker monitor, bedside brightness pan, launchd lock-screen briefing | Yes (App + `mh_alarmd`) |
| [lumone-ios6](lumone-ios6/) | NetEase Cloud Music client & alarm | **v2.0.0** (sealed) | Obsidian Studio dark UI, loopback audio proxy, RTC music alarm (`LumoneAlarmHook.dylib`), coexists with Kumone | Yes |
| [kumone-ios6](kumone-ios6/) | Standalone direct NetEase client & alarm | **v1.3.1** | System `NSURLConnection` + custom `eapi`, dual `AVPlayer` preload, cloud drive, 3-layer lyrics, RTC alarm | No |
| [RetroRadio-ios6](RetroRadio-ios6/) | Skeuomorphic internet radio | **v1.2.1** (`retroradio-ios6-v1.2.1-sealed`) | Full-canvas 3× supersampled wave map + 3-detent sheet, cassette blindbox, walnut tuning dial, 4 landscape skins, 1,479 CN + global catalog | Yes (TLS + HLS relay) |
| [WeatherIOS6](WeatherIOS6/) | Native weather app (`MyWeather`) | **0.0.1** | Multi-source HTTPS weather failover, 24-hour curve, lightweight native UI | Yes |

> **`PiliPlus-ios6` Reference Highlights**:
> - Dual loopback proxies: VOD MP4 (full HTTP 206 resume, multi-route failover) alongside read-only HLS live (`.m3u8` rewriting, sliding window, zero-disk `.ts` passthrough).
> - Systematic performance tuning: isolated control/VOD/live channels, 24 MB video RAM LRU + 2 MB head prefetch, 48 MB image pool with background ImageIO decoding.
> - Dual-mode gates: `ENABLE_AUTOTEST=0/1` physical isolation with zero test code in release builds, verifying arch, SHA-1 signing, forbidden symbols, icon dimensions, and version parity.
> - Upstream lessons: recursive-locked DNS-only `CURLSH`, callback cleanup, log rotation, and SpringBoard icon cache invalidation — detailed in [PiliPlus-ios6/docs/](PiliPlus-ios6/docs/) and [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md).

#### Dependency Graph & Isolation

```text
Shared Base Layer
  LegacyNetworkKit (eb85009) ──static link──┬──> PiliPlus-ios6    (v1.4.3)
  templates/project + scripts/              ├──> MorningHubIOS6   (v1.3.0)
  docs/ (methodology + playbook)            ├──> lumone-ios6      (v2.0.0)
                                            ├──> RetroRadio-ios6  (v1.2.1)
                                            └──> WeatherIOS6      (0.0.1)
  kumone-ios6 (v1.3.1) ── system NSURLConnection + eapi (no LNK)
```

```text
.
├── README.md                       ← Bilingual monorepo overview
├── agent.md                        ← Collaboration rules, repo hygiene & build gates
├── docs/                           ← Methodology, toolchain guide, playbook & showcase shots
├── scripts/                        ← Shared scaffold, remote-diff & link-check scripts
├── templates/project/              ← Theos iOS 6 app scaffold
├── LegacyNetworkKit/               ← Modern HTTPS static library (frozen eb85009)
├── PiliPlus-ios6/                  ← Native Bilibili client (v1.4.3)
├── MorningHubIOS6/                 ← Tech briefing alarm & host monitor (v1.3.0)
├── lumone-ios6/                    ← NetEase Cloud Music client + alarm (v2.0.0)
├── kumone-ios6/                    ← Direct NetEase client + alarm (v1.3.1)
├── RetroRadio-ios6/                ← Skeuomorphic radio (v1.2.1, includes assets/)
├── WeatherIOS6/                    ← Native weather app (0.0.1)
└── .gitignore                      ← Ignores build caches, packages, evidence, process docs & secrets
```

- **One app per directory**: keep source, resources, build, and verification scripts strictly isolated per project.
- **Frozen foundation**: `LegacyNetworkKit` stays at `eb85009`; any upgrade requires a dedicated task and full regression.
- **Clean repository hygiene**: build caches (`.theos/`), packages (`packages/`, `*.deb`, `*.ipa`), test evidence (`evidence/`), dev process docs, and local secrets (`.mh_secrets`) are never committed — see [agent.md](agent.md).

### Networking Foundation & Quick Start

#### Prerequisites

Build environment: **Windows + WSL2 (`Ubuntu-26.04-LTS`)**:

- Theos (`/root/theos`), `iPhoneOS6.1.sdk`, `clang 11.1.0` (L1ghtmann/llvm-project)
- `otool`, `ldid`, `dm.pl`, `sshpass`, `dpkg-deb`, `fakeroot`, `xmllint`, `curl`, `git`, `unzip`, `zip`, `make`
- A jailbroken iPhone 4s (`iOS 6.1.3`) with OpenSSH installed

> Build `LegacyNetworkKit` dependencies on **native WSL ext4** (e.g. `~/lnk-build`), not `/mnt/d`, so DrvFS permissions do not break OpenSSL packaging. Copy only `.a` libraries and headers back into the repo. See [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md) and [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md).

#### 1. Scaffold a New App

```bash
bash scripts/new-project.sh MyApp com.you.myapp
```

Use an ASCII alphanumeric project name to generate a complete Theos skeleton with all iOS 6 build gates preconfigured.

#### 2. Build & Verify

Every `Makefile` enforces these iOS 6 compile/package gates:

```makefile
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S                 # SHA-1 code signing to avoid Killed: 9
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip        # iOS 6 Cydia dpkg requires gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh  # WSL DrvFS permission workaround
```

```bash
cd RetroRadio-ios6   # or PiliPlus-ios6 / MorningHubIOS6 / lumone-ios6 / kumone-ios6 / WeatherIOS6
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh
```

`verify.sh` always inspects the signed binary extracted from the `.deb` (never the unsigned `.theos/obj/` copy): `ARM V7 EXECUTE PIE`, `LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1`, `sha1` signing, zero forbidden iOS 7+ symbols, `gzip` compression, and stripped autotest symbols in release builds.

#### 3. Deploy & On-Device Self-Tests

```bash
export DEVICE_IP=192.168.1.x   # replace with device LAN IP
export DEVICE_PW=<root-password>  # replace with device root password
bash scripts/deploy.sh         # install .deb and refresh icon cache
```

- iOS 6 OpenSSH requires `diffie-hellman-group1-sha1,diffie-hellman-group14-sha1`, `ssh-rsa`, and `scp -O`.
- Because XCUITest does not run on iOS 6.1.3, builds with `ENABLE_AUTOTEST=1` include an in-app test runner triggered via `/var/mobile/<app>_autotest.trigger`, verified alongside zero new CrashReporter entries. Always rebuild with `ENABLE_AUTOTEST=0` for release.

### Documentation Index

- **Overview & Governance**: [docs/README.md](docs/README.md) · [agent.md](agent.md)
- **Toolchain & Playbook**: [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md) · [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md)
- **Networking Foundation**: [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md)
- **Flagship Reference**: [PiliPlus-ios6/README.md](PiliPlus-ios6/README.md) · [docs/ARCHITECTURE.md](PiliPlus-ios6/docs/ARCHITECTURE.md) · [docs/BENCHMARKS_AND_RELEASE.md](PiliPlus-ios6/docs/BENCHMARKS_AND_RELEASE.md) · [docs/LESSONS_AND_GUARDRAILS.md](PiliPlus-ios6/docs/LESSONS_AND_GUARDRAILS.md) · [docs/DEV_AND_TESTING.md](PiliPlus-ios6/docs/DEV_AND_TESTING.md) · [docs/FEATURE_SCOPE.md](PiliPlus-ios6/docs/FEATURE_SCOPE.md)
- **Other Apps**: [MorningHubIOS6/README.md](MorningHubIOS6/README.md) · [lumone-ios6/README.md](lumone-ios6/README.md) · [kumone-ios6/README.md](kumone-ios6/README.md) · [RetroRadio-ios6/README.md](RetroRadio-ios6/README.md) · [RetroRadio-ios6/CHANGELOG.md](RetroRadio-ios6/CHANGELOG.md) · [WeatherIOS6/README.md](WeatherIOS6/README.md)

### Third-Party Notices & License

- **LegacyNetworkKit** statically bundles OpenSSL (Apache-2.0), libcurl (MIT-like), zlib, and the Mozilla CA bundle (MPL-2.0); see `LegacyNetworkKit/THIRD_PARTY_NOTICES.txt`.
- Weather icons from [meteocons](https://github.com/basmilius/meteocons) (Bas Milius, MIT) are used only in local preview caches and are not distributed in this repository.
- All other code is original; repository license TBD by the maintainer.
