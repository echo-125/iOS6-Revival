# docs/ — 总项目文档索引

本目录只放**跨项目通用**的方法学、工程手册与验收报告；单个 App 的架构与版本说明留在各自子项目内，避免重复与口径冲突。

> 约定：所有相对链接必须指向仓库内真实存在的文件；真机证据与构建产物位于 gitignored 的 `.theos/evidence/`、`packages/` 等目录，文档中以行内代码标注路径，不写成会随克隆失效的相对链接。文档中不得写入真实 Cookie、Token、密码、SSH 凭据或账号隐私。

## 1. 总项目文档

| 文档 | 内容 | 适合谁 |
| :--- | :--- | :--- |
| [skill-ios6-jailbreak-app.md](skill-ios6-jailbreak-app.md) | 从零搭建 Theos / iPhoneOS 6.1 SDK / 交叉工具链，10 文件工程模板，iOS 6 API 账本，真机自测与部署排障。 | 第一次接手 iOS 6 工程的开发者与 AI Agent |
| [LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md) | 从 `PiliPlus-ios6` v0.2 → v1.4.3 复盘的六模块工程手册：现代 TLS 网络层与通道隔离、点播/直播回环代理、512 MB 性能方法论、iOS 6 UI 陷阱、双模式门禁与真机自动化、跨老机型迁移表。 | 要在老机型上做媒体/网络客户端的开发者与 AI Agent |
| [UI_POLISH_ACCEPTANCE.md](UI_POLISH_ACCEPTANCE.md) | `MorningHubIOS6` v1.2 / v1.2.1 / v1.2.2 纯 UI 原生化打磨验收报告与封版记录（历史专项报告）。 | 查 MorningHub UI 验收细节与 iOS 6 原生控件经验 |
| [IMG_0153.PNG](IMG_0153.PNG) · [IMG_0154.PNG](IMG_0154.PNG) · [IMG_0155.PNG](IMG_0155.PNG) · [IMG_0156.PNG](IMG_0156.PNG) | 总 README 展示用的真机截图（KumoneIOS6 / MyWeather）。 | 首次了解项目观感 |

## 2. 子项目文档入口

### 2.1 底层公共基座

- [LegacyNetworkKit/README.md](../LegacyNetworkKit/README.md) — 接口、TLS 校验策略、接入片段、依赖构建四个坑。
- [LegacyNetworkKit/REPORT.md](../LegacyNetworkKit/REPORT.md) — P0–P4 实施报告：静态库体积、真机 13+8 项验收、已知局限。
- [templates/project/](../templates/project/) — 新 iOS 6 App 的 Theos 模板骨架。
- [scripts/new-project.sh](../scripts/new-project.sh) — 脚手架生成器；[scripts/remote_diff.py](../scripts/remote_diff.py) — 本地与 `origin/main` 只读差异报告。

### 2.2 上层应用矩阵

| 项目 | 入口文档 | 架构 / 专项文档 |
| :--- | :--- | :--- |
| PiliPlus-ios6（v1.4.3，旗舰参考实现） | [README.md](../PiliPlus-ios6/README.md) · [HANDOFF.md](../PiliPlus-ios6/HANDOFF.md) | [ARCHITECTURE.md](../PiliPlus-ios6/docs/ARCHITECTURE.md) · [FEATURE_SCOPE.md](../PiliPlus-ios6/docs/FEATURE_SCOPE.md) · [LESSONS_AND_GUARDRAILS.md](../PiliPlus-ios6/docs/LESSONS_AND_GUARDRAILS.md) · [BENCHMARKS_AND_RELEASE.md](../PiliPlus-ios6/docs/BENCHMARKS_AND_RELEASE.md) · [DEV_AND_TESTING.md](../PiliPlus-ios6/docs/DEV_AND_TESTING.md) |
| MorningHubIOS6（v1.2.2） | [README.md](../MorningHubIOS6/README.md) | 验收报告见本目录 [UI_POLISH_ACCEPTANCE.md](UI_POLISH_ACCEPTANCE.md) |
| lumone-ios6（v2.0.0 封版） | [README.md](../lumone-ios6/README.md) | 音频回环代理、单播放器复用、图标管线与硬门禁 |
| kumone-ios6（v1.3.1） | [README.md](../kumone-ios6/README.md) | 直连 eapi、双 AVPlayer 预载、RTC 闹钟 |
| WeatherIOS6（MyWeather，0.0.1） | [README.md](../WeatherIOS6/README.md) | 六数据源表、`net:<idx>` 自测模式、NSURLConnection→LNK 迁移要点 |
| RetroRadio-ios6（v1.1.1） | [README.md](../RetroRadio-ios6/README.md) · [FINAL_ACCEPTANCE_REPORT.md](../RetroRadio-ios6/FINAL_ACCEPTANCE_REPORT.md) | [CHANGELOG.md](../RetroRadio-ios6/CHANGELOG.md) · [v1.1.1_REPORT.md](../RetroRadio-ios6/evidence/Landscape/v1.1.1_REPORT.md)（横屏四机壳、闪退根治、音量居中、Release 封版） |

## 3. 阅读顺序建议

1. 先读总 [README.md](../README.md) 的「仓库地图」与「Agent 快速接手指南」；
2. 再读本目录 [LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md) 的速查卡与对应专题；
3. 接手具体项目时，读目标子项目的 `README.md`、`HANDOFF.md`（如有）与 `docs/`；
4. 动手前确认：`git status` 干净、目标目录隔离、`.mh_secrets` / 账号文件不读不写、不 push、不关机。