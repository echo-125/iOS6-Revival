# PiliPlus-ios6

> 原生 Objective-C 第三方 B 站客户端，面向 **iOS 6.1.3 / armv7 / iPhone 4s**；定位为**专职前台看片终端**，流畅播放优先。
> 当前版本：**v1.2.0**（正式封版）。依赖基线：`LegacyNetworkKit` 冻结在 `eb85009`（递归锁 CURLSH DNS 共享 + LNKMediaStream 完成清回调），本轮零改动。

## 核心特性
- 4-Tab 浅色原生 UI（首页/搜索/动态/我的）；**无顶栏高屏效架构**：4 个 Tab 根页与视频详情页隐藏导航栏、贴状态栏下缘 y=0 起排，二级页保留粉色原生返回栏。早期 B 站白底 + 粉 `#FB7299` / 蓝 `#00A1D6`。
- 首页推荐/热门/排行/每周必看；**每个首页子页面与搜索结果独立配置单列/双列**（旧全局偏好键自动迁移）。搜索热词/建议/历史/视频·用户/排序/时长/UID 直达。
- 单文件 H.264/AAC MP4 硬解；Route C→A→B 容灾；720P/360P 清晰度浮层；**固定 1.0x 播放（已彻底移除倍速按钮/长按 2.0x/默认倍速配置）**；单击显隐控制条、双击左右快退/快进、双击中部暂停/播放、全屏/重播；续播+心跳+分P+相关推荐+**原地复用自动连播**。
- **竖屏视频适配**：解析 `/x/web-interface/wbi/view` 的 `data.dimension` 与 `pages[i].dimension`（`rotate==1` 宽高互换，`height>width` 判定竖屏），并在 `AVPlayerItem` 就绪时用视频轨 `naturalSize`+`preferredTransform` 二次校验兜底。横屏视频保持 320×180 详情 + 480×320 旋转横屏全屏；竖屏视频详情容器增高至 320×250，全屏**不旋转**、正向 320×480 展开（隐藏状态栏、控制条/清晰度菜单按竖屏排布），退出全屏还原容器与状态栏；分P切换与 `-loadVideoWithBVID:` 原地连播时动态重排。
- 只读评论/楼中楼（紧凑头栏 + 防抖）；只读动态/空间；多账号/TV 纯 C 扫码/Cookie 导入；历史/稍后再看/收藏夹只读。
- 「我的」页精简：**无未读通知卡片、不再请求 `/x/msgfeed/unread`**，去除“个人内容（只读）”分组标题，直接呈现观看历史/稍后再看/我的收藏夹/设置。
- 头像由 `PPImageCache` 在后台预裁剪为圆形位图，动态/搜索/我的/空间/评论/详情全部头像零 `layer.cornerRadius + masksToBounds` 离屏；卡片直角 1px 边线；未命中表情表的 B 站表情码保留方括号（含下划线精简为 `[动作]`）。
- 轻量 CDN 测速（TTFB/MB/s/取消/一键应用）；统一 Loading 组件（9/9 页）；加载 HUD 为半透明深色胶囊（`rgba(0,0,0,0.72)`），全部 `UILabel` 显式 `clearColor`，无白块、spinner 与文案不重叠。
- **出厂默认值**：默认分辨率 **360P（qn=16）**、视频加速缓存上限 **256 MB**（64/128/256/512）、图片磁盘缓存上限 **128 MB**（32/64/128/256）。

## 快速构建与安装（WSL2）
```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh   # 正式版
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh   # 自测版
export DEVICE_IP=192.168.1.101 DEVICE_PW="<root 密码>"
bash scripts/deploy.sh
```
- 门禁通过：`VERIFY PASSED: five gates green`（armv7 PIE / 6.0 SDK6.1 / sha1 / 禁用符号 0 / gzip deb）。
- 全屏图标像素校验：`python scripts/make_assets.py` 末尾自动执行 `verify_fullscreen_glyphs()`（四边中点 `alpha==0`、臂长/边长 25%–28%）。

## 文档导航
| 文档 | 内容 |
|---|---|
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | 目录职责、网络/播放数据流、缓存无锁 I/O 与记账、协议与媒体红线。 |
| [`docs/FEATURE_SCOPE.md`](docs/FEATURE_SCOPE.md) | 视觉/布局规范、v1.2.0 已实现、永久裁剪（含倍速、未读通知）、预留入口。 |
| [`docs/LESSONS_AND_GUARDRAILS.md`](docs/LESSONS_AND_GUARDRAILS.md) | 五项门禁、禁用符号、防回归铁律与 v1.2.0 新增防护。 |
| [`docs/BENCHMARKS_AND_RELEASE.md`](docs/BENCHMARKS_AND_RELEASE.md) | 版本演进、v1.2.0 包元数据、真机性能基线。 |
| [`docs/DEV_AND_TESTING.md`](docs/DEV_AND_TESTING.md) | 构建/部署/自测模式（含 `v120`）/URL Scheme/排查。 |
| [`HANDOFF.md`](HANDOFF.md) | 下一轮对话接手快照。 |

## 边界
- 不做：倍速播放、未读通知、弹幕、PGC/番剧、CC 字幕、AI 总结、SponsorBlock、高能进度条、离线下载、社区写交互、密码/短信登录等。
- 直播仅保留 Tab 1 占位，**PoC 暂缓**。

## 仓库
- 仓库：`iOS6-Revival`；子项目：`PiliPlus-ios6/`。
- 证据/截图/构建产物在 `.theos/`、`packages/`（gitignored，不入库）。
