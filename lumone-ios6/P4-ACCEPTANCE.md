# Lumone P4 验收记录（全新深色高性能 UI · P4-1 ~ P4-3）

> 日期：2026-12-12 · 设备：iPhone 4s / iOS 6.1.3 / armv7
> 结论：**P4 通过** — 10 页 UI 落地，`lmone://p4` 31/31，RSS 38MB，零新增崩溃。

## 1. 主题 / 图标 / 组件（P4-1）
- `LMTheme` 深色 Design Tokens：`bgBase #0E0F12`、`bgRaised #17191E`、`bgSunken #08090B`、`line #262A31`、文本三级、`accent #F0B429`、`accentDim #8A6A1E`、`danger #E5533D`、`success #3FB27F`；仅系统/HelveticaNeue/Menlo 字体。
- `LMIconFactory`：CoreGraphics 一次性绘制并缓存 Tab/播控/心形/队列/更多/返回/音源/闹钟/循环等图标。
- App 图标：`Icon.png` 57×57、`Icon@2x.png` 114×114（深色+琥珀光带，脚本 `scripts/gen_icons.py` 生成），并写入 `Info.plist` `CFBundleIconFiles`。
- 组件：`LMBaseTableVC`（底部安全区 49+48、空态/加载态）、`LMTrackRow`(56pt)、`LMPlaylistRow`(68pt)、`LMSegmented`(32pt+2pt 光带)、`LMProgressSlider`(3pt+12pt，拖动不 seek)、`LMMiniPlayerBar`(48pt)、`LMLyricView`(整行高亮/译文)、`LMToast`(1px 描边无阴影)。

## 2. 导航与 10 个页面（P4-2）
- 4 Tab：发现 / 搜索 / 本地 / 我的；深色 `UINavigationBar` + 全局 `LMMiniPlayerBar`；状态栏 BlackOpaque。
- 页面：`LMDiscoverVC`（问候/日期 + 5 快捷入口 + 歌单）、`LMSearchVC`（4 类分段 + 防陈旧响应）、`LMTrackListVC`（6 来源 + 播放全部）、`LMNowPlayingVC`（280 封面⇄歌词 0.15s 淡入、进度/主控/队列/睡眠）、`LMQueueVC`、`LMLocalMusicVC`（重扫/排序）、`LMSourceManagerVC`（开关/持久化）、`LMMeVC`（账号/音源/闹钟/音质/清缓存保登录/诊断）、`LMAlarmSettingsVC`（开关/重复/时间/试听）、`LMQRLoginVC`（保留 type=3 + JSON cookie 兜底）。
- 底部安全区统一预留，彻底规避 P3 的 TabBar 裁切问题。

## 3. 性能与自动化（P4-3）
- 滚动路径：全部 `opaque=YES` + 显式同色背景；无 `layer.cornerRadius`/`shadow*`/`masksToBounds`；固定行高；封面后台预烘焙不透明圆角；刷新 ≤2Hz（播放页 0.5s）。
- `lmone://p4`：**checks=31 failures=0**
  - `p4_pages_loaded` 9 个页面实例化/压栈弹出；`p4_pages_opaque` 全 opaque；
  - `p4_tabs_switch_100` 100 次 Tab 切换；`p4_modal_30x` 30 次全屏播放页开关；
  - `p4_root_opaque`、`p4_scroll_simulated`；
  - `p4_cache_preserves_login`（清缓存后 `isLoggedIn=1`）；
  - `p4_rss_budget`：**RSS 38.00 MB**（<55MB）。
- 零新增崩溃。

## 4. 证据与资源
- `evidence/p4/`：`autotest.log`(31/0)、`dpkg-l.txt`、`df.txt`、`sha256.txt`。
- Release deb：`com.lumone.ios6_2.0.0_iphoneos-arm.deb`，sha256 `17da5fc1f37ccc4c3f852196a91becc2e52dabfa45325d42d167d4efef627ea2`。
- 磁盘：`/` 34,200 KB 可用（98%）；`/private/var` 2,058,412 KB 可用（69%）。

## 5. 观察 / 遗留
1. 自动化覆盖「页面可实例化/可切换/无裁切/opaque/RSS」，实机观感（暗夜琥珀）列入最终 5 分钟人工抽查。
2. 音源管理页为 P4 数据源骨架，P5 填实测探活与仲裁。
3. 闹钟页为 UI + 本地配置，P5 接 `LMAlarmManager` 与 SpringBoard 插件。
