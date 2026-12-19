# PiliPlus-ios6

> 原生 Objective-C 第三方 B 站客户端，面向 **iOS 6.1.3 / armv7 / iPhone 4s**；定位为**专职前台看片终端**，流畅播放优先。
> 当前版本：**v1.4.3**（修复 iOS 6 桌面图标圆角：移除 `UIPrerenderedIcon`/`CFBundleIcons`，并把真实 App 装到 `/var/mobile/LegacyApps` + `/Applications` 软链，让 SpringBoard 套标准圆角遮罩）。依赖基线：`LegacyNetworkKit` 保持 `eb85009`（零改动）。

## 核心特性

### v1.4.1：图标刷新修复 + 直播网络隔离 + Review 收口
- **桌面图标不更新（真机反馈）根因**：iOS 6 SpringBoard 的图标位图缓存以「bundle id + 图标文件名列表」为键；v1.3.2→v1.4.0 的 `CFBundleIconFiles` 未变，重装不会让缓存失效，旧 `deploy.sh` 只跑 `uicache`（刷新注册、不清图标缓存），所以桌面沿用旧位图直到 SpringBoard 重建缓存。
- **修复**：`Info.plist` 增补 `CFBundleIconFile` 与 `CFBundleIcons/CFBundlePrimaryIcon`（新缓存身份）；`scripts/deploy.sh` 安装后删除 `com.apple.IconsCache/com.piliplus.ios6*` → `uicache` → `sbreload` → 轮询等待 SpringBoard，部署即生效、无需重启设备。真机桌面截图与缓存位图解码均已验证为新玻璃图标。
- **直播独立 `LNKClient`**：直播 playlist 与 `.ts` 走专用网络线程，不再与点播代理/2 MB 预取争抢。真机 A/B（各 3 轮 × 3 房）：`ReadyToPlay` 中位数 **9910 → 7214 ms（−27.2%）**，`warm` 6641→5254 ms，区间 2452–13778 → 1822–12387 ms，稳态卡顿 2→0，RSS 增量 ≤1.8 MB，零新增崩溃 → 保留（`/var/mobile/piliplus_liveclient.off` 可一键回退）。
- **图片去重不再轮询**：`PPImageCache` 新增 `NSCondition` 等待，移除 `usleep(15000)` 5 秒自旋；取消/内存警告会广播唤醒。
- **直播 CDN 容灾索引修复**：failover 的递增索引现在真正传入起播流程并从该节点开始环绕探测，不再重撞坏节点；seed playlist TTL 放宽到 10 s（仍消费一次即销毁）并新增过期计数。
- **Review 收口**：滚动区最后两处 `layer.cornerRadius` 改为预渲染 PNG；代理工作线程 256 KB 栈；会话表上限与过期清理；`cachedDataForMediaKey:` 自锁保护；看门狗挂 `NSRunLoopCommonModes`；生产构建移除 `-ISources/Debug`；禁用符号门禁扩至 14 类；应用日志 1 MB 截断。
- **正式包**：`packages/com.piliplus.ios6_1.4.1_iphoneos-arm.deb`，**2,405,950 B**，SHA-256 `c800cd0cac34c2768f5accc395dc72df58741217d9f13ff2d6866be40efe7093`，`CFBundleVersion=10`。
- **真机回归**：`live_home 32/32`、`live_poc 16/16`、`live_ui 16/16`、`live_settings 8/8`、`bugfix 19/19`、`switch5 9/9`、`v132 20/20`、`v121 34/34`、`v120 41/41`，CrashReporter 新增 **0**。


### v1.4.3：iOS 6 图标圆角修复（数据分区安装 + 软链）
- **完整根因**：除了 `Info.plist` 的 `UIPrerenderedIcon=true` 会禁用圆角遮罩外，**真实 App 包直接位于 `/Applications` 时，iOS 6 SpringBoard 会把它当作系统 App**（系统 App 图标通常已预渲染），不套标准圆角遮罩；v1.4.2 移除该键后图标仍为正方形，移动真机截图与图标缓存 alpha 通道（仅 2px 顶边留白、无圆角）均证实这一点。
- **修复**：`Makefile` 设置 `PiliPlusIOS6_INSTALL_PATH = /var/mobile/LegacyApps`；`postinst` 把 `/Applications/PiliPlusIOS6.app` 建为指向数据分区真实 bundle 的软链；`Info.plist` 保持无 `UIPrerenderedIcon`、无 `CFBundleIcons`，仅用 `CFBundleIconFiles` + `CFBundleIconFile`；`verify.sh` 断言 deb 内无 `/Applications` 实体 App、`postinst` 含软链逻辑、`UIPrerenderedIcon`/`CFBundleIcons` 计数均为 0。
- **实测**：安装到 `/var/mobile/LegacyApps` + 软链后，SpringBoard 缓存键变为 `com.piliplus.ios6_defaultRole-Icon.png_Icon@2x.png_Icon-Small.png_Icon-Small@2x.png-15`，缓存 alpha 通道为与 MorningHub/Lumone 一致的标准圆角（对角 alpha 0×7 → 1 → 166 → 255）。
- **正式包**：`packages/com.piliplus.ios6_1.4.3_iphoneos-arm.deb`，**2,406,330 B**，SHA-256 `0028d0f71b3ab1ede3f6d6af912c23409cfc4c9bd3f106524a9f596b70db9015`，`CFBundleVersion=12`。
- **验证与部署**：双模式 `verify.sh` 均 `VERIFY PASSED: five gates green`；已覆盖安装真机 1.4.2 → 1.4.3，`/Applications/PiliPlusIOS6.app` 为软链，设备 `Info.plist` 为 1.4.3/12 且无 `UIPrerenderedIcon`/`CFBundleIcons`。

### v1.4.2：图标圆角修复（历史，已由 v1.4.3 补全）
- **根因**：`Info.plist` 的 `UIPrerenderedIcon=true` 会让 iOS 6 SpringBoard 认为图标已预渲染（含形状），跳过标准圆角遮罩，桌面显示为正方形；v1.4.1 桌面截图已复现。
- **修复**：移除顶层与 `CFBundleIcons/CFBundlePrimaryIcon` 内的 `UIPrerenderedIcon`；图标仍为满幅不透明 RGB 方形，由 SpringBoard 套标准圆角；`verify.sh` 与 `v132` 自测改为断言 `UIPrerenderedIcon=true` 计数为 0。
- **正式包**：`packages/com.piliplus.ios6_1.4.2_iphoneos-arm.deb`，**2,405,954 B**，SHA-256 `3a8a2a9428f5576f044e5cc5b42b644ebb54c9226d39436fae1b15667c22a172`，`CFBundleVersion=11`。
- **验证与部署**：双模式 `verify.sh` 均 `VERIFY PASSED: five gates green`（`UIPrerenderedIconTrue=0`）；已覆盖安装到真机（1.4.1 → 1.4.2），`Info.plist` 无 `UIPrerenderedIcon`，SpringBoard 图标缓存已重建为 `com.piliplus.ios6_CFBundleIcon[15]`。

### v1.4.0：只读直播模块（成品级）
- **直播首页默认标签条**：`直播` 频道在 38 pt 主频道栏下新增 39 pt 白色标签条（横向滚动胶囊 + 右侧 56 pt「全部 ▾」固定入口）。标签来源为 `xlive/app-interface/v2/index/feed` 的 `area_entrance_v3`（匿名态实测 20 项），缺卡时回落到原版 `kAreaEntrance` 14 项；服务端返回 `area_v2_id/parent_id` 为 0 的条目按名称回查 `getAreaList` 定位分区。选中态粉色粗体 + 预渲染浅粉底图，未选中 `#F4F5F7`。
- **直播卡片双列（出厂默认）**：`PPPreferences.liveDoubleColumn`（默认 YES）+ 设置页「直播 双列宫格」独立粉色开关，即时生效；卡片为 148×156 白卡 + 0.5 pt 边线 + 16:9 封面 + 预渲染「直播中」微标 + 标题/主播/分区·人气。
- **全部直播分类页**（`PPLiveAreaListViewController`）：左侧 84 pt 大类栏（选中白底 + 3 pt 粉竖条）+ 右侧两列 40 pt 子分类胶囊（预渲染 PNG）；数据来自 `getAreaList`（实测 14 大类 / 502 子分类），点击任意子分类进入 `PPLiveAreaDetailViewController`（服务端 `new_tags` 排序如 热门/最新/萌新，支持下拉刷新、分页、单/双列）。
- **默认最低画质**：`PPPreferences.liveDefaultQuality`（`0 = 最低画质（推荐，出厂默认）` / 250 超清 / 400 蓝光 / 10000 原画），设置页「播放 → 直播默认画质」iOS 6 原生 `UIActionSheet` 选择并即时持久化。实测 `ts+avc` 的 `accept_qn` 只含 `[250,400,10000]`，`qn=80/150` 请求也会被服务端归一到 250 档，因此「最低画质」严格取 `accept_qn` 最小可用值；指定档位不可用时按「向下就近」降级。
- **回环 HLS 代理**（`PPLiveProxyServer`）：`127.0.0.1:<随机端口>/live/<32hex token>/index.m3u8`，实时重写 media playlist 为本地分片 URL（映射滑动窗口 64 条），`.ts` 流式直通、`TCP_NODELAY`、退出/切后台连接 100 ms 级归零，**绝不写点播磁盘缓存**；`seedPlaylistCache` 让 AVPlayer 首个 `index.m3u8` 由内存直出，且**消费一次即作废**。
- **冷起播优化**：`getRoomPlayInfo` 与 `getH5InfoByRoom` 在 `t=0` 完全并发；最多 3 个 `url_info` CDN Host 各 3 s 预算快速切换（失败后再给首个节点一次 12 s 宽限），消除单节点 27 s 卡死。真机 3 房 ReadyToPlay 中位数 **13.3 s → 7.9 s**（实测区间 2.9–12.1 s，随 CDN 波动如实记录）。
- **播放页成品化**：`hidesBottomBarWhenPushed`（无底栏）、删除全部 PoC 调试文案、白卡信息区（预裁剪圆形头像 / 标题 / UP 主 / 粉色「直播中」微标 + 分区 + 人气）+ 房间信息卡（分区 / 开播时间 / 房间号）、`PPQualityMenuView` 清晰度浮层（超清/蓝光/原画，竖屏与旋转全屏均正向居中）、`PPPlayerStatusHUD` 无白块提示、备用 CDN 容灾、`piliplus://live/<room_id>` 深链。
- **防叠音/防串台（本轮修复）**：全进程只允许 1 个 `AVPlayer`（每次 prepare 前先 `pause + rate=0 + replaceCurrentItem(nil)`，旧回调按 `_startGeneration` 拦截）；`seedPlaylistCache` 一次性；`#EXT-X-MEDIA-SEQUENCE` 单调性监控（回退会计数 `playlistSequenceRegressionCount`，不重播旧窗口）。真机断言 `avplayer_layers=1`、`seed_hits=1`、`seq_regress=0`。
- **点标签进错房（本轮修复）**：根因是双列卡片在 cell 创建时把 `indexPath` 捕获进点击闭包，cell 复用后旧行号残留；已改为每次配置都以当前行重绑闭包（首页 + 子分类页），并在真机断言左卡/右卡/单列三种点击的 `roomID + 标题` 与被点卡片 100% 一致。
- **实测（iPhone 4s / iOS 6.1.3）**：`live_home` 30/30、`live_poc` 16/16、`live_ui` 16/16、`live_settings` 8/8；60 s 稳态 `stalls=0`、主线程峰值 ≤3.1 ms、RSS 走平、退出 `active=0 live=0 map=0`；点播回归 `bugfix 19/19`、`switch5 9/9`、`v132 20/20`、`v121 34/34`、`v120 41/41`，CrashReporter 新增 **0**。
- **正式包**：`packages/com.piliplus.ios6_1.4.0_iphoneos-arm.deb`，**2,397,262 B**，SHA-256 `bcf0d0cdd381c7e7b0a09c9e03d111c99c98f69eadbff62f41dfe7bf4aa859eb`；`CFBundleVersion=9`。

### v1.3.2：搜索页打磨 + 新图标
- **搜索初始页卡片化**：页面底 `#F4F4F4`，每个区块为白色直角卡片（左右内缩 12 pt、1 物理像素 `#E5E5E5` 边线、区块间隔 10 pt）；顶部 48 pt 纯白搜索栏（y=0 置顶 + 底部 1 px 分隔线），`#F2F3F5` 可拉伸胶囊输入框 + 自绘放大镜 + 粉色粗体 `搜索` 按钮（58×44 pt，空输入仍自动使用默认词）。`UISearchBar` 实例与返回键/占位符契约保持不变。
- **搜索历史**：标题行 `搜索历史` + `清空`（72×44 pt）；内容为浅灰 `#F4F5F7` 流式换行胶囊（可拉伸 PNG，非 layer 圆角），`#333333` 13 pt，超长尾部省略；最多 3 行 / 10 条；每颗胶囊是 44 pt 高的真实按钮（视觉 30 pt）。多标签同行后不再支持整行 swipe-delete，保留“清空”。
- **搜索发现**：标题行 `搜索发现` + 带自绘刷新图标的 `换一换`（92×44 pt）；内容为 2 列等宽 44 pt 浅灰胶囊网格（`#F7F8FA`、按下态、列距 10 pt），点击任意词条立即搜索。
- **热搜前 10 + 完整榜单入口**：`热搜` 标题行（粉色细竖条 + 右侧快捷入口 `完整榜单 ›`）；10 条 40 pt 紧凑卡片行，序号固定 34 pt 列：**1 `#FB7299` / 2 `#FF6B00` / 3 `#F5A623` 粗体，4–10 `#999999`**；右侧 28×18 pt 纯色 `热`/`新` 预渲染微标右对齐（x=270 pt）；底部通栏 `查看完整榜单 ›`（296×44 pt）推入榜单页。
- **完整热搜榜单页**（`PPHotSearchRankViewController`）：标准粉色导航栏 + 标题 `热搜榜单`；`limit=50` 合并 `top_list` 共 51 条；`置顶` 粉色微标（34×18 pt）、1–3 名高亮、4–50 名浅灰等宽列；右侧 `热`/`新` 微标（x=256 pt）+ `›` 轻箭头（x=288 pt）；下拉刷新、统一 Loading、失败可点重试、点词返回并立即搜索均保留。
- **全新 iOS 6 拟物玻璃 APP 图标**：`scripts/make_assets.py` 以 **4× 超采样 + LANCZOS** 绘制：`#FF85A9 → #FB7299 → #E04E7B` 三停樱花粉渐变、上部柔光/底部微暗边、内高光镶边、纯白圆润小电视、斜角圆头天线、深粉内凹屏幕、`^ ^` 表情、微支脚、柔和投影、克制的上半 40% 弧形玻璃高光（不遮挡小电视）。输出 4 个不透明 RGB 尺寸：`Icon.png` 57×57、`Icon@2x.png` 114×114、`Icon-Small.png` 29×29、`Icon-Small@2x.png` 58×58；`Info.plist` 声明 4 个 `CFBundleIconFiles` 且 `UIPrerenderedIcon=<true/>`。
- **预渲染搜索位图**：`search_bar_bg / search_field_bg / search_tag_bg / search_discover_bg(_hl) / search_badge_hot / search_badge_new / search_badge_top / search_entry_bg(_hl) / search_refresh / search_icon` 共 12 组 @1x+@2x；滚动列表与胶囊按钮零 `layer.cornerRadius + masksToBounds`（真机审计 459 个视图 = 0）。
- **门禁增强**：`scripts/verify.sh` 校验 `.app` 内 4 个图标的像素尺寸严格为 57/114/29/58，`UIPrerenderedIcon=true`、4 个 `CFBundleIconFiles`（当时为 `CFBundleVersion=8`，v1.4.1 起为 10）及 12 组搜索资源齐全；双模式（自测/正式）`VERIFY PASSED: five gates green`。
- **真机回归（v1.3.2 自测包）**：`v132` 20/20（15 项专项 + 5 项基础）、`v121` 34/34、`bugfix` 19/19（`drops=0 unrecovered=0 max_main_wait=2ms peak_rss=62.8MB`）、`switch5` 9/9（`active=0 peak=47.8MB Δ2→5=8.1MB`）、`v120` 41/41、`screens` 7/7（24 张）；CrashReporter 新增 **0**。
- **正式包**：`packages/com.piliplus.ios6_1.3.2_iphoneos-arm.deb`，**2,312,716 B**，SHA-256 `4f6f87b4f14081fda1bbfdbfe8ef8f3122f0453da3f8ffa5d91aa272199e8f20`；`CFBundleVersion=8`。

### v1.3.0 + v1.3.1：实测驱动的性能架构
- **视频入口**：首页/搜索/动态/历史/稍后再看/收藏/UP 空间与相关推荐透传已有 `aid + cid`，详情进入即**并行**请求 `/view` 与 `playurl`（缺 cid 的 URL Scheme 等入口保留串行回退）；`playurl` 结果按 `bvid + cid + qn + activeAccountKey` 内存缓存 **600 s**（最多 32 项，播放失败立即失效）。360P 冷 `playurl` `540.0 → 315.5 ms`（-41.5%，v1.3.0）；热 `playurl` `331.1 → 28.2 ms`（-91.5%），360P 热起播 `1253.6 → 834.3 ms`（-33.4%）。
- **视频缓存与预取**：**24 MB 视频 RAM LRU** + **2 MB 头部预取** + 代理完整 Range **无缝续流**（先回完整声明 206，再 `bytes=(start+served)-end` 续传，永不截断 206）；`ReadyToPlay` 后预测下一 P / 首条相关推荐，退出/Seek/失败/内存警告取消。观看 4 秒后切集 `3975.6 → 1825.2 ms`（-54.1%，v1.3.1 3 轮中位数）；原生立即切集与 720P 当轮受 CDN 波动未稳定领先（如实见报告）。
- **图片体积与解码**：按实际显示尺寸请求 `@240w_150h_1c_75q`（单列）/ `@300w_188h_1c_75q`（双列）；ImageIO 后台解码 + 位图展开；平均单张体积 v1.3.0 降 12.2%，主线程单张约 0.8 ms，冷/热主线程累计降 84%–85%。
- **图片池与并发**：内存池 **48 MB**（按 CGImage 真实位图字节 O(1) 记账）；**10 并发下载队列 + 3 并发 ImageIO 解码队列**分离；复用取消、in-flight URL 去重、JSON 返回与滚屏前瞻低优先级预取、URL+generation 防过期。冷前 6 张：`1539.9 → 1160.3 ms`（v1.3.0，-24.6%）→ **`745.2 ms`**（v1.3.1，再 -27.8%，相对 v1.3.0 基线 `1032.2 ms`）；双列首页首屏 6 张 `1685.8 → 1459.3 ms`（-13.4%）。
- **内存安全阀**：`PPAppDelegate` 与全部控制器收到内存警告即清空图片池、视频 RAM、取消预取并 `malloc_zone_pressure_relief`；真机触发后图片 `8.60→0 MB`、视频 RAM `6.29→0 MB`、RSS `62.9→55.9 MB`（-7.0 MB）。
- **实测淘汰（已回退、无死代码）**：共享 `X509_STORE` 无收益（握手 43.8→44.8 ms）、`SSL_SESSION` 跨独立 `SSL_CTX` 有卡死风险不启用、HTTP/2 未编入（`CURL_VERSION_HTTP2=0`）、`i0/i1/i2` Host 归一总耗时持平、回环 Keep-Alive 切集恶化至 `6.39 s`、全局 4/6 并发限流负收益、4 MB 预取与起播前预取拖慢起播/切换、图片 mapped I/O 小文件更慢、`kCGImageSourceShouldCache` 直接解码仍有约 4.5 ms/张主线程成本。完整 3 轮 A/B 与日志口径见 `docs/BENCHMARKS_AND_RELEASE.md` 与历史报告（`.theos/evidence/v1.3.0/V1_3_0_PERF_REPORT.md`、`.theos/evidence/v1.3.1/V1_3_1_PERF_REPORT.md`）。

### 其余已实现功能（v1.2.x 延续）
- 4-Tab 浅色原生 UI（首页/搜索/动态/我的）；**无顶栏高屏效架构**：4 个 Tab 根页与视频详情页隐藏导航栏、y=0 起排，二级页保留粉色原生返回栏。粉 `#FB7299` / 蓝 `#00A1D6`。
- 首页推荐/热门/排行/每周必看；每个首页子页面与搜索结果独立单列/双列（旧全局键自动迁移）。搜索热词/建议/视频·用户/排序/时长/UID 直达空间。
- 单文件 H.264/AAC MP4 硬解；Route C→A→B 容灾；720P/360P 清晰度浮层；固定 1.0x 播放；单击显隐控制条、双击左右快退/快进、双击中部暂停/播放、全屏/重播；续播+心跳+分P+相关推荐+原地复用自动连播。
- v1.2.1：清晰度三态切换修复、播控按钮无底块、评论去表情码、稍后再看 WBI 分页/刷新/失败重试、UP 空间排序、默认词空输入搜索、完整热搜榜单与搜索发现。
- 竖屏视频详情/全屏（320×250 / 320×480 正向）、HUD clearColor、全屏图标四角外折线；头像由 `PPImageCache` 后台预裁剪圆形位图，列表无 layer 离屏圆角；卡片直角边线；统一 Loading。
- 出厂默认：360P（qn=16）、视频加速缓存 256 MB（64/128/256/512）、图片磁盘缓存 128 MB（32/64/128/256）。

## 快速构建与安装（WSL2）
```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6
python scripts/make_assets.py   # Windows Python + Pillow：图标/搜索位图/播放器图形/全屏图标像素门禁
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh   # 正式版
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh   # 自测版
export DEVICE_IP=192.168.1.101 DEVICE_PW="<root 密码>"
bash scripts/deploy.sh
```
- 通过标准：`VERIFY PASSED: five gates green`（armv7 PIE / 6.0 SDK 6.1 / sha1 / 8 类禁用符号全 0 / gzip deb），另含图标 57/114/29/58 像素校验、无 `UIPrerenderedIcon=true` 且无 `CFBundleIcons`、4 项 `CFBundleIconFiles`、`CFBundleVersion=12`（v1.4.3）、14 类禁用符号全 0、12 组搜索资源、`ca-bundle.crt` 与 LNK 静态链接检查；并校验 deb 内真实 App 位于 `/var/mobile/LegacyApps/PiliPlusIOS6.app`、`postinst` 创建 `/Applications` 软链。
- 自测：`bash scripts/autotest.sh <mode>`（`v132` 为 v1.3.2 搜索页/图标专项；`v121`、`v120`、`bugfix`、`switch5`、`screens` 为回归；完整模式表见 `docs/DEV_AND_TESTING.md`）。
- 当前工作区已清理：`packages/` 保留最新正式包 `com.piliplus.ios6_1.4.3_iphoneos-arm.deb`（及历史 v1.4.2 / v1.4.1 包），`.theos/evidence/` 保留 v1.4.3 / v1.4.2 / v1.4.1 / v1.4.0 / v1.3.x 终版与性能证据（详见 `HANDOFF.md`）。

## 文档导航
| 文档 | 内容 |
|---|---|
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | 目录职责、并行播放数据流、视频 RAM LRU/前缀续流、图片 48 MB 池与双队列预取、v1.3.2 搜索页与资源架构。 |
| [`docs/FEATURE_SCOPE.md`](docs/FEATURE_SCOPE.md) | 视觉/布局规范、v1.3.2 搜索页与图标规范、性能边界、永久裁剪。 |
| [`docs/LESSONS_AND_GUARDRAILS.md`](docs/LESSONS_AND_GUARDRAILS.md) | 五项门禁 + 图标/资源门禁、防回归铁律、v1.3.x 性能与 v1.3.2 搜索页/图标防回归。 |
| [`docs/BENCHMARKS_AND_RELEASE.md`](docs/BENCHMARKS_AND_RELEASE.md) | 版本演进、v1.3.2 验收/包元数据、v1.3.0/v1.3.1 3 轮真机 A/B 与淘汰实验、清理统计。 |
| [`docs/DEV_AND_TESTING.md`](docs/DEV_AND_TESTING.md) | 构建/部署/自测模式（含 `v132`）/URL Scheme/排查/证据索引。 |
| [`HANDOFF.md`](HANDOFF.md) | 合回 `main` 后的最终接手快照。 |

## 边界
- 不做：倍速播放、未读通知、弹幕、PGC/番剧、CC 字幕、AI 总结、SponsorBlock、高能进度条、离线下载、社区写交互、密码/短信登录等；**直播 PoC 继续延后**。
- 不改：已验证稳定的播放器/代理/缓存核心逻辑、`LegacyNetworkKit`（冻结 `eb85009`）、其他子项目、根 `scripts/`、根 `docs/`、`templates/`、`/mnt/d/workspace/flutter/`。
- 证据/截图/构建产物在 `.theos/`、`packages/`（gitignored，不入库）。本地只提交、合并回 `main`；未 `git push`、未关机。
