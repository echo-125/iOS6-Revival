# PiliPlus-ios6 (`v1.0.0`)

面向已越狱 **iPhone 4s（`iPhone4,1` / iOS 6.1.3 / armv7 / 512 MB RAM / 320×480 pt）** 的原生 Objective-C 第三方 B 站客户端。定位是**专职前台看片终端**：不追求后台多任务或现代 iOS 特性，所有界面使用纯 Frame 布局与原生控件。

## 版本与阶段

| 阶段 | 版本 | 内容 |
| --- | --- | --- |
| Phase 1-A | v0.3.0 | 播放代理快切、64 MB 有界视频加速缓存、视频详情/硬解播放器/全屏/倍速/Seek、只读评论与楼中楼、UP 主只读空间 |
| Phase 1-B | v0.3.5 | 早期 B 站浅色视觉、4-Tab 根导航、首页四路发现+直播占位、搜索全链路、单/双列、极简设置、图片缓存改进 |
| Phase 2 | v0.4.0 | 多账号存储、TV 扫码（纯 C 二维码位图）与 Cookie 导入、只读关注动态、我的/未读汇总/历史/稍后再看/收藏夹、云端心跳与续播 |
| Phase 3 | v1.0.0 | Route A/B/C 回归、连续 Seek/列表滚动压测、URL Scheme、图标与内存警告收口、正式封版 |

## 根结构与页面

- `PPRootTabBarController`：原生 `UITabBarController`，4 个 Tab：**首页 / 搜索 / 动态 / 我的**；粉色 `tintColor`、白色内容底、系统原生导航栏。
- **首页** `PPHomeViewController`：`推荐 / 热门 / 排行 / 每周必看 / 直播`。前四项走真实 JSON 接口并有下拉刷新与滚动加载；`直播`仅显示占位文案且不发任何直播网络请求。默认单列（88 pt 行），设置中可切双列（156 pt 宫格，每行 2 卡）。
- **搜索** `PPSearchViewController`：热搜/默认词、300 ms 防抖搜索建议、本地搜索历史（单条左滑删除、一键清空）、纯数字 UID 直达 UP 空间、视频搜索（综合/最多播放/最新发布 + 时长筛选）、用户搜索。
- **动态** `PPDynamicsViewController`：未登录显示登录引导；登录后只读展示关注动态中的视频（16:9 封面点击直达播放）和图片动态（JPG 缩略图，点击进大图查看器，支持双指/双击缩放、单击关闭）。不展示点赞、转发、评论等写交互。
- **我的** `PPMeViewController`：资料卡（`/x/web-interface/nav`）、未读通知**纯文本汇总**、观看历史、稍后再看、收藏夹只读列表、设置入口、TV 扫码与 Cookie 导入入口。
- **视频详情** `PPVideoDetailViewController`：顶部 320×180 硬解 `AVPlayer` + 手动横屏全屏、`0.5x–2.0x` 倍速、双击快进退、长按 2.0x、进度条 Seek、本地续播、服务端真实画质（720P/360P）切换、Route A→C→B 容灾、分P/合集选集、相关推荐与自动连播。下方“简介 / 评论 (N)”分段；评论纯 HTTP（`reply/main`、`reply`、`reply/wbi/main` 兜底）并支持楼中楼分页。
- **UP 主空间** `PPSpaceViewController`：名片 `/x/web-interface/card` 与 `/x/space/wbi/arc/search` 投稿分页，只读。
- **设置** `PPSettingsViewController`：单/双列开关、手动 CDN 白名单（自动/阿里/腾讯/华为/海外/Akamai，Akamai 与 mcdn 永不改 Host）、图片缓存与视频加速缓存实时占用、分别或一键清空。

## 工程红线与边界

- 目标 `armv7`、`LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1`、SHA-1 签名、`.deb` gzip 压缩、`ca-bundle.crt` 随包、`LegacyNetworkKit` 静态链接。
- 禁止：AutoLayout、任何 iOS 7+ API、`NSURLSession`、`CIQRCodeGenerator`、`UIAlertController`、离屏渲染特效等；二维码由 `PPQRCodeGenerator` 纯 C 位图编码器绘制。
- API 请求固定 `Accept-Encoding: gzip`；视频代理只接受单文件 H.264/AAC MP4（`durl.count == 1`、`codecid=7`、`mp4`），遇多段 `durl` 直接尝试下一条路线；图片域名不注入 Cookie，且只缓存 JPG 裁剪图。
- 视频代理：单节点 `connectTimeout=4s`、`LOW_SPEED_TIME=5s` + 16 KB/s/5s 监视；仅 `durl[0]` 与其 `backup_url[]` 作为镜像候选。
- 临时缓存：`Library/Caches/PPVideoAccelCache/`（64 MB 有界、256 KB 分块、LRU、清空代数隔离）与 `Library/Caches/PPImageCache/`（内存 10 MB / 磁盘 32 MB 有界、JPG、LRU）。
- 禁止功能包括：全部弹幕与开关（已移除探测/PoC 模块）、PGC/番剧、字幕、AI 总结、下载保存、所有写交互、密码/短信/极验登录、CDN 测速、主题/Tab 自定义、备份导出、检查更新、直播真实取流。
- 凭据（SESSDATA / bili_jct / access_key / refresh_token / 完整 Cookie）不写入日志或证据文件。

## 构建与门禁

工具链为 WSL2（Ubuntu 26.04-LTS）+ Theos + iPhoneOS6.1.sdk + clang 11.1.0，静态依赖位于 `../LegacyNetworkKit`（只读、不修改）。

```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh
```

`verify.sh` 对解包后的二进制检查五项门禁：`ARM V7 EXECUTE PIE`、`version 6.0 / sdk 6.1`、`Hash choices=sha1`、六类 iOS 7+ 禁用符号计数为 0、`gzip` 压缩；另附加检查 `ca-bundle.crt`、静态 `LegacyNetworkKit`、图标/Info.plist、以及 `ENABLE_AUTOTEST=0` 时 `PPAutotestRunner` 与 trigger 字面量为 0。

自测触发（自测版构建）：`/var/mobile/piliplus_autotest.trigger` 写入模式名后通过 `piliplus://` 启动。宿主脚本 `scripts/autotest.sh <mode>` 会轮询日志、比较 CrashReporter 并清理 trigger；建议用 `AUTOTEST_MAX_WAIT` 控制超时。模式：`proto`/`poc`（Phase 0 回归）、`phase1a`、`phase1b`、`phase2`、`phase3`。

## 真机部署

```bash
export DEVICE_IP=192.168.1.101
export DEVICE_PW=alpine
export SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
  -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
  -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
bash scripts/deploy.sh            # scp -O + dpkg -i + uicache
bash scripts/autotest.sh phase1b  # 真机自测（自测版安装后）
```

正式版部署后清理 `/var/mobile/piliplus_autotest.trigger`，通过 SSH 执行 `/usr/bin/uiopen 'piliplus://'` 拉起前台首页（设备需解锁且主机能连 25 秒内建立 SSH）。

## URL Scheme

```text
piliplus://video/<bvid>     -> 首页 Tab 推入视频详情
piliplus://search?q=<词>    -> 搜索 Tab 并立即搜索
piliplus://space/<mid>      -> 首页 Tab 推入 UP 空间
piliplus://settings          -> 我的 Tab 推入设置
piliplus://me | dynamics | home
```

## 源码导览

- `Sources/Core/`：`PPNetworkClient`（LegacyNetworkKit 包装）、`PPCookieStore`（多账号 plist 与解析器）、`PPWbiSigner`、`PPAppSigner`、`PPPreferences`、`PPProgressStore`、`PPHeartbeatManager`、`PPQRCodeGenerator`（纯 C）。
- `Sources/API/`：`PPFeedAPI`、`PPVideoAPI`、`PPReplyAPI`、`PPAuthAPI`、`PPDynamicAPI`、`PPProfileAPI`、`PPPersonalAPI`。
- `Sources/Media/`：`PPVideoProxyServer`、`PPVideoAccelCache`、`PPPlayerController`。
- `Sources/Image/`：`PPImageCache`、`PPImageView`。
- `Sources/UI/`：各页面与 `PPTheme`（白 `#FFFFFF` + 粉 `#FB7299` + 蓝 `#00A1D6`）。
- `Sources/Debug/`：仅在 `ENABLE_AUTOTEST=1` 编译的 `PPAutotestRunner` 与阶段测试器；正式版不含这些符号。

## 证据归档

`.theos/evidence/`（被 `.gitignore` 忽略，不进入 Git）保存各阶段双模式构建日志、`verify.sh` 输出、`.deb` 快照与 SHA-256、真机日志与 CrashReporter 差量；总报告见 `.theos/evidence/AUTONOMOUS_REPORT.md`。
