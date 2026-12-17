# PiliPlus-ios6

> 原生 Objective-C 第三方 B 站客户端，面向 **iOS 6.1.3 / armv7 / iPhone 4s**；定位为**专职前台看片终端**，流畅播放优先。
> 当前版本：**v1.1.1**。依赖基线：`LegacyNetworkKit` `b88ca7d` + v1.1.1 防御性补丁（timing log 轮转、LNKMediaStream 完成清回调）。

## 核心特性
- 4-Tab 浅色原生 UI（首页/搜索/动态/我的）；早期 B 站白底 + 粉 `#FB7299` / 蓝 `#00A1D6`。
- 首页推荐/热门/排行/每周必看；搜索热词/建议/历史/视频·用户/排序/时长/UID 直达。
- 单文件 H.264/AAC MP4 硬解；Route C→A→B 容灾；720P/360P 清晰度浮层；倍速/双击/长按/全屏/重播；续播+心跳+分P+相关推荐+**原地复用自动连播**。
- 只读评论/楼中楼（紧凑头栏 + 防抖）；只读动态/空间；多账号/TV 纯 C 扫码/Cookie 导入；历史/稍后再看/收藏夹只读。
- 9 类设置 + 轻量 CDN 测速（TTFB/MB/s/取消/一键应用）；统一 Loading 组件（9/9 页）。

## 快速构建与安装（WSL2）
```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh
export DEVICE_IP=192.168.1.101 DEVICE_PW="<root 密码>"
bash scripts/deploy.sh
```
- 门禁通过：`VERIFY PASSED: five gates green`（armv7 PIE / 6.0 SDK6.1 / sha1 / 禁用符号 0 / gzip deb）。

## 文档导航
| 文档 | 内容 |
|---|---|
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | 目录职责、网络/播放数据流、协议与媒体红线。 |
| [`docs/FEATURE_SCOPE.md`](docs/FEATURE_SCOPE.md) | 视觉/布局规范、v1.1.1 已实现、永久裁剪、预留入口。 |
| [`docs/LESSONS_AND_GUARDRAILS.md`](docs/LESSONS_AND_GUARDRAILS.md) | 五项门禁、6 类禁用符号、9 条防回归铁律。 |
| [`docs/BENCHMARKS_AND_RELEASE.md`](docs/BENCHMARKS_AND_RELEASE.md) | 版本演进、v1.1.1 包元数据、真机性能基线。 |
| [`docs/DEV_AND_TESTING.md`](docs/DEV_AND_TESTING.md) | 构建/部署/自测模式/URL Scheme/排查。 |
| [`HANDOFF.md`](HANDOFF.md) | 下一轮对话接手快照。 |

## 边界
- 不做：弹幕、PGC/番剧、CC 字幕、AI 总结、SponsorBlock、高能进度条、离线下载、社区写交互、密码/短信登录等。
- 直播仅保留 Tab 1 占位，**PoC 暂缓**。

## 仓库
- 仓库：`iOS6-Revival`；子项目：`PiliPlus-ios6/`。
- 证据/截图/构建产物在 `.theos/`、`packages/`（gitignored，不入库）。
