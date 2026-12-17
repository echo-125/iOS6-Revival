> **v1.1.0 更新（2026-12-17）**：已封版 1.1.0；新增 CURLSH DNS 共享、起播并行探测/看门狗收敛、原地复用连播、播放图标、720P/360P 清晰度浮层、紧凑评论头栏、上传日期、9 类设置+CDN 测速、9/9 页统一 Loading。性能：冷起播 4.4s、热起播 1.7s、bytes=0-1 80ms、容灾 2.9s、主线程 ≤11ms、switch5 峰值 66.7MB。

# PiliPlus-ios6 新对话交接（HANDOFF）

> 生成：2026-12-17（Asia/Singapore），纯文档整理/临时文件清理轮。
>
> 用途：新对话只读本文件即可接手；本文件不替代 `DEVELOPMENT_PLAN.md`（最高契约）。
>
> 红线提示：不改代码/脚本/资源除非用户明确要求；不修改 `LegacyNetworkKit/` 及其他子项目；不打印或写入任何凭据、个人 UID/昵称；未经明确授权不 `git push`、不关机、不触碰设备登录态。

## 1. 当前项目快照（Snapshot）

### 1.1 定位与硬件
- **项目**：`PiliPlus-ios6`，原生 Objective-C 第三方 B 站 iOS 6 客户端；定位为**专职前台看片终端**，不做后台多任务/现代表现。
- **目标设备**：已越狱 iPhone 4s（`iPhone4,1` / `armv7` / A5 双核 / 512 MB RAM / 320×480 pt `@2x` 640×960）。
- **系统**：`iOS 6.1.3`（Build `10B329`）；网络经 Wi-Fi 访问，真机地址 `192.168.1.101`。
- **工作目录**：WSL2 `/mnt/d/workspace/agent/ios6/PiliPlus-ios6`；仓库根目录 `D:\workspace\agent\ios6`（WSL `/mnt/d/workspace/agent/ios6`），本文件路径均相对项目目录或仓库根注明。
- **工具链**：WSL2 Ubuntu-26.04-LTS + Theos（`/root/theos`）+ `iPhoneOS6.1.sdk` + clang 11.1.0；静态依赖 `../LegacyNetworkKit` 只读复用。

### 1.2 当前版本与封版基线
- **当前版本**：`v1.1.0` 登录后修复重构建（2026-12-17）；`control` 的 `Version` 仍为 `1.1.0`，描述为 v1.1.0 final。
- **代码基线（本地 `main`）**：`0c2b73d0f964d505862ed2760e598a8d340094ca`（短 `0c2b73d`，`PiliPlus-ios6: fix logged-in playback stalls, dynamics crash, and player controls`）。
- **文档清理提交**：在当前 HEAD 之上增加本文件、README/计划/报告整理；以 `git log -1` 为准（仅文档，不改代码）。
- **最新正式包**：`packages/com.piliplus.ios6_1.1.0_iphoneos-arm.deb`（`ENABLE_AUTOTEST=0`，清理后 `packages/` 只保留此包）。
- **正式包大小 / SHA-256**：**2,177,904 B** / `c136fe5ebf56f62be8abe7a785a2b5fd4f2545b2d77711dc77a009c7ad502e33`。
- **正式包归档**：`.theos/evidence/PiliPlusIOS6_1.1.0_release_20261217-fixed.deb`（与最新正式包哈希一致；`.theos/evidence/bugfix-20261217/` 中的重复副本已清理）。
- **门禁**：`verify.sh` 输出 `VERIFY PASSED: five gates green`；`build_mode=0 PPAutotestRunner=0 trigger=0`。
- **最终登录态回归**：`bugfix` **17/17 PASS**；`screens` **7/7 PASS**；两轮新增崩溃均为 0。
- **前一版说明**：初次封版 v1.1.0（2,174,218 B / `04ae5b68...`）与 v0.1–v0.4 旧包已按清理任务删除；历史数值仅留在 `AUTONOMOUS_REPORT.md`，不可再从磁盘恢复。

### 1.3 设备当前状态（2026-12-17 17:06 实机核实；本轮整理未触碰手机）
- **安装**：iPhone 4s `192.168.1.101` 已装上述修复后正式版；`dpkg -s com.piliplus.ios6` 为 `Status: install ok installed`、`Version: 1.1.0`。
- **前台**：已用 `/usr/bin/uiopen 'piliplus://'` 拉起；`release-launch-device.log` 记录 `17:06:05 launch / LegacyNetworkKit linked / ca-bundle ready / openURL host=- / becameActive`。
- **trigger**：`/var/mobile/piliplus_autotest.trigger` 不存在（自测通过后自动清除；正式版勿残留）。
- **账号**：保留用户已扫码登录的 **1 个账号**（`logged_in=1 accounts=1`）；账号文件 `/var/mobile/Library/Application Support/PiliPlusIOS6/PPAccounts.plist` 约 1,339 B。**本轮禁止读取、覆盖或删除该文件**；其内容属敏感凭据，不写入文档/Git/日志。
- **截图**：含已登录界面（个人资料/历史等）的 10 张原始 PNG 与合成图只存于 `.theos/evidence/bugfix-20261217/`，被 `.gitignore` 忽略，**严禁 `git add -f`**。设备端截图目录不保证保留；电脑端副本为唯一准据。
- **实测证据留档**：`.theos/evidence/` 只保留最终代表性证据；清理明细见 `.theos/evidence/CLEANUP-20261217.md`。本轮清理后 `.theos` 仅剩 `evidence/`；构建缓存需重建。

### 1.4 权威文档索引
| 文档 | 位置 | 用途/优先级 |
| --- | --- | --- |
| 开发计划/工程规格 | `PiliPlus-ios6/DEVELOPMENT_PLAN.md` | **最高权威契约**；已由误命名 `DEVELOPMENT_PLAN.md.md` 统一为单后缀 |
| 当前项目 README | `PiliPlus-ios6/README.md` | 定位、已实现模块、边界、精简命令、URL Scheme |
| 本交接文档 | `PiliPlus-ios6/HANDOFF.md` | 新对话唯一入口；架构/红线/9 条防回归/验收/待验证项 |
| 自主开发总报告 | `PiliPlus-ios6/.theos/evidence/AUTONOMOUS_REPORT.md` | 含首次封版、登录后修复第 0 节、数据与第 6.1 节人工手测 |
| 原版协议/接口审计（只读） | `/mnt/d/workspace/flutter/piliplus_ios6_audit.md` | 原 `PiliPlus` 接口与源码审计，禁止修改 |
| 原版源码参考（只读） | `/mnt/d/workspace/flutter/PiliPlus` | 仅在核对接口字段时查阅 |
| iOS 6 环境红线 | `/mnt/d/workspace/agent/ios6/docs/skill-ios6-jailbreak-app.md` | 工具链/ABI/UI 红线 |
| 清理与最终证据清单 | `.theos/evidence/CLEANUP-20261217.md` | 清理前后占用、保留/删除白名单与索引校准 |

## 2. 源码架构与核心模块地图

### 2.1 目录职责
| 目录 | 核心内容与职责 |
| --- | --- |
| `Sources/App/` | `main.m` 入口；`PPAppDelegate` 应用生命周期、URL Scheme 转发、内存警告清图片内存缓存、自测触发与日志 |
| `Sources/Core/` | 网络、Cookie/账号、签名与风控、偏好、进度、心跳、指标、二维码 |
| `Sources/API/` | 纯数据模型 + 各业务接口封装（WBI/分页/响应校验） |
| `Sources/Media/` | 本地视频代理、分块加速缓存、全局硬解播放器控制器 |
| `Sources/Image/` | JPG 裁剪图片缓存与异步图片视图 |
| `Sources/UI/` | 4-Tab 根控制器、首页/搜索/详情/评论/空间/动态/我的/列表/登录/设置/主题/Cell |
| `Sources/Debug/` | 仅 `ENABLE_AUTOTEST=1` 编译的 Runner、Phase1A/1B/2/3 与 Bugfix 测试器 |
| `Resources/` | `Info.plist`、App/Tab 图标（1x/2x）、`ca-bundle.crt` |
| `layout/` | Theos 安装布局（`DEBIAN/control` 等，打包脚本使用） |
| `scripts/` | build/verify/deploy/autotest/dev/deb_pack/make_assets（**只读使用，不在文档任务改**） |
| `Makefile` / `control` | Theos 构建源清单/链接参数（`LNK_CFLAGS` 含 ARC）；包名/版本元数据 |

### 2.2 核心类与文件（除特别注明均 `.h/.m` 成对）
**App / Core**

| 类/文件 | 一句话职责 |
| --- | --- |
| `Sources/App/main.m` | `UIApplicationMain` 入口（配合 `PPAppDelegate`） |
| `PPAppDelegate` | 启动/激活、首次 URL 与运行中 openURL 转发、内存警告、`ENABLE_AUTOTEST` 下读取 trigger 并启动 Runner |
| `PPNetworkClient` | 包装 `LegacyNetworkKit` 的异步/同步 GET/POST、Cookie 应用、gzip、日志脱敏 |
| `PPCookieStore` | 多账号 plist 持久化、缺省/匿名隔离、Cookie 头解析、Cookie values 注入、切换/删除、兼容旧 `piliplus_poc_auth.plist` |
| `PPWbiSigner` | WBI 签名与缓存（`w_rid`/`wts`，含设备指纹 dm 参数组装） |
| `PPAppSigner` | `appkey`/`sign` 等 App 端请求签名参数 |
| `PPRiskInit` | 启动风控/设备参数初始化（`buvid`/`browser` 等） |
| `PPQueryCodec` | 查询串编码/排序/签名编码工具 |
| `PPProcessMetrics` | 进程 RSS 与 CPU 采样（自测与性能证据） |
| `PPPreferences` | `NSUserDefaults` 轻量偏好（单/双列、手动 CDN 等） |
| `PPProgressStore` | 本地续播进度（最多 200 条、按 bvid/cid；写入已移到串行后台队列） |
| `PPHeartbeatManager` | F068 心跳参数构造与 `/x/click-interface/web/heartbeat` 上报（失败退 `/x/v2/history/report`）；仅真实账号发 |
| `PPQRCodeGenerator` | 纯 C Byte 模式 QR 位图编码（EC-M，v1–v10，自动 mask；避免 `CIQRCodeGenerator`） |

**API**

| 类/文件 | 一句话职责 |
| --- | --- |
| `PPAPIConstants` | Host、UA、Referer、公共参数/头常量 |
| `PPFeedAPI` | 推荐/热门/排行/每周必看、搜索（视频/用户/建议/热词）、搜索标题 `<em>` 清理；Feed 分页模型 |
| `PPVideoAPI` | 视频详情/分P/简介/相关、播放地址解析（Route A/C/B、qn、备份镜像）；单文件校验 |
| `PPReplyAPI` | 评论主接口/WBI 兜底/legacy、楼中楼分页；只读评论模型 |
| `PPAuthAPI` | TV 二维码 `auth_code`/`poll`、账号信息校验、登录相关模型 |
| `PPDynamicAPI` | 关注动态 feed（`polymer/web-dynamic/v1/feed/all`）、视频/图片/文字卡片解析（含 NSNull 防护） |
| `PPProfileAPI` | UP 主空间名片 `/x/web-interface/card` 与投稿列表 `/x/space/wbi/arc/search` |
| `PPPersonalAPI` | 未读汇总、观看历史、稍后再看、收藏夹目录/资源、云端进度读取 |

**Media**

| 类/文件 | 一句话职责 |
| --- | --- |
| `PPVideoProxyServer` | 本地 HTTP 代理：Range 解析、候选上游代理/重试、启动期低速与超时看门狗、活动连接计数；严格路线/镜像管理 |
| `PPVideoAccelCache` | `Library/Caches/PPVideoAccelCache` 64 MB 有界缓存：256 KB 分块、LRU、`_cachedBytes` 增量占用、完整 Range 才回 206、generation 隔离、后台 1 MB 预取 |
| `PPPlayerController` | 全局单例 AVPlayer 封装：attach 层、`resetPlayerInstance`、KVO/通知、`seekToTime`、实际 `rate` 同步、`_wantsPlayback` + 2 Hz 看门狗、回调（ready/time/error/completion） |

**Image / UI**

| 类/文件 | 一句话职责 |
| --- | --- |
| `PPImageCache` | 内存 10 MB + 磁盘 32 MB 有界 JPG 裁剪缓存、LRU、清空/占用统计；图片请求不带 Cookie |
| `PPImageView` | 异步加载/占位/取消的 UIImageView 包装（Cell 复用安全） |
| `PPRootTabBarController` | 4-Tab 根（首页/搜索/动态/我的）、选中粉色、深链路由分发 |
| `PPHomeViewController` | 5 分段发现页（推荐/热门/排行/每周必看/直播占位）、单/双列、刷新与加载更多 |
| `PPSearchViewController` | 搜索框/热词/建议/历史/视频·用户结果/排序（综合·最多播放·最新）/时长筛选/UID 直达 |
| `PPVideoDetailViewController` | 视频详情：播放器区 + 简介/评论分段、评论分页、UP 入口、相关/选集/自动连播、续播/心跳/进度、手势与按钮 |
| `PPReplyThreadViewController` | 楼中楼只读评论分页 |
| `PPSpaceViewController` | UP 主名片 + 投稿只读分页 |
| `PPDynamicsViewController` | 登录/未登录态动态页；视频/图片卡片跳转；只读分页 |
| `PPMeViewController` | 我的资料卡/未读汇总/功能入口；登录与空态分流 |
| `PPUserVideoListViewController` | 观看历史/稍后再看/收藏夹资源列表（带进度续播） |
| `PPFavFolderViewController` | 收藏夹目录只读列表 |
| `PPImageViewerViewController` | 图片动态/封面大图查看（UIScrollView 缩放、单击关闭） |
| `PPAccountManagerViewController` | 账号列表、切换、左滑删除、匿名模式、登录入口 |
| `PPTVLoginViewController` | TV 扫码登录 UI、纯 C QR、1 s 轮询、过期换码、成功落盘 |
| `PPCookieImportViewController` | Cookie 粘贴导入/校验/清空输入 |
| `PPSettingsViewController` | 单/双列、CDN 白名单、图片/视频缓存占用与清空 |
| `PPTheme` | 颜色/字号/时间与计数格式化、统一白/粉/蓝视觉 |
| `PPVideoCell` | `PPVideoRowCell`/`PPVideoGridCell`/`PPCommentCell` 可复用 Cell |

**Debug / scripts / 资源**

- `Sources/Debug/PPAutotestRunner`：读取 trigger、mode 分发、基础断言与汇总；入口由 `PPAppDelegate` 在 `ENABLE_AUTOTEST=1` 下触发。
- `PPAutotestPhase1A` / `Phase1B` / `Phase2` / `Phase3`：阶段回归测试器；`PPAutotestBugfix`：登录态 `bugfix`（17 项）与 `screens`（10 屏抓取）测试器。正式版不编译这些源文件/符号。
- `scripts/build.sh`（clean package、选模式、生成最新 deb）、`verify.sh`（解包最新 deb 五项门禁）、`deploy.sh`（scp -O + dpkg -i + uicache）、`autotest.sh`（trigger/轮询/崩溃差量/清理 trigger）、`dev.sh`（armv7 可执行热替换）、`deb_pack.sh`（gzip deb 打包）、`make_assets.py`（图标 1x/2x 与 Tab 资源）。
- `Resources/Info.plist`、`Resources/Icons/*`、`Resources/TabIcons/*`、`Resources/ca-bundle.crt`：包身份/图标/信任根。`layout/` 与 `Makefile` 为打包/构建元数据；**不要在文档任务修改**。

### 2.3 主数据流与调用链
1. **API 读链路**：UI 控制器 → 对应 `PP*API` → `PPNetworkClient` → `LegacyNetworkKit`（`LNKClient` 等，静态链接、CA bundle 在 App 内）→ JSON → 模型对象 → 主线程刷新 UI；日志不落凭据。
2. **视频主链路**：`PPVideoDetailViewController` → `PPVideoAPI` 取得 `PPVideoPageInfo`/routes（单文件 MP4 直链；候选 A→C→B）→ `PPVideoProxyServer` 起本地代理 URL → `PPVideoAccelCache` 按 `(bvid,cid,qn)` 查/存 256 KB 块 → `PPPlayerController` 单例 `AVPlayer` 通过 `AVPlayerLayer` 播放 → 时间/就绪/错误/结束回调回详情页更新 UI、进度与心跳。
3. **失败换线路**：路线 watchdog/AVPlayer 失败 → `handlePlaybackFailure` → `_routeGeneration++` → 停旧播放器/`resetPlayerInstance` → 下一候选重新 prepare；迟到回调按 generation 丢弃。
4. **登录/个人数据链路**：`PPCookieStore`（应用支持目录 `PPAccounts.plist`）→ API 请求按域名注入 Cookie/authorization；`PPHeartbeatManager` 与 `PPPersonalAPI` 仅在真实账号且有效时工作；`PPImageCache`/`PPImageView` 永不向图片域注入 Cookie。
5. **动态/评论/搜索**：全部纯 HTTP JSON；动态、评论、投稿只读；评论主接口失败时降级 legacy/WBI 兜底；UP 空间匿名请求有风控/限流风险。

## 3. 硬性约束与功能边界（不可逾越）

### 3.1 五项 iOS 6 编译/打包门禁
| # | 门禁 | 要求 |
| --- | --- | --- |
| 1 | Mach-O | `ARM V7 EXECUTE PIE`（仅 `armv7`） |
| 2 | 最低系统/SDK | `LC_VERSION_MIN_IPHONEOS` = `version 6.0`，`sdk 6.1` |
| 3 | 签名 | `ldid` 输出 `Hash choices=sha1` |
| 4 | 禁用符号 | `NSURLSession`、`MPRemoteCommandCenter`、`UIVisualEffectView`、`NSLayoutConstraint`、`CIQRCodeGenerator`、`UIAlertController` 在 `otool/strings/nm` 提取中计数全为 0 |
| 5 | 包格式 | `.deb` 的 `data.tar.gz`（gzip）压缩；`ca-bundle.crt` 随包且 `LegacyNetworkKit` 静态链接 |

- 额外要求：`ENABLE_AUTOTEST=0` 时无 `PPAutotestRunner`/测试符号；`ENABLE_AUTOTEST=1` 自测版可含测试代码但不得部署替代最终正式版。
- 扫码二维码**不得使用 `CIQRCodeGenerator`**；必须保留 `PPQRCodeGenerator` 纯 C 位图编码路径。

### 3.2 UI 视觉与交互规范
- 早期 B 站浅色风格：白底 + 粉 `#FB7299` / 蓝 `#00A1D6` 点缀 + 原生 `UINavigationBar` / `UITabBar`；内容 320×480 pt 画布。
- **纯 Frame 布局**；严禁 AutoLayout / `NSLayoutConstraint` / 离屏渲染特效（圆角遮罩/模糊等耗时效果不引入主列表/滚动路径）。
- 首页默认单列 88 pt 行，双列 156 pt 行；封面统一 JPG 裁剪；播放器 16:9。
- 订阅/设置/我的等保持只读；不要添加写按钮、弹窗或入口之外的“加戏”。

### 3.3 协议与媒体红线
- API 请求头固定 `Accept-Encoding: gzip`；**禁止 `br`**；HTTP 明文/自签兼容由既有 LNK 配置负责，不改 `LegacyNetworkKit`。
- 视频只接受**单文件 H.264/AAC MP4**：`durl.count == 1`；`codecid == 7`、容器 `mp4`；多段 `durl` 直接尝试下一条路线；FLV/DASH/HEVC/AV1 一律拒绝。
- 仅 `durl[0]` + 其 `backup_url[]` 作镜像候选；手动 CDN 偏好仅改写 `upos-*`；Akamai/mcdn 永不改 Host。
- 图片强制 JPG 裁剪（`@320w_200h_1c` 等；查看器 `@640w.jpg`），不支持 WebP；`hdslb.com` / `biliimg.com` 请求跳过 Cookie。
- 日志不得输出 `SESSDATA`、`bili_jct`、`access_key`、`refresh_token` 或完整 Cookie；文档/证据同样禁止。

### 3.4 已实现 / 明确不做 / 预留
| 类别 | 清单 |
| --- | --- |
| **已实现（只读生态）** | 4-Tab 浅色 UI；首页推荐/热门/排行/每周必看；搜索（热词/建议/历史/视频/用户/UID 直达/时长与排序）；单/双列与设置；视频详情/硬解/全屏/倍速/Seek/续播/画质切换/容灾/分P/选集/相关与自动连播；只读评论/楼中楼；UP 空间；多账号存储与切换/删除/匿名；TV 纯 C QR 登录 + Cookie 导入；只读关注动态（视频/图片/大图）；我的资料/未读汇总/历史/稍后再看/收藏夹；URL Scheme；图片与视频有界缓存及一键清空 |
| **明确不做** | 任何弹幕与开关；PGC/番剧/影视；CC 字幕；AI 视频总结；SponsorBlock；高能进度条；离线下载保存；全部社区写交互（点赞/投币/收藏/三连/关注/发评/发动态/私信）；密码/短信/极验登录；CDN 测速；主题/Tab 自定义；WebDAV/备份导出/检查更新；多段 durl/FLV/DASH/HEVC/AV1/WebP；直播真实取流 |
| **预留入口** | 首页 Tab 1 的“直播”分段：仅占位文案，切换清空列表、不发直播请求；Phase 4（v1.1.0+）再评估 HLS 只读直播，仍不做 WebSocket 弹幕/礼物 |

## 4. 已踩坑与防回归架构决策（最重要，禁止改回）

> 以下 9 条均有真机日志/崩溃证据；修改 `PPVideoAccelCache`、`PPPlayerController`、`PPVideoProxyServer`、`PPVideoDetailViewController`、`PPDynamicAPI` 前必须逐条核对。

### 4.1 短 206 缓存响应 → `NSURLErrorDomain -12935`
- **现象**：有缓存后播放/换线立即失败，AVPlayer 报 `-12935`。
- **根因**：AVPlayer 请求大范围（如 `bytes=0-30217995`）时，旧实现只返回已缓存的前 1 MB 的 206 短片段；iOS 6 AVPlayer 不接受比请求范围更短的 206。
- **现行防护**：只有缓存完整覆盖请求 Range 才由本地返回 206；否则必须走上游流式响应；缓存填充只接受从各块块首连续的字节，避免并发 Range 留下空洞被误当完整块；用 generation 防止清空/刷新后在途写入回填。
- **验收**：Phase 1-A 的 262,144 B 完整性对比与缓存命中/清空；login 修复后 20 s 监控 0 drops。

### 4.2 换线/失败后旧 `AVPlayer` 状态粘连 → `AVFoundationErrorDomain -11819`
- **现象**：一次路线失败或超时后，后续正确路线也立即报 `-11819`，重试无法恢复。
- **根因**：旧 `AVPlayerItem`/`AVPlayer` 失败或垃圾状态残留；旧实现只换 URL，未重置播放器实例与回调代数。
- **现行防护**：失败/重试线路前先 `stop`，再调用 `PPPlayerController -resetPlayerInstance`（重建底层 `AVPlayer`，重挂 `AVPlayerLayer`/时间观察者）；详情以 `_routeGeneration` 隔离迟到 ready/error/seek 回调；`pendingSeek` 发起时消费并由 generation 保护，换画质/线路进度不跳回 0。
- **注意**：不要用“新建第二个控制器”代替重置，也不要在旧回调里无条件清 pendingSeek。

### 4.3 `PPVideoAccelCache` 逐块扫描目录 → 闪存瓶颈、播放卡顿/自动暂停
- **现象**：登录态真实长视频播放数秒后自动暂停，播放按钮似乎无响应；监控中 AVPlayer rate 反复掉 0。
- **根因**：`storeUpstreamData:` 每个数据块回调末尾调用 `evictLocked`，每次都枚举并 `stat` 整个缓存目录（约 25 MB 时已有上百文件）并持同一把锁；iPhone 4s 闪存上代理吞吐不足，AVPlayer 数据饥饿。
- **现行防护**：新增 `_cachedBytes` 增量维护（首次/清空后只扫描一次），`evictLocked` 仅在确超 64 MB 上限时扫描淘汰；`storeUpstreamData` 流式热路径不再全目录扫描。
- **证据**：修复前 20 s 测试 14 次掉速、播放时间仅前进约 5 s；修复后 50 次采样 0 drops。

### 4.4 `AVPlayer` stall 后 `_playing` 与真实 `rate` 失步
- **现象**：AVPlayer 因缓冲/中断把 `rate` 降为 0，但 UI 仍显示“暂停/正在播放”，点按钮后先执行无效 pause，或完全不恢复；看起来“按钮没反应/视频自动停”。
- **根因**：`_playing` 仅由主动 `play/pause` 赋值；AVPlayer 自动 stall 不更新该标志；周期性时间回调在 stall 时可能不再触发；`viewDidDisappear` 又以相同 `mediaTag` 对共享播放器重复 pause，会冻结新详情。
- **现行防护**：
  - `PPPlayerController` 维护 `_wantsPlayback` 意图 + 主线程 2 Hz `NSTimer` 看门狗；仅当 `_wantsPlayback`、item 为 `ReadyToPlay`、未到末尾且实际 `rate < 0.01` 时重新 `play` 并设倍速；`_playing` 跟随实际 `rate`；失败/播放结束时清除播放意图并停看门狗。
  - 详情 `togglePlayPause:` 基于实际状态、动作前 `showControls`；删除 `viewDidDisappear` 的重复 pause，仅保留 `viewWillDisappear` 受控暂停。
  - `PPProgressStore` plist 写入移到串行后台队列，主线程不再每 3 s 做磁盘写；时间回调/看门狗状态变化时刷新播放按钮。
- **验收**：人为把 `AVPlayer.rate` 置 0 后看门狗 1 s 内恢复 1.00 且时间前进；20 s 监控 0 drops、主线程最大等待 6 ms。

### 4.5 回拖后迟到的 `AVPlayerItemDidPlayToEndTimeNotification` 误触发自动连播
- **现象**：从末尾回拖到中间后，立即被旧 end 通知当作播放结束，触发自动连播/切集或把进度带偏。
- **根因**：AVPlayer 的结束通知可能描述 seek 前的旧尾位置；旧 `handlePlayerEnd` 无条件设置 `_handlingEnd`、保存进度并 0.25 s 后 push 下一详情。
- **现行防护**：`handlePlayerEnd` 先比较 `current` 与 `duration`；若 `duration > 5.0` 且 `current < duration - 2.0`，记录 `DETAIL_END_STALE_IGNORED`，调用 `[_player play]` 恢复并刷新按钮后直接返回，不设置 `_handlingEnd`、不自动切。仅真实末尾才进入分P/相关推荐逻辑。
- **注意**：不要把该容忍窗口改得过小/过大；末尾 seek 仍要保留用户主动回拖后的播放能力。

### 4.6 真实动态流 Opus/文章卡片 `major.draw` 为 `NSNull` → `SIGABRT`
- **现象**：登录后切到动态页立刻闪退；4 份用户崩溃（15:29:30、15:31:03、15:31:28、15:42:17）均 `EXC_CRASH (SIGABRT)`。
- **根因**：真实 feed 含 Opus/文章等卡片，`major.draw`/`major.archive` 可能为 `NSNull`；旧 `PPDynamicItem -initWithDictionary:` 仅判 `!= nil` 就对 `draw` 发 `objectForKey:`/快速枚举，抛未捕获异常；异常回栈指向 `PPDynamicItem` → `PPDynamicAPI fetchFeedWithOffset:` → `PPDynamicsViewController reloadFeedReplace:` block。
- **现行防护**：对 `modules/author/dynamic/stat/major/archive/draw/opus/desc` 及 `items/pics` 全部 `isKindOfClass:` 校验后使用；仅在 `NSArray` 时遍历；每条动态解析包在 `@try/@catch` 中，异常只跳过该条并保留 `[无文本动态]`；Opus 卡片回退 `opus.title`；动态 feed 仍要求收到真实 `code=0` 条目。
- **验收**：登录态真实 feed `items=20`（视频 13 / 图片 2 / 其他 5），UI 渲染与截图无崩溃。

### 4.7 播放页手势吞掉按钮点击
- **现象**：播放页暂停/倍速/清晰度/全屏/返回点击无反应，或点一下控制条立即消失。
- **根因**：视频表面 `_playerContainer` 的单击/双击/长按手势覆盖在 UIButton 上；`singleTapped:` 与按钮同时触发并立即 `hideControlsNow`；旧 `_playing` 失步又让部分动作无效。
- **现行防护**：三种手势设置 `delegate = self`；`gestureRecognizer:shouldReceiveTouch:` 遍历触摸视图的父链，遇 `UIControl` 返回 `NO`；按钮/滑块触摸不再触发表面手势。`togglePlayPause:`、`selectQuality:`、`longPressed:` 等动作前调用 `showControls` 重置 4 s 隐藏计时；按钮文案/行为跟随真实 `rate`。
- **验收**：5 个按钮 `hitTest:` 均命中 `UIButton`；`sendActionsForControlEvents:UIControlEventTouchUpInside` 的暂停/恢复、倍速循环（1.00→1.25→…→1.00）、全屏进入/退出/状态栏恢复全部 PASS。物理手指手势仍需人工手测（见第 6 节）。

### 4.8 单文件 MP4 实际画质只有 720P/360P；`durl` 分段与 `backup_url` 镜像严格隔离
- **现象/事实**：单文件 MP4 实际只有 `720P (qn=64)` 与 `360P (qn=16)`，并没有 480P；若 UI 按固定列表显示 480P 会虚标并触发无可用流。
- **根因/约定**：`PPVideoAPI` 解析服务端 `quality`/`accept_quality` 时真实可用质量有限；多段 `durl` 不能拼接播放（iOS 6 AVPlayer 只播单文件）；镜像与正式候选的信任级别不同。
- **现行防护**：UI 必须以服务端/实际播放路线 `quality` 为准显示 720P/360P（`permission` 等字段只做展示不参与选流）；`durl.count > 1` 显式拒绝并尝试下一路线；只使用 `durl[0]` 与其 `backup_url[]` 作为候选；Akamai/mcdn 主机不改写；远端候选解析失败/超时按路线 watchdog 和 generation 换线。
- **注意**：不要为了“补全画质”伪造 480P 或改回多段 durl；画质切换保持当前进度并由新路线重新 seek。

### 4.9 匿名 UP 空间接口高频请求触发 B 站限流（`-1` / `-352`）
- **现象**：匿名访问 `/x/space/wbi/arc/search` 时偶发 `code=-1`/`-352`，重试窗口内仍可能失败；UI 若无限重试会卡死。
- **根因**：B 站风控/频率限制，非客户端崩溃或解析错误；短时间高频自动化请求更易触发。
- **现行防护**：`PPProfileAPI`/`PPSpaceViewController` 遇到限流展示错误/空态，不无限重试、不崩溃；测试使用较长冷却、换真实 UP 与控制请求次数（历史上冷却后 page1/page2 各 30 条）；真实人工浏览间隔足够时通常正常。不要通过伪造 WBI/绕过风控解决。

## 5. 真机验收基线数据汇总

> 除 `bugfix`/`screens` 外，Phase 1A–3 数字是历史封版阶段通过日志的基线（最终修复版没有重跑所有旧 phases 的完整套件）；最终登录态回归以 `bugfix`/`screens` 为准。所有数字均来自 `.theos/evidence/` 保留日志。

| 模式 | 结果 | 720P 起播 | 20 s 监控/播放 | RSS 峰值 | 新增崩溃 | 证据（`.theos/evidence/`） |
| --- | --- | --- | --- | --- | --- | --- |
| `phase1a` | **45/45 PASS** | A 16 s 未就绪自动切 C；C 自身 796 ms，总约 17.7 s | 无 20 s 专项；Seek 15 s：96.8→111.9 s，回调 1,761 ms；倍速/全屏/画质/缓存/评论/空间均过 | 157.0 MB；CPU 采样 2% | 0 | `phase1a-device.log`、`phase1a-crash-delta.txt` |
| `phase1b` | **35/35 PASS** | —（首页/搜索/布局） | 首页推荐 10/热门 20/排行 100/每周必看 48；单双列 10↔5 行；图片 JPEG 14,845 B 后清 0；搜索 17 条 | 22.5 MB；CPU 采样 73% | 0 | `phase1b-device.log`、对应 `verify/build` `.out`、`phase1b-crash-delta.txt` |
| `phase2` | **21/21 PASS** | —（账号/动态/个人） | 纯 C QR dark=13,504/total=32,400；auth_code+poll=86039；多账号增删切隔离、Cookie 解析、心跳参数、匿名空态 PASS；真实登录态当时未测 | 17.7 MB | 0 | `phase2-device.log`、对应 `verify/build` `.out`、`phase2-crash-delta.txt` |
| `phase3` | **20/20 PASS** | A **1,896 ms**；B **879 ms**；C **600 ms** | A 连续 6 次 Seek 最大 328 ms；B Seek 314 ms；C Seek 368 ms；每条路线后代理活跃=0；URL Scheme/图标/内存警告/滚动压力通过；代理峰值连接 2 | 52.7 MB；CPU 采样峰值 175% | 0 | `phase3-device.log`、对应 `verify/build` `.out`、`phase3-crash-delta.txt` |
| `bugfix`（登录态，最终修复版临时自测构建） | **17/17 PASS** | 新视频 `BV1zeyfzFEz3` Route A **4,922 ms**；自动起播 `rate=1.00` | **20 s：50 次采样，0 drops，0 unrecovered**；主线程最大等待 **6 ms**；人为 stall 1 s 内恢复；5 按钮命中 + target/action 暂停/恢复/倍速/全屏 PASS；动态 20 条 | 117.1 MB | 0 | `bugfix-20261217-v7-device.log`、`bugfix-20261217-v7-crash-*.txt` |
| `screens`（登录态，最终修复版临时自测构建） | **7/7 PASS** | Route C **1,518 ms**，`playing=1 rate=1.00` | 10 张屏均 `UIGetScreenImage` 640×960；搜索 17 条、评论 20 条、动态 20 条 `showsLoginPrompt=0`；视频时间正常前进 | 未单独记录 | 0 | `screens-20261217-v2-device.log`、`screens-20261217-v2-crash-*.txt`、`.theos/evidence/bugfix-20261217/` |

### 5.1 最终修复版发布/门禁证据
- `release-verify.out`：五项门禁全部 `PASS`，末行 `VERIFY PASSED: five gates green`；`build_mode=0 PPAutotestRunner=0 trigger=0`。
- `release-build.out`：`BUILD OK`、`ENABLE_AUTOTEST=0`、deb 路径/大小与正式包一致。
- `device-final-state.txt`：`Status: install ok installed`、`Version: 1.1.0`、trigger 不存在、账号 plist 约 1,339 B。
- `release-launch-device.log`：17:06:05 正式版 launch/openURL/becameActive 记录。
- 真实登录态流水：`logged_in=1 accounts=1`；动态 20 条；历史/我的截图；示例 `BV16EmUz3EH1` 读取到 176.0 s 续播位置（说明云端/本地续播读取路径生效）；新视频播放与会话稳定。
- 新增崩溃判定：各最终 `*-crash-delta.txt` 为 0 字节（`CrashReporter` 前后差集为空）；`CrashReporter` 里 4 份用户侧崩溃是修复前动态解析问题，保留作证据；3 份试错期测试临时窗口崩溃已清理。

### 5.2 已保留的证据清单（2026-12-17 清理后）
- `.theos/evidence/` 根：`AUTONOMOUS_REPORT.md`；修复后正式归档 `.deb`；六个必需 device log：`phase1a-device.log`、`phase1b-device.log`、`phase2-device.log`、`phase3-device.log`、`bugfix-20261217-v7-device.log`、`screens-20261217-v2-device.log`；对应 crash 差量（v7/screens-v2 含 before/after/delta）；phase1b/2/3 最终 build/verify `.out`；`CLEANUP-20261217.md`。
- `.theos/evidence/bugfix-20261217/`：`PiliPlusIOS6_device_screens_contact_sheet.png`（1368×1840）；`screens/`（10 张原始 PNG + 旋转还原的 `06_fullscreen_landscape_upright.png`）；`release-verify.out`、`release-build.out`、`device-final-state.txt`、`release-launch-device.log`；4 份用户侧原始崩溃 plist（15:29/15:31/15:42）。
- 已清理（不再存在）：`.theos/obj`、`_`、`_tmp`、`swift`、`fakeroot`、`check_deb_icons`、`LegacyNetworkKit` 构建缓存、全部试错脚本/日志；`packages/` 中 v0.1–v0.4 旧包；evidence 中旧版 autotest/release `.deb`、Phase 0 日志、v1–v6 试错日志、旧版 screens 日志、3 份测试期崩溃、`nm.txt`/`device-app.log`、重复 `.deb`；顶层临时 `evidence/` 目录。
- 当前磁盘占用（含本次文档整理最终态）：`PiliPlus-ios6` 总计 **12,312,036 B（约 11.74 MiB）**，其中 `.theos/` 9,139,577 B、`packages/` 2,177,904 B；清理前总计 70,801,409 B（67.52 MiB）。详见 `.theos/evidence/CLEANUP-20261217.md`。

## 6. 待人工验证项与下一步候选方向

### 6.1 仍需端到端人工确认（不要写成“已验证”）
| 项目 | 现状/风险 | 建议验证 |
| --- | --- | --- |
| TV 扫码成功路径（`code=0` 后保存 token/cookies 并切换账号） | 真机扫码登录已由用户完成（现有 1 账号），但自动化未触发 `0` 成功；无法保证 expiring 路径无回归 | 在“我的→切换账号/TV 扫码”用手机 B 站客户端实扫一次，确认成功后刷新“我的”资料与动态；观察日志不含凭据 |
| TV 二维码过期自动刷新（`86038`） | 代码已实现，但自动测试只覆盖 auth_code 与 `86039` 一次 poll；未实际等待过期 | 不确认二维码，等待过期确认自动换码且 poll 恢复；离开页面后轮询应停止 |
| 真实 Cookie 导入 | 解析器/校验接口/落盘离线测过，未用真实凭据在设备端到端导入（清理任务也不做） | 用有效 Cookie 在“Cookie 导入”粘贴校验，成功后回“我的”确认，不打印 Cookie/Token |
| 多账号切换/删除/匿名态 | 自动测试用本地测试账号通过；真实登录账号只有 1 个，本轮未切匿名/删除 | 如需验证，请先确认备份/不删现有账号；UI 切换后确认动态/我的隔离，匿名态显示引导与登录按钮 |
| 稍后再看/收藏夹登录态真实数据 | 观看历史与我的页在登录态截图已验证；稍后再看/收藏夹真实数据未在本轮端到端检查 | 我的→稍后再看/我的收藏夹逐项打开与点视频起播；只读无增删改 |
| 心跳服务端落库/云端续播回写 | 代码路径执行、详情读取到 176.0 s 续播位置；未校验 B 站服务端是否记录新的心跳 | 登录播放 20–30 s 暂停/退出，等待后从历史/其他页面重新打开确认进度；不要打印凭据 |
| 物理手势 | 按钮已通过 `hitTest` + target/action 自动化；真实手指点击/双击左右 Seek/长按 2.0x/滑块拖动/视频表面单击显隐尚未物理自动化 | 按总报告 6.1 节在播放页逐项手测；若按钮仍不响应，记录视频 BV、按钮、时刻与界面状态 |
| 完整视频播完自动连播 | `handlePlayerEnd` 与分P/相关自动切换已实现并有迟到 end 回调保护；未在最终修复版完整连续等待到结束并观察下一段 UI | 选一个短视频从 0 播到结束，确认自动进相关的下一个详情/分P且可返回；另试从末尾回拖，确认不误触发 |
| 评论排序/相关推荐 UI 点击/物理滚动 | 评论数据加载与切换由 `screens`/`sendActions` 部分覆盖，真实触摸未自动化 | 手测热度/最新切换、楼中楼、相关推荐点击 |
| 旧 Phase1A–3 全量套件在最终修复版上的重跑 | 最终修复版重点做了登录态 `bugfix`/`screens`；旧 phases 数字为历史基线；修改公共代码后仍建议在正式发布前重跑所选套件 | 如继续改公共代码，按影响面跑 `phase1a`/`phase1b`/`phase2`/`phase3`；不要用登录账号做可能切换/删除账号的 phase2 测试（除非先备份账号/理解行为） |

### 6.2 下一步候选方向（按用户优先级选择，勿擅自扩展范围）
1. **人工手测反馈精修**：先按 `.theos/evidence/AUTONOMOUS_REPORT.md` 第 6.1 节验证三类已修问题；根据反馈再动代码（当前代码基线 `0c2b73d`，任何功能修改都从独立分支/提交开始，保留本交接基线）。
2. **UI/交互细节**：大字号/旧设备触摸热区、评论与搜索滚动帧率、更多空态/错误文案、设置文案（注意保持早期 B 站白粉蓝与纯 Frame 约束）。
3. **Phase 4 直播（v1.1.0+）**：先更新 `DEVELOPMENT_PLAN.md` 并征得用户同意；激活首页“直播”占位，实现只读直播列表/搜索/HLS 只读播放；仍不做 WebSocket 弹幕、礼物或写交互；评估 iOS 6 HLS/M3U8 兼容性与老设备硬解性能。
4. **发布工程化**：将修复纳入新版本号（当前 `control` 仍 1.1.0；若发新版需同步 README/HANDOFF/报告包哈希/大小），推送前先清空 `.theos/` 与隐私截图并做秘密扫描，用户明确授权后才 `git push` 与同步主仓库 README。
5. **测试基础设施**：可把 `bugfix`/`screens` 之外的长稳测试（60 分钟播放、掉速统计、弱网/断网切换、真扫码过期）做成独立人工或可重复脚本；不要将 `UIGetScreenImage` 或自测代码带入正式版。
6. **依赖升级/现代化**：不在当前路线内；iOS 6 兼容为第一优先，不引入 iOS 7+ API 或 WebP/HEVC/DASH。

## 7. 高频命令速查

### 7.1 WSL2 构建与门禁（必须从项目根执行）
```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6

# 正式版（最终交付/部署前务必最后跑这组）
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh

# 自测版（仅测试用；会覆盖 packages/ 最新包）
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh

# 从 Windows 一次调用
wsl -d Ubuntu-26.04-LTS -- bash -lc 'cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6 && ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh'
```

- 构建日志：`.theos/build-autotest-0.log`（正式）/`.theos/build-autotest-1.log`（自测）；构建缓存清理后会自动重建。
- `verify.sh` 读取 `packages/` 中最新 `com.piliplus.ios6_*.deb`；若输出包含 `VERIFY PASSED: five gates green` 才算通过。
- 改动 `Resources/`、Info.plist、图标/布局时必须整包 `build.sh && deploy.sh`（`scripts/dev.sh` 只热替换可执行文件）。

### 7.2 真机部署与自测
```bash
export DEVICE_IP=192.168.1.101
export DEVICE_PW='<设备 root 密码>'
export SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
  -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
  -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"

bash scripts/deploy.sh                    # 安装 packages/ 最新 deb（dpkg -i + uicache）
bash scripts/autotest.sh bugfix           # 需自测版已安装；默认最长 600 s
AUTOTEST_MAX_WAIT=420 bash scripts/autotest.sh screens
bash scripts/autotest.sh phase1a          # 其他模式：proto|poc|phase1a|phase1b|phase2|phase3|bugfix|screens
```

- 自测通过判定：日志出现 `summary: checks=N failures=0` 与 `autotest: DONE`；脚本同时对比 CrashReporter 增量应为 0 并清 trigger。
- 自测结束后重装正式版：`ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh && bash scripts/deploy.sh`；再清 `/var/mobile/piliplus_autotest.trigger` 并 `uiopen 'piliplus://'` 拉起。
- 设备日志：`/var/mobile/PiliPlusIOS6.log`；崩溃：`/var/mobile/Library/Logs/CrashReporter/PiliPlusIOS6_*.plist`；trigger：`/var/mobile/piliplus_autotest.trigger`；账号文件：`/var/mobile/Library/Application Support/PiliPlusIOS6/PPAccounts.plist`（**只读保护，禁止清空/覆盖**）。
- 宿主临时输出：顶层 `evidence/autotest.log`、`evidence/crash-*.txt`（被忽略，可清理）；最终证据需手动从设备取回到 `.theos/evidence/`，截图留 `.theos/evidence/bugfix-20261217/screens/` 且不入 Git。
- 设备 SSH 使用旧算法，脚本已带 `sshpass` 与 `diffie-hellman-group1-sha1`/`ssh-rsa` 参数；设备需已解锁并建立连接（25 s 超时）。

### 7.3 URL Scheme 与日志/文档速查
```text
piliplus://video/<bvid>    首页 Tab 推入视频详情
piliplus://search?q=<编码词> 搜索 Tab 并立即搜索
piliplus://space/<mid>     首页 Tab 推入 UP 空间
piliplus://settings        我的 Tab 推入设置
piliplus://me / dynamics|feed / home
```

- URL 拉起：`ssh` 到设备后 `/usr/bin/uiopen 'piliplus://...'`。
- 报告：`.theos/evidence/AUTONOMOUS_REPORT.md`（最新第 0 节 + 第 6.1 节手测）。
- 清理/保留清单：`.theos/evidence/CLEANUP-20261217.md`。
- 任何代码/文档修改先 `git status --short`；不得把 `.theos/`、`packages/`、`evidence/`、`*.log` 或截图加入 Git；代码区（`Sources/ Resources/ Makefile control layout/ scripts/`）非用户明确要求保持零改动。
- 本地提交（不 push）：`git add PiliPlus-ios6/ && git commit -m "..."; git status --short` 必须为空；未经授权不运行关机/重启或任何设备操作。
