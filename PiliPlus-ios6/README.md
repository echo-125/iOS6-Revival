# PiliPlus-ios6

> 原生 Objective-C 第三方 B 站客户端，面向 **iOS 6.1.3 / armv7 / iPhone 4s**；定位为**专职前台看片终端**，流畅播放优先。
> 当前版本：**v1.3.2**（搜索页打磨 + iOS 6 拟物玻璃图标，已从 `perf/v1.3.0` 合回 `main` 并清理收口）。依赖基线：`LegacyNetworkKit` 保持 `eb85009`（零改动）。

## 核心特性

### v1.3.2：搜索页打磨 + 新图标
- **搜索初始页卡片化**：页面底 `#F4F4F4`，每个区块为白色直角卡片（左右内缩 12 pt、1 物理像素 `#E5E5E5` 边线、区块间隔 10 pt）；顶部 48 pt 纯白搜索栏（y=0 置顶 + 底部 1 px 分隔线），`#F2F3F5` 可拉伸胶囊输入框 + 自绘放大镜 + 粉色粗体 `搜索` 按钮（58×44 pt，空输入仍自动使用默认词）。`UISearchBar` 实例与返回键/占位符契约保持不变。
- **搜索历史**：标题行 `搜索历史` + `清空`（72×44 pt）；内容为浅灰 `#F4F5F7` 流式换行胶囊（可拉伸 PNG，非 layer 圆角），`#333333` 13 pt，超长尾部省略；最多 3 行 / 10 条；每颗胶囊是 44 pt 高的真实按钮（视觉 30 pt）。多标签同行后不再支持整行 swipe-delete，保留“清空”。
- **搜索发现**：标题行 `搜索发现` + 带自绘刷新图标的 `换一换`（92×44 pt）；内容为 2 列等宽 44 pt 浅灰胶囊网格（`#F7F8FA`、按下态、列距 10 pt），点击任意词条立即搜索。
- **热搜前 10 + 完整榜单入口**：`热搜` 标题行（粉色细竖条 + 右侧快捷入口 `完整榜单 ›`）；10 条 40 pt 紧凑卡片行，序号固定 34 pt 列：**1 `#FB7299` / 2 `#FF6B00` / 3 `#F5A623` 粗体，4–10 `#999999`**；右侧 28×18 pt 纯色 `热`/`新` 预渲染微标右对齐（x=270 pt）；底部通栏 `查看完整榜单 ›`（296×44 pt）推入榜单页。
- **完整热搜榜单页**（`PPHotSearchRankViewController`）：标准粉色导航栏 + 标题 `热搜榜单`；`limit=50` 合并 `top_list` 共 51 条；`置顶` 粉色微标（34×18 pt）、1–3 名高亮、4–50 名浅灰等宽列；右侧 `热`/`新` 微标（x=256 pt）+ `›` 轻箭头（x=288 pt）；下拉刷新、统一 Loading、失败可点重试、点词返回并立即搜索均保留。
- **全新 iOS 6 拟物玻璃 APP 图标**：`scripts/make_assets.py` 以 **4× 超采样 + LANCZOS** 绘制：`#FF85A9 → #FB7299 → #E04E7B` 三停樱花粉渐变、上部柔光/底部微暗边、内高光镶边、纯白圆润小电视、斜角圆头天线、深粉内凹屏幕、`^ ^` 表情、微支脚、柔和投影、克制的上半 40% 弧形玻璃高光（不遮挡小电视）。输出 4 个不透明 RGB 尺寸：`Icon.png` 57×57、`Icon@2x.png` 114×114、`Icon-Small.png` 29×29、`Icon-Small@2x.png` 58×58；`Info.plist` 声明 4 个 `CFBundleIconFiles` 且 `UIPrerenderedIcon=<true/>`。
- **预渲染搜索位图**：`search_bar_bg / search_field_bg / search_tag_bg / search_discover_bg(_hl) / search_badge_hot / search_badge_new / search_badge_top / search_entry_bg(_hl) / search_refresh / search_icon` 共 12 组 @1x+@2x；滚动列表与胶囊按钮零 `layer.cornerRadius + masksToBounds`（真机审计 459 个视图 = 0）。
- **门禁增强**：`scripts/verify.sh` 校验 `.app` 内 4 个图标的像素尺寸严格为 57/114/29/58，`UIPrerenderedIcon=true`、4 个 `CFBundleIconFiles`、`CFBundleVersion=8` 及 12 组搜索资源齐全；双模式（自测/正式）`VERIFY PASSED: five gates green`。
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
- 通过标准：`VERIFY PASSED: five gates green`（armv7 PIE / 6.0 SDK 6.1 / sha1 / 8 类禁用符号全 0 / gzip deb），另含图标 57/114/29/58 像素校验、`UIPrerenderedIcon=true`、4 项 `CFBundleIconFiles`、`CFBundleVersion=8`、12 组搜索资源、`ca-bundle.crt` 与 LNK 静态链接检查。
- 自测：`bash scripts/autotest.sh <mode>`（`v132` 为 v1.3.2 搜索页/图标专项；`v121`、`v120`、`bugfix`、`switch5`、`screens` 为回归；完整模式表见 `docs/DEV_AND_TESTING.md`）。
- 当前工作区已清理：仅保留 `packages/com.piliplus.ios6_1.3.2_iphoneos-arm.deb` 与 `.theos/evidence/`（详见 `HANDOFF.md`）。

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
