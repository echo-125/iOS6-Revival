# PiliPlus-ios6（`v1.0.0`）

面向已越狱 **iPhone 4s（`iPhone4,1` / iOS 6.1.3 / armv7 / 512 MB RAM / 320×480 pt）** 的原生 Objective-C 第三方 B 站客户端。定位是**专职前台看片终端**：不追求后台多任务或现代 iOS 特性，界面使用纯 Frame 布局与原生 UIKit 控件。

## 当前封版基线（2026-12-17 登录后修复重构建）

| 项目 | 当前值 |
| --- | --- |
| 版本 | `v1.0.0`（登录后修复重构建；`control` 版本号仍为 `1.0.0`） |
| 代码基线 | `0c2b73d0f964d505862ed2760e598a8d340094ca`（短 `0c2b73d`；本地 `main`，未推送） |
| 最新正式包 | `packages/com.piliplus.ios6_1.0.0_iphoneos-arm.deb`（`ENABLE_AUTOTEST=0`） |
| 正式包体积 / SHA-256 | **2,177,904 B** / `c136fe5ebf56f62be8abe7a785a2b5fd4f2545b2d77711dc77a009c7ad502e33` |
| 门禁 | `verify.sh`：**五项 iOS 6 门禁全绿**；`build_mode=0 PPAutotestRunner=0 trigger=0` |
| 登录态真机回归 | `bugfix` **17/17 PASS**、`screens` **7/7 PASS**；两轮新增崩溃均为 0 |
| 设备状态 | iPhone 4s `192.168.1.101` 已安装修复后正式版；trigger 已清；保留 1 个已登录账号（不做任何重置） |
| 权威契约 | [`DEVELOPMENT_PLAN.md`](DEVELOPMENT_PLAN.md)（最高规范） |
| 新对话交接 | [`HANDOFF.md`](HANDOFF.md)（单文件接手：快照、模块地图、红线、防回归决策、验收基线与命令） |
| 总报告 | [`.theos/evidence/AUTONOMOUS_REPORT.md`](.theos/evidence/AUTONOMOUS_REPORT.md) |
| 原型审计（只读） | `/mnt/d/workspace/flutter/piliplus_ios6_audit.md`；接口字段参考 `/mnt/d/workspace/flutter/PiliPlus` |

> `.theos/`、`packages/`、`evidence/` 与 `*.log` 均被 `.gitignore` 忽略，不进入 Git。含个人资料的截图只能留在 `.theos/evidence/`，严禁 `git add -f`。

## 阶段与已完成功能

| 阶段 | 版本 | 已交付内容 |
| --- | --- | --- |
| Phase 1-A | v0.3.0 | 视频代理、64 MB 有界加速缓存、视频详情/硬解 `AVPlayer`/全屏/倍速/Seek、只读评论与楼中楼、UP 主只读空间 |
| Phase 1-B | v0.3.5 | 早期 B 站浅色视觉、4-Tab 导航、首页四路发现 + 直播占位、搜索全链路、单/双列、极简设置、图片缓存 |
| Phase 2 | v0.4.0 | 多账号存储、TV 扫码（纯 C 位图二维码）与 Cookie 导入、只读关注动态、我的/未读汇总/历史/稍后再看/收藏夹、云端心跳与续播 |
| Phase 3 | v1.0.0 | Route A/B/C 回归、连续 Seek/列表滚动压测、URL Scheme、图标与内存警告收口、正式封版 |
| 登录后修复 | v1.0.0 重构建 | 修复播放卡顿/状态失步、动态解析崩溃、播放控件手势冲突与附带 UI 问题；证据见总报告第 0 节 |

### 模块清单

- **根导航** `PPRootTabBarController`：原生 `UITabBarController`，4 个 Tab：**首页 / 搜索 / 动态 / 我的**；粉色选中态、原生导航栏；处理 `piliplus://` 深链。
- **首页** `PPHomeViewController`：`推荐 / 热门 / 排行 / 每周必看 / 直播`。前四项走真实 JSON 接口，支持下拉刷新与滚动加载；**直播仅显示占位文案且不发任何直播网络请求**。默认单列（88 pt 行高），设置可切双列（156 pt 行高、每行 2 卡）。
- **搜索** `PPSearchViewController`：热词/默认词、300 ms 防抖建议、本地历史（单条左滑删除、一键清空）、视频搜索（综合/最多播放/最新 + 时长筛选）、用户搜索、纯数字 UID 直达 UP 空间。
- **视频详情** `PPVideoDetailViewController`：顶部 320×180 硬件解码 `AVPlayer` + 手动横屏全屏；0.5x–2.0x 倍速；双击左右 ±10 s、长按 2.0x、滑块 Seek；本地/云端续播；按服务端真实 `quality` 显示 **720P(qn=64) / 360P(qn=16)**；Route A→C→B 容灾；分 P、相关推荐与自动连播。下方“简介 / 评论”分段；评论纯 HTTP（`/x/v2/reply/main`、`/x/v2/reply`、`/x/v2/reply/wbi/main` 兜底 + `/x/v2/reply/reply` 楼中楼）只读分页。
- **UP 主空间** `PPSpaceViewController`：名片 `/x/web-interface/card` + 投稿 `/x/space/wbi/arc/search`，只读分页，点击投稿直达播放。
- **动态** `PPDynamicsViewController`：未登录显示引导；登录后只读展示关注动态的视频（封面点击进播放页）和图片动态（缩略图点击进查看器，支持双指/双击缩放、单击关闭）；Opus/文章/其他卡片降级为极简文字。
- **我的** `PPMeViewController`：资料卡、未读通知纯文本汇总（`/x/msgfeed/unread`）、观看历史、稍后再看、我的收藏夹只读列表、设置入口、TV 扫码与 Cookie 导入入口；只读列表由 `PPUserVideoListViewController` / `PPFavFolderViewController` / `PPImageViewerViewController` 承载。
- **账号** `PPAccountManagerViewController`、`PPTVLoginViewController`、`PPCookieImportViewController`：多账号切换/删除/匿名隔离、纯 C 二维码 TV 登录（`86039` 等待、`86038` 过期换码、`0` 成功后同时保存 access/refresh token 与 cookies）、Cookie 解析与校验；凭据不打印、不写入证据。
- **设置** `PPSettingsViewController`：单/双列开关、手动 CDN 白名单（自动/阿里/腾讯/华为/海外/Akamai；Akamai 与 mcdn 永不改 Host）、图片缓存与视频加速缓存实时占用、分别/一键清空。
- **播放内核**：`PPVideoProxyServer`（本地代理、候选镜像、失败重试、5 s/16 KB/s 启动期低速监视）、`PPVideoAccelCache`（`Library/Caches/PPVideoAccelCache/`，64 MB 有界、256 KB 分块、LRU、增量占用统计、仅完整覆盖请求 Range 才回 206）、`PPPlayerController`（全局单例、底层 `AVPlayer` 失活重置、实际 `rate` 同步、2 Hz 看门狗）。
- **网络与数据**：`PPNetworkClient` 封装 `LegacyNetworkKit`（静态链接）；`PPWbiSigner`、`PPAppSigner`、`PPRiskInit`、`PPQueryCodec`、`PPHeartbeatManager`、`PPPreferences`、`PPProgressStore`、`PPProcessMetrics`、`PPQRCodeGenerator`；API 层 `PPFeedAPI`、`PPVideoAPI`、`PPReplyAPI`、`PPAuthAPI`、`PPDynamicAPI`、`PPProfileAPI`、`PPPersonalAPI`；图片层 `PPImageCache`/`PPImageView`。
- **真机自测**：`Sources/Debug/` 仅在 `ENABLE_AUTOTEST=1` 编译；`PPAutotestRunner` 支持 `proto`、`poc`、`phase1a`、`phase1b`、`phase2`、`phase3`、`bugfix`、`screens` 模式。正式版不含自测符号。

## 功能边界（严格区分已做 / 不做 / 预留）

### 明确不做（本轮及后续不得擅自加入）

- 全部弹幕与任何弹幕开关/渲染；番剧/影视 PGC；CC 字幕；AI 视频总结；SponsorBlock；高能进度条。
- 离线视频下载保存；任何社区写交互（点赞、投币、收藏、三连、关注、发评、发动态、私信）。
- 密码/短信/极验登录；CDN 测速；自定义主题/Tab；WebDAV/备份导出；检查更新。
- 多段 `durl`、FLV、DASH、HEVC、AV1、WebP 图片；直播真实取流。

### 预留入口

- **Tab 1 首页的“直播”分段**仅保留清晰占位入口，为 Phase 4 预留；切换时清空列表、不发直播请求、不展示直播内容。
- 后续 Phase 4（`v1.1.0+`）可按契约激活直播列表/搜索/HLS 只读播放，但仍不做 WebSocket 弹幕与礼物。

## 工程红线（不可逾越）

- **五项 iOS 6 门禁**：`armv7` `ARM V7 EXECUTE PIE`；`LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1`；SHA-1 签名（`Hash choices=sha1`）；`.deb` 的 `data.tar.gz` gzip 压缩；六类禁用符号计数为 0，另校验 `ca-bundle.crt`、`LegacyNetworkKit` 静态链接与 self-test=0 时无自测符号。
- **六类禁用符号**：`NSURLSession`、`MPRemoteCommandCenter`、`UIVisualEffectView`、`NSLayoutConstraint`、`CIQRCodeGenerator`、`UIAlertController`。二维码必须是 `PPQRCodeGenerator` 纯 C 位图编码器；禁止 AutoLayout 与离屏渲染特效。
- **视觉**：早期 B 站白底 + 粉 `#FB7299` / 蓝 `#00A1D6`，原生 `UINavigationBar`/`UITabBar`，纯 Frame 布局（320×480 pt 画布）。
- **协议与媒体**：API 固定 `Accept-Encoding: gzip`（禁 `br`）；视频只播单文件 H.264/AAC MP4，`durl.count == 1`，仅 `durl[0]` + `backup_url[]` 作镜像候选，多段直接换线；图片强制 JPG 裁剪，`hdslb.com` / `biliimg.com` 跳过 Cookie。
- **安全**：`SESSDATA`、`bili_jct`、`access_key`、`refresh_token` 与完整 Cookie 不写入日志/证据/文档；只改 `PiliPlus-ios6/`，不改 `LegacyNetworkKit/` 等兄弟目录；本地提交，严禁擅自 `git push` 或关机。

### 登录后修复的防回归要点（详见 `HANDOFF.md` 第 4 节）

- 视频加速缓存不逐块扫描目录（增量 `_cachedBytes`）；只在缓存完整覆盖请求 Range 时返回 206，禁止短 206。
- 失败/换线必须重置底层 `AVPlayer` 并用 `_routeGeneration` 隔离迟到回调；播放意图由 2 Hz 看门狗维护，`_playing` 跟随真实 `rate`。
- 动态解析对 `major.archive/draw/opus`、`items/pics` 做类型判断，单条 `@try/@catch`。
- 视频表面手势识别通过 `UIGestureRecognizerDelegate` 放行 `UIControl`；按钮动作先 `showControls`。

## 构建与门禁

工具链：WSL2（Ubuntu-26.04-LTS）+ Theos（`/root/theos`）+ `iPhoneOS6.1.sdk` + `clang 11.1.0`；静态依赖 `../LegacyNetworkKit` 只读复用。

```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6

# 正式版（最终交付必须用这个模式）
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh

# 自测版（仅用于真机自动化；产物同样写入 packages/ 最新文件）
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh
```

- `scripts/build.sh` 会清理并重新打包，将最新包写入 `packages/`；当前最新文件必须是 `packages/com.piliplus.ios6_1.0.0_iphoneos-arm.deb`。
- `scripts/verify.sh` 默认检查 `packages/` 中最新 `.deb`；五项门禁 + 额外检查全部输出 `PASS` 才算通过。
- **自测完成后务必重新执行 `ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh`**，再执行部署，避免把自测版留在手机上或让 `packages/` 最新包变成自测版。
- 构建日志写入 `.theos/build-autotest-0.log` 或 `.theos/build-autotest-1.log`；这些构建缓存/日志是可再生临时产物，清理后可重新生成。

## 部署与真机自测

```bash
export DEVICE_IP=192.168.1.101
export DEVICE_PW='<设备 root 密码>'
export SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
  -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
  -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"

bash scripts/deploy.sh                 # 安装 packages/ 最新 deb（dpkg -i + uicache）
bash scripts/autotest.sh <mode>        # 安装自测版后运行；默认最长等待 600 s
AUTOTEST_MAX_WAIT=420 bash scripts/autotest.sh bugfix
```

- `scripts/autotest.sh <mode>` 写入 `/var/mobile/piliplus_autotest.trigger` 并通过 `piliplus://` 启动，轮询 `/var/mobile/PiliPlusIOS6.log`，比较 `/var/mobile/Library/Logs/CrashReporter` 增量为 0 后判定 PASS 并清理 trigger；其原始临时输出在顶层 `evidence/`（被忽略，可随时清理）。
- 可用模式：`proto`、`poc`、`phase1a`、`phase1b`、`phase2`、`phase3`、`bugfix`、`screens`。`phase1a` 覆盖播放/Seek/缓存/评论/空间代理检查；`phase1b` 首页/搜索/布局；`phase2` 多账号/二维码/动态/我的空态/心跳构造；`phase3` 三路线与压力回归；`bugfix` 为登录态播放与动态修复回归（17 项）；`screens` 抓取 10 屏设备帧缓冲截图（7 项）。
- 正式版部署后：确认 trigger 已清理（`/var/mobile/piliplus_autotest.trigger` 不存在），用 SSH 执行 `/usr/bin/uiopen 'piliplus://'` 拉起前台首页。**不要在未备份/未确认的情况下清理或覆盖 `/var/mobile/Library/Application Support/PiliPlusIOS6/PPAccounts.plist`**。
- 设备需已解锁且主机能在 25 s 内建立 SSH；具体 `sshpass`/iOS 6 SSH 参数已写在脚本中。
- 真机自测最终证据位于 `.theos/evidence/`（被忽略）；包含个人界面截图的 `screens/` 与合成图不得进入 Git。2026-12-17 已按白名单清理旧构建、旧版包与试错日志；最终保留清单见 `.theos/evidence/CLEANUP-20261217.md`。

## URL Scheme 速查

```text
piliplus://video/<bvid>     -> 首页 Tab 推入视频详情
piliplus://search?q=<词>    -> 搜索 Tab 并立即搜索（q 需 URL 编码）
piliplus://space/<mid>      -> 首页 Tab 推入 UP 空间
piliplus://settings         -> 我的 Tab 推入设置
piliplus://me               -> 我的 Tab
piliplus://dynamics|feed    -> 动态 Tab
piliplus://home             -> 首页 Tab
```

## 源码导览

- `Sources/App/`：`main.m`、`PPAppDelegate`（应用入口、URL 转发、内存警告、启动自测入口）。
- `Sources/Core/`：`PPNetworkClient`、`PPCookieStore`、`PPWbiSigner`、`PPAppSigner`、`PPRiskInit`、`PPQueryCodec`、`PPHeartbeatManager`、`PPPreferences`、`PPProgressStore`、`PPProcessMetrics`、`PPQRCodeGenerator`。
- `Sources/API/`：`PPFeedAPI`、`PPVideoAPI`、`PPReplyAPI`、`PPAuthAPI`、`PPDynamicAPI`、`PPProfileAPI`、`PPPersonalAPI`、`PPAPIConstants`。
- `Sources/Media/`：`PPVideoProxyServer`、`PPVideoAccelCache`、`PPPlayerController`。
- `Sources/Image/`：`PPImageCache`、`PPImageView`。
- `Sources/UI/`：所有页面与 `PPTheme`（白 `#FFFFFF` + 粉 `#FB7299` + 蓝 `#00A1D6`）、`PPVideoCell`。
- `Sources/Debug/`：`PPAutotestRunner`、`PPAutotestPhase1A/1B/2/3`、`PPAutotestBugfix`（仅 `ENABLE_AUTOTEST=1`）。
- `Sources/` 共 97 个 `.h/.m` 文件，约 1.36 万行；完整模块地图、数据流与踩坑记录见 [`HANDOFF.md`](HANDOFF.md)。

## 文档与证据

- [`DEVELOPMENT_PLAN.md`](DEVELOPMENT_PLAN.md)：最高权威开发计划与工程规格（已由旧双后缀文件名统一为单后缀）。
- [`HANDOFF.md`](HANDOFF.md)：新对话单文件交接（快照、架构、红线、9 条防回归决策、验收基线、待验证项、命令速查）。
- [`.theos/evidence/AUTONOMOUS_REPORT.md`](.theos/evidence/AUTONOMOUS_REPORT.md)：开发/封版/登录后复测总报告（含最新修复与第 6.1 节人工重点手测）。
- `.theos/evidence/` 保留的代表性验收日志：`phase1a-device.log`、`phase1b-device.log`、`phase2-device.log`、`phase3-device.log`、`bugfix-20261217-v7-device.log`、`screens-20261217-v2-device.log` 及对应构建/门禁/崩溃差量；当前正式版归档 `.theos/evidence/PiliPlusIOS6_1.0.0_release_20261217-fixed.deb` 与 `packages/` 最新版哈希一致。
- 已清理的旧中间文件（Phase 0 日志、v0.1–v0.4 及旧 v1.0.0 `.deb`、试错日志 `bugfix-*-v1..v6`、3 份测试框架自身崩溃日志、`.theos/obj`/`_` 等）不再存在；报告索引中保留的旧路径已标注“已归档清理”。
