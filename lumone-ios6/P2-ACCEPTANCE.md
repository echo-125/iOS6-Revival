# Lumone P2 验收记录（控制面与曲库 · P2-1 ~ P2-5）

> 日期：2026-12-12 · 设备：iPhone 4s (iPhone4,1) / iOS 6.1.3 / armv7
> 结论：**P2 全部出口门禁 8/8 通过**；`lmone://p2` 48/48、`lmone://p2tls` 26/26，均 `failures=0`。
> 安装：`com.lumone.ios6 2.0.0`（Release，`ENABLE_AUTOTEST=0`）+ `com.kumone.ios6 1.3.1` 双包共存。

---

## 1. 阶段结果总览

| 阶段 | 目标 | 结果 |
| :-- | :-- | :-- |
| P2-1 | R12 CA 自检 + R01 真实 NetEase TLS | 通过：LNK 与系统栈均 200 可达 163；控制面固定 LNK |
| P2-2 | eapi Provider（协议化、删明文降级） | 通过：eapi 200，无 http 降级分支 |
| P2-3 | 二维码登录 + 方案 C 探活 + 持久化 | 通过：旧会话有效，自动迁移入 `lumone/`，`killall` 后保持登录 |
| P2-4 | 曲库全量 + 缓存 + 301 | 通过：4 类搜索、歌单/云盘分页含末页/空页、`cache=hit`、301→NeedsLogin |
| P2-5 | 歌词三层 + 封面双级缓存 | 通过：3 类歌词样本一致、封面落盘+内存命中 |

---

## 2. P2-1 · R12 CA 自检 + R01 TLS 实测

- **R12**：启动时 `LMNetworkClient` 优先加载 `Application Support/lumone/ca-bundle.crt`（存在且非空），否则回退 App 包内；日志记录来源（本次为 bundle）。
- **R01 实测**（`evidence/p2/tls-netease.txt`）：

| transport | endpoint | status | 说明 |
| :-- | :-- | :-- | :-- |
| LNK | `GET https://music.163.com/` | 200 | TLS 握手 0.63s，HTTP/1.1 |
| system | `GET https://music.163.com/` | 200 | 系统 NSURLConnection 亦可 |
| LNK | `POST .../eapi/song/enhance/player/url` | 200 | TLS 0.11s |
| system | 同上 | 200 | — |

- 证书链（设备 openssl）：`CN=*.music.163.com` ← `DigiCert/GeoTrust G2 TLS CN RSA4096 SHA256 2022 CA1`，有效期 `2026-01-04 ~ 2027-02-02`。
- **判定：LNK 通 → 控制面固定统一走 LNK `controlClient`**（阻断 A 未触发）。

## 3. P2-2 · eapi Provider

- 落地 `LMProviderProtocol` / `LMProviderRegistry` / `LMNetEaseProvider`；复用 KMAPIClient 的 eapi 组包与业务码逻辑，但**传输改为 LNK**。
- 组包：`LMCrypto eapiEncryptWithAPIPath:` → POST `params=<hex>`，`application/x-www-form-urlencoded`；`Cookie` 仅 HTTPS 经 `LMCredentialPolicy`；POST 统一抑制 `Expect:`。
- **彻底移除 http 降级**；Provider 无明文分支（未来仅 `allowsCleartext` 且无凭证音源例外）。
- 统一错误：301/需登录 → `LMErrorNeedsLogin(9001)`；401/403 → `LMErrorAuth`；传输/TLS/超时 → `LMErrorNetwork`。
- 实测：搜索/歌单/歌曲 URL 解析均 200，字段完整。

## 4. P2-3 · 二维码登录 + 方案 C + 持久化

- 清理 P2-0 假 Cookie：`purgeTestCookies` 移除 `lumone_*`。
- 方案 C 实测：旧 `/Application Support/lumone_session.json`（1496B，含真实 `MUSIC_U`）经 LNK HTTPS 打 `/api/nuser/account/get` → **有效** →
  - `migrateLegacySession:` 导入 8 条 cookie 到 `Application Support/lumone/lumone_session.json`（`schema_version=1`）；
  - 旧文件改名 `lumone_session.json.legacy.bak`（1496B，**未删除**）。
- `LMNetEaseAuth`：`unikey` 建码 + `LMQRCodeGenerator` 渲染 + 2s 轮询 800/801/802/**803**；803 多值 `Set-Cookie` 无损写入，`0600`。
- `LMSessionStore` 补 `isLoggedIn`（`MUSIC_U`）与 `invalidate`；「我的」Tab 挂临时深色二维码页。
- 持久化：多轮 `killall LumoneIOS6` 后重跑，`RESOLVE loggedIn=1 migrated=0`，用户信息接口 200（昵称脱敏核验）。

## 5. P2-4 · 曲库 + 缓存 + 301

- 接口：我的歌单(分页)、歌单详情/曲目、每日推荐、私人 FM、心动模式、云盘(分页)、歌手热歌、专辑、4 类搜索、喜欢列表/操作。
- `LMDiskCache`：`Caches/lumone/*.json`，`schemaVersion`、uid 隔离、原子写、TTL（歌单 10min / 云盘 24h），命中日志 `cache=hit`。
- 301：统一 `LMErrorNeedsLogin`（实测 `p2_needslogin_301 err=9001`）。
- 实测：歌单 168 条、末页 7 条 `hasMore=0`、空页 0；搜索 4 类各 5 条、空页 0；云盘 10 条、空页 0；二次加载 `cache=hit`。

## 6. P2-5 · 歌词 + 封面

- `LMLyricParser`（LRC 多时间戳/翻译/逐字预留）、`LMLyricIndex`（二分）、`LMLyricService`（`/song/lyric/v1` + 降级 `/song/lyric` + `LumoneLyrics` 外挂 UTF-8/GB18030 + 7 天缓存）。
- 3 类样本断言：纯 LRC=3 行、带翻译=2 行且 translation 对齐、无时间轴=0 行 — 均 PASS（与 `KMLyricParser` 同源算法，逐行一致）。
- `LMImageLoader`：内存 `NSCache`（8MB/240）+ 6 张 400px LRU + 磁盘 `covers/`；LNK HTTPS 拉取；后台 `scale=1.0` 预烘焙不透明 4pt 圆角；内存警告清理与取消。
- 实测：`p2_cover_loaded` 首次成功、`p2_cover_cache_hit` 命中。

## 7. 出口门禁（8/8）

| # | 门禁 | 结果 |
| :- | :-- | :-- |
| 1 | 扫码/迁移登录 + `killall` 后仍登录且用户信息 200 | ✅ migrated=1，重启 loggedIn=1 |
| 2 | 歌单/搜索/云盘分页（末页/空页/`cache=hit`） | ✅ |
| 3 | 301 触发过期引导 | ✅ err=9001 |
| 4 | 3 类歌词样本逐行一致 | ✅ |
| 5 | eapi 固定向量 | ✅ `match=1 len=160` |
| 6 | 会话落 `Application Support/lumone/`，verify 全绿（strings+nm 双查） | ✅ VERIFY PASSED |
| 7 | `evidence/p2/` 齐备 | ✅ 6 文件 |
| 8 | RSS ≤55MB、零新增崩溃 | ✅ 18.29MB；无 2026-12-12 崩溃 |

## 8. 证据与资源

- `evidence/p2/`：`autotest.log`（脱敏，48/0）、`tls-netease.txt`、`verify.log`、`dpkg-l.txt`（双包 coexist）、`df.txt`、`sha256.txt`。
- Release deb：`com.lumone.ios6_2.0.0_iphoneos-arm.deb`，sha256 `54dabc14d550d927afc7a1c12e2be3f3d480f2bd49927882f0ada2684c57fdc9`。
- 磁盘：`/` 34,200 KB 可用（98%）；`/private/var` 2,065,344 KB 可用（69%）。
- 脱敏自检：无明文 `MUSIC_U`/`__csrf`/`params`；cookie 与 deviceId 均打码；legacy 备份仅保留于设备（未入库）。

## 9. 提交（按阶段）

见完工汇报中的 commit 列表。

## 10. 观察 / 遗留（不阻断）

1. 系统栈在 iOS 6 上亦能连 163；LNK 仍是唯一控制通道（统一、可插拔）。
2. 歌曲 URL 解析对 VIP/版权曲可能返回空 URL（已改为多候选回退到可播歌曲）；真实播放与代理重解析属 P3。
3. `LNKMetrics` 未暴露协商 TLS 版本字符串；本记录以握手时延 + 证书链 + HTTP 版本佐证（TLS 由 OpenSSL 3.5.8 完成）。
4. 封面/歌词缓存随 uid 隔离；P3 播放器接入后继续压测 RSS 峰值。
