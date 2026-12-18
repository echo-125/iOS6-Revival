# PiliPlus-ios6

> 原生 Objective-C 第三方 B 站客户端，面向 **iOS 6.1.3 / armv7 / iPhone 4s**；定位为**专职前台看片终端**，流畅播放优先。
> 当前版本：**v1.3.1**（以空间换时间的激进加载性能优化，正式封版）。依赖基线：`LegacyNetworkKit` 保持 `eb85009`（零改动）。

## 核心特性
- **v1.3.1 空间换时间加载优化**：图片内存池提升至 **48 MB**（真实位图字节记账），下载(10 并发)/ImageIO 解码(3 并发)解耦，JSON 返回与滚动前瞻低优先级预取、in-flight URL 去重；视频加速缓存新增 **24 MB RAM LRU**、Ready 后预测下一集 playurl + **2 MB 头部预取**，代理对缓存前缀走完整声明的 206 并用 Range 无缝续流。内存警告立即清空图片池、视频 RAM 与预取队列（实测释放 8.6MB+6.3MB，RSS -7.0MB）。
- **v1.3.1 实测（3 轮中位数）**：冷图前 6 `1032.2→745.2ms`（-27.8%）、冷图 P50 `1032.2→964.9ms`、体感首页首屏 `1685.8→1459.3ms`（-13.4%）、观看 4 秒后切集 `3975.6→1825.2ms`（-54.1%）、360P 冷起播 `1889.5→1627.7ms`（-13.9%）。720P 起播与原生立即切集受 CDN 波动未稳定提升，详见 `.theos/evidence/v1.3.1/V1_3_1_PERF_REPORT.md`。
- **v1.3.0 视频加载加速**：首页、搜索、动态、历史、稍后再看、收藏、UP 空间与相关推荐透传已有 `aid + cid`，详情进入即并行请求 `/view` 与 `playurl`；缺少 `cid` 的 URL Scheme 等入口保留串行回退。新增 10 分钟 `playurl` 内存缓存（按 bvid/cid/qn/accountKey 隔离，播放失败立即失效），真机 3 轮中位数 360P 热起播 `1253.6 → 834.3 ms`。
- **v1.3.0 图片全链路加速**：单列封面 `@240w_150h_1c_75q`、双列 `@300w_188h_1c_75q`，ImageIO 后台解码并展开为位图，主线程赋图中位数约 `0.8 ms/张`；头像继续后台圆形预裁剪。`PPImageView` 使用 6 并发高优先级 operation，复用时取消旧任务并丢弃过期回调；磁盘热图 P50 `127.1 → 116.1 ms`。
- **实测取舍**：HTTP/2 不支持、共享 CA 无收益、Host 归一无显著收益、回环保活和全局限流负收益，均已回退；完整 3 轮 A/B 与实验日志见 `.theos/evidence/v1.3.0/V1_3_0_PERF_REPORT.md`。
- 4-Tab 浅色原生 UI（首页/搜索/动态/我的）；**无顶栏高屏效架构**：4 个 Tab 根页与视频详情页隐藏导航栏、y=0 起排，二级页保留粉色原生返回栏。粉 `#FB7299` / 蓝 `#00A1D6`。
- 首页推荐/热门/排行/每周必看；每个首页子页面与搜索结果独立配置单列/双列（旧全局键自动迁移）。搜索热词/建议/历史/视频·用户/排序/时长/UID 直达。
- 单文件 H.264/AAC MP4 硬解；Route C→A→B 容灾；720P/360P 清晰度浮层；固定 1.0x 播放（无倍速/LongPress 2.0x/默认倍速项）；单击显隐控制条、双击左右快退/快进、双击中部暂停/播放、全屏/重播；续播+心跳+分P+相关推荐+原地复用自动连播。
- **v1.2.1 清晰度切换修复**：`PPQualityMenuView` 在移除自身前先强引用保留回调与 self，详情页强持有 `_qualityMenu`；竖屏详情、横屏全屏（旋转 overlay）、竖屏全屏三种状态下点选 360P/720P 均真实切换并保持播放进度。
- **v1.2.1 播控扁平化**：播放页全部按钮（返回/清晰度/播放暂停/全屏）显式 `clearColor`，无半透明胶囊/矩形/边框；只靠预渲染上下渐变 scrim 保证可读性；热区仍 ≥44×44 pt。
- **v1.2.1 评论去表情码**：移除 Unicode 映射与 `[动作]` 策略；解析 `/x/v2/reply/*` 时按 `content.emote` 的 key 直接从文本剔除表情码，无 emote 字典时对已知经典表情码兜底剔除，普通方括号文本（如 `[1]`、`[某资料]`）保留；全表情评论兜底为“（仅表情）”，高度不塌陷；主楼与楼中楼同路径处理。
- **v1.2.1 稍后再看修复**：`/x/v2/history/toview/web` 按原版 PiliPlus 发送 WBI 签名参数（`pn/ps/viewed/key/asc/need_split/web_location=333.881`）并保留 Cookie；支持分页、真实下拉刷新（空列表 `alwaysBounceVertical=YES`）、失败可点重试并回传业务错误码；真机账号列表 20 条。
- **v1.2.1 UP 空间排序**：投稿列表上方 32pt 紧凑头栏，左侧“投稿 N”，右侧 `最新发布`(pubdate) / `最多播放`(click) 切换（44pt 热区、0.35s 防抖、清空旧列表、统一 Loading、分页重置、限流失败可重试）。
- **v1.2.1 搜索首页**：搜索框同行右侧“搜索”按钮（58×44，粉色文字）；键盘 `enablesReturnKeyAutomatically=NO`；空输入点按钮/键盘搜索自动使用默认词（真实 `name`，缺失用 `show_name`）。搜索首页三段式：搜索历史（有历史才显示，右侧 清空 44pt）→ **搜索发现**（`app.bilibili.com/x/v2/search/recommend`，两列文本标签，44pt 行，`换一换` 重新拉取并保证内容变化）→ **热搜前 10**（`/x/v2/search/trending/ranking?limit=10`）+ 底部“完整榜单 ›”按钮（44pt）。
- **v1.2.1 完整热搜榜单**：新增 `PPHotSearchRankViewController`（二级页，标准粉色导航栏 + 返回 + 标题“热搜榜单”）；`/x/v2/search/trending/ranking?limit=50` 并合并 `data.top_list`（共 51 条：置顶 1 + 榜单 50），行内显示序号/置顶、关键词、可选热标签文本；支持下拉刷新、统一 Loading、失败重试；点击词条返回搜索页并立即搜索。
- 竖屏视频适配（v1.2.0）：`dimension` + 视频轨二次校验；详情 320×250，竖屏全屏正向 320×480 不旋转、清晰度菜单正向居中。加载 HUD 深色半透明胶囊、标签显式 clearColor；四角外折线全屏图标（中点透明校验）。
- 头像由 `PPImageCache` 后台预裁剪为圆形位图（零 layer `cornerRadius + masksToBounds`）；卡片直角边线；轻量 CDN 测速；统一 Loading。
- 出厂默认：默认分辨率 **360P（qn=16）**、视频加速缓存上限 **256 MB**（64/128/256/512）、图片磁盘缓存 **128 MB**（32/64/128/256）。

## 快速构建与安装（WSL2）
```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh   # 正式版
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh   # 自测版
export DEVICE_IP=192.168.1.101 DEVICE_PW="<root 密码>"
bash scripts/deploy.sh
```
- 门禁通过：`VERIFY PASSED: five gates green`（armv7 PIE / 6.0 SDK6.1 / sha1 / 禁用符号 0 / gzip deb）。
- 全屏图标像素校验：`python scripts/make_assets.py` 末尾自动执行 `verify_fullscreen_glyphs()`。

## 文档导航
| 文档 | 内容 |
|---|---|
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | 目录职责、并行播放数据流、视频 RAM LRU/前缀续流、图片 48MB 池与双队列预取。 |
| [`docs/FEATURE_SCOPE.md`](docs/FEATURE_SCOPE.md) | 视觉/布局规范、已实现功能、v1.3.0 性能边界、永久裁剪。 |
| [`docs/LESSONS_AND_GUARDRAILS.md`](docs/LESSONS_AND_GUARDRAILS.md) | 五项门禁、禁用符号、防回归铁律与 v1.3.0 性能防护。 |
| [`docs/BENCHMARKS_AND_RELEASE.md`](docs/BENCHMARKS_AND_RELEASE.md) | 版本演进、v1.3.0 包元数据与 3 轮真机 A/B。 |
| [`docs/DEV_AND_TESTING.md`](docs/DEV_AND_TESTING.md) | 构建/部署/自测模式（含 `v121`）/URL Scheme/排查。 |
| [`HANDOFF.md`](HANDOFF.md) | 下一轮对话接手快照。 |

## 边界
- 不做：倍速播放、未读通知、弹幕、PGC/番剧、CC 字幕、AI 总结、SponsorBlock、高能进度条、离线下载、社区写交互、密码/短信登录等；直播 PoC 继续延后。
- 证据/截图/构建产物在 `.theos/`、`packages/`（gitignored，不入库）。
