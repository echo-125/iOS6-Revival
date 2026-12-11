# Lumone P1 验收记录（Phase 1 · 地基与骨架 + R02/R06）

> 日期：2026-12-12 · 设备：iPhone 4s (iPhone4,1) / iOS 6.1.3 / armv7
> 结论：**P1 通过**（真机自测 30/30，LNKPoC 回归 13/13，硬门禁全绿，与 kumone 共存）。

## 1. R02 · LegacyNetworkKit 正式晋升

以「新增媒体模式」方式把 B1–B3 验证过的实验能力合入正式库，向后兼容：

| 变更 | 文件 |
| :-- | :-- |
| 媒体流类 + 公平调度 + identity/Range 校验 + 有界背压 + 取消 + B3.0 无 body 修复 | `LegacyNetworkKit/src/LNKClient.m`、`src/LNKMediaStream.m`、`src/LNKMediaStreamInternal.h`、`include/LNKMediaStream.h` |
| 新 API `mediaStreamRequest:onResponse:onData:onComplete:` | `include/LNKClient.h` |
| 每流缓冲上限 `mediaBufferBytes` | `include/LNKRequest.h` |
| 新错误码（HTTPStatus/RangeMismatch/ContentEncoding/Internal） | `include/LNKTask.h` |
| **`NSArray *setCookieHeaders`（同源跳累积、保留重名，不破坏 headers 字典）** | `include/LNKResponse.h` + `src/LNKClient.m` |
| **POST/带 body 统一追加 `Expect:` 抑制 100-continue** | `src/LNKClient.m` |
| **`LNKMediaResponse` 增加头到达时的 `LNKMetrics`** | `include/LNKMediaStream.h` + `src/LNKClient.m` |
| **`LNK_CFLAGS` 移除 `-std=c99`（不再污染 ObjC）**、加入 `LNKMediaStream.m` | `LegacyNetworkKit.mk` |

**回归证据**
- 原 LNKPoC 真机套件：`summary: checks=13 failures=0`（TLS 正常/自签名/错主机/过期、重定向、gzip、JSON、POST、stream、下载取消、100 请求无泄漏）。
- Lumone 新增定向用例（真机）：多 Set-Cookie（同源 302 累积 `setCookie=1`）、4KB POST 200 无 Expect 卡顿、普通 `http://` 200、TLS 自签名拒绝 `errCode=3`。

## 2. R06 · 双 LNKClient 实例

- 真机同时持有 `controlClient` + `mediaClient` 两个独立 `LNKClient`（各自网络线程 + curl multi）。
- 两路并发 GET 均 200；`curl_global_init` 每实例幂等、CA 路径各自独立、无崩溃与串扰。
- 自测项：`dual_client_distinct_instances` / `dual_client_control_200` / `dual_client_media_200` 全 PASS。

## 3. P1 工程与地基

- 新建 `lumone-ios6/`（独立 Theos 工程，`com.lumone.ios6` / `LumoneIOS6` / 显示名 `Lumone` / scheme `lmone://`）。
- 数据分区安装：`/var/mobile/LegacyApps/LumoneIOS6.app` + 软链 `/Applications/LumoneIOS6.app`。
- 模块：`LMDefines`、`LMStoragePaths`、`LMDiagnostics`(A)、`LMCrypto`(A)、`LMQRCodeGenerator`(A)、`LMSessionStore`(B，含多值 setCookie)、模型（`LMTrack` 含 provider/globalKey、`LMPlaylist/LMArtist/LMAlbum/LMLyricLine`、`LMPlaybackResource`）、`LMNetworkClient`+`LMCredentialPolicy`（凭证强制 HTTPS、禁明文降级）、`LMTheme`（Dark Obsidian + Lumen Amber）、`LMAppDelegate`+`LMRouter`、4 Tab 深色空壳。
- **硬门禁 `verify.sh`（第一天即硬断言，全绿）**：ARM V7 EXECUTE PIE；LC_VERSION_MIN 6.0；签名 sha1；iOS7+ 禁用符号全 0；无动态 libcurl/libssl/libcrypto；`ca-bundle.crt` 在包内；bundle id `com.lumone.ios6`、MinimumOS 6.0、scheme `lmone`、显示名 Lumone；源码无 `kumone` 字符串；Release 剥离 `LMAutotest`；deb 为 gzip。

## 4. 真机自测结果（`lmone://p1`，autotest 构建）

`=== SUMMARY === summary: checks=30 failures=0`，CrashReporter 无新增。

覆盖：存储隔离、目录创建、日志路径、AES-128 FIPS-197 向量、eapi 形状、deviceId 52、二维码渲染、globalKey、资源过期、凭证策略、路由（alarm/ping/外来 scheme 拒绝）、会话多值 Set-Cookie、双 LNKClient 并发、多 Set-Cookie、4KB POST、TLS 负例、plain HTTP、4 Tab 深色 UI（opaque / 非白 / 已加载）。

## 5. 共存与磁盘

| 项 | 值 |
| :-- | :-- |
| 已装包 | `com.kumone.ios6 1.3.1` + `com.lumone.ios6 0.1.0`（互不覆盖） |
| 旧 `com.lumone.ios6 1.0.0`（/Applications，scheme `lumone://`） | 经确认后已卸载 |
| 安装路径 | `/Applications/LumoneIOS6.app -> /var/mobile/LegacyApps/LumoneIOS6.app` |
| `/` 可用（起始 25,376 KB） | **34,200 KB**（卸载 lapoc/旧包后净增） |
| `/private/var` 可用（起始 2,096,064 KB） | 2,068,512 KB（Lumone 实体 + 日志） |
| 新增崩溃 | 无（仅有 2026-12-08 旧 Lumone v1.0.0 的历史 plist） |

## 6. 版本库状态

- `kumone-ios6/`：**零改动**（`git status --short -- kumone-ios6` 仅既有未跟踪 `Kumone-LocalAudioProxy-Feasibility.md`；无 `M`）。
- `LegacyNetworkKit/`：按 R02 预期修改（7 文件改动 + 3 新文件）。
- 新增未跟踪：`lumone-ios6/`、`lumone-planning/`、`poc/`。

## 7. 观察 / 遗留（不阻断 P1）

1. 设备上残留旧 Lumone v1.0.0 写入的 `Library/Application Support/lumone_session.json`（含 MUSIC_U 等真实 cookie）；新 App 因同 bundle 数据路径而**继承了该会话**。按用户数据不可静默删除原则保留，P2 接入登录时决定「迁移或清除」。
2. 首次冷启动 smoke 因设备锁屏 `uiopen` 未拉起（日志空）；解锁后重试成功，日志显示 `storage: isolation=1`、双客户端启动、`lmone://ping` 路由正常。
3. 临时 PoC `com.you.lnkpoc` 已卸载清理。

## 8. 结论

P1 全部出口门禁满足，**可以进入 Phase 2（控制面与曲库）**；按用户要求在此暂停等待人工确认。
