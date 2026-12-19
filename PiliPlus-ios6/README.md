# PiliPlus-ios6

原生 Objective-C 第三方 B 站客户端，面向 **iOS 6.1.3 / armv7 / iPhone 4s**，定位为**专职前台看片终端**，流畅播放优先。

- **当前版本**：v1.4.3（`CFBundleVersion=12`）
- **依赖基线**：`LegacyNetworkKit` 冻结 `eb85009`（静态链接 OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2）
- **运行形态**：真机越狱安装（`.deb`），无 Swift / SwiftUI / Flutter / RN 运行时

## 功能概览

**点播**
- 首页推荐 / 热门 / 排行 / 每周必看，4-Tab 浅色原生 UI（首页 / 搜索 / 动态 / 我的）
- 单文件 H.264/AAC MP4 硬解，Route C→A→B 容灾，720P/360P 清晰度浮层，固定 1.0x
- 单击显隐控制条、双击左右快退/快进、双击中部暂停、全屏/重播
- 续播 + 心跳 + 分 P + 相关推荐 + 原地复用自动连播
- 稍后再看、UP 空间、动态、收藏、历史

**直播**（只读）
- 直播首页默认标签条 + 双列宫格卡片，全部直播分类页（14 大类 / 502 子分类）
- 回环 HLS 代理（`127.0.0.1` 随机端口），`.ts` 流式直通，绝不写点播磁盘缓存
- 清晰度浮层（超清 / 蓝光 / 原画），默认最低画质
- 备用 CDN 容灾、`piliplus://live/<room_id>` 深链

**搜索**
- 卡片化初始页：搜索历史（3 行 / 10 条）、搜索发现（2 列胶囊）、热搜前 10 + 完整榜单
- 热词 / 建议 / 视频·用户 / 排序 / 时长 / UID 直达空间

**性能**
- 视频加速缓存 256 MB（磁盘）+ 24 MB RAM LRU + 2 MB 头部预取
- 图片 48 MB 位图内存池，ImageIO 后台解码，10 下载 + 3 解码双队列
- 内存警告安全阀：清池 + 取消预取 + `malloc_zone_pressure_relief`

## 快速开始

### 构建与门禁（WSL2）

```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6
python scripts/make_assets.py                                        # 图标 / 位图资源生成
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh    # 正式版
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh    # 自测版
```

通过标准：`VERIFY PASSED: five gates green`。

### 部署到真机

```bash
export DEVICE_IP=192.168.1.101 DEVICE_PW="<root 密码>"
bash scripts/deploy.sh
```

### 真机自测

```bash
bash scripts/autotest.sh <mode>
```

模式表见 [`docs/DEV_AND_TESTING.md`](docs/DEV_AND_TESTING.md)。

## 项目结构

```
PiliPlus-ios6/
├── Sources/
│   ├── App/          启动、URL Scheme、内存警告、自测触发
│   ├── Core/         网络封装、Cookie、WBI/App 签名、风控、偏好、进度/心跳、二维码
│   ├── API/          Feed / Reply / Auth / Dynamic / Profile / Personal / Video / Live
│   ├── Media/        点播/直播回环代理、视频加速缓存、PPPlayerController
│   ├── Image/        位图内存池、ImageIO 解码、双队列下载、磁盘缓存
│   ├── UI/           4-Tab 根控制器、首页/搜索/动态/我的、详情、直播页、设置
│   └── Debug/        仅 ENABLE_AUTOTEST=1 编译的自测模式
├── Resources/        Info.plist、图标、预渲染位图
├── scripts/          make_assets / build / verify / deploy / autotest / deb_pack
└── docs/             架构、功能边界、门禁铁律、性能与发布、开发与自测
```

## 文档导航

| 文档 | 内容 |
|---|---|
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | 目录职责、并行播放数据流、视频 RAM LRU、图片池与双队列、直播模块 |
| [`docs/FEATURE_SCOPE.md`](docs/FEATURE_SCOPE.md) | 视觉/布局规范、已实现功能明细、性能边界、永久裁剪清单 |
| [`docs/LESSONS_AND_GUARDRAILS.md`](docs/LESSONS_AND_GUARDRAILS.md) | 五项硬门禁、防回归铁律（现象 → 根因 → 现行防护） |
| [`docs/BENCHMARKS_AND_RELEASE.md`](docs/BENCHMARKS_AND_RELEASE.md) | 版本演进、真机 A/B 实验、淘汰记录、包元数据 |
| [`docs/DEV_AND_TESTING.md`](docs/DEV_AND_TESTING.md) | 构建/部署/自测模式、URL Scheme、常见排查、证据索引 |
| [`HANDOFF.md`](HANDOFF.md) | 接手快照与历史版本速览 |

变更记录（版本演进细节、根因分析、实测数据）见 `CHANGELOG.md`（本地文件，不纳入版本控制）。

## 设计边界

**不做**：倍速播放、未读通知、弹幕、PGC/番剧、CC 字幕、AI 总结、SponsorBlock、高能进度条、离线下载、社区写交互、密码/短信登录。

**不改**：已验证稳定的播放器 / 代理 / 缓存核心逻辑、`LegacyNetworkKit`（冻结 `eb85009`）、其他子项目、根 `scripts/`、根 `docs/`、`templates/`。

构建产物与证据在 `.theos/`、`packages/`、`evidence/`（均已 gitignored，不入库）。
