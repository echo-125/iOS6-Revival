# 10 · Phase 2（控制面与曲库）DSH 执行指令

> 下达：2026-12-12 · 对象：DSH · 前置：P1 已验收（[P1-ACCEPTANCE.md](../lumone-ios6/P1-ACCEPTANCE.md)）
> 目标：打通 eapi 全链、二维码登录、曲库/搜索/云盘分页、歌词与封面缓存；**不要求完整 UI**，用 `lmone://p2` 自测 + 临时列表页验证。
> 铁律沿用：纯 Frame / opaque / 无明文降级携带凭证 / 每任务一个 commit / 关键证据入 `evidence/p2/`。

---

## 0. P1 裁定（复核结论）

**通过。准予进入 P2。** 但复核发现 1 项 P1 遗留的**代码级缺陷**，必须在 P2 第一个 commit 修掉（不影响 P1 结论，但会污染 P2 登录）：

- **会话路径双源**：`LMStoragePaths.sessionFilePath` 指向 `.../Application Support/lumone/lumone_session.json`，而 `LMSessionStore buildSessionPath` 实际写 `.../Application Support/lumone_session.json`（无 `lumone/` 子目录）。日志自证：autotest.log 第 7 行 vs 第 49 行是两个不同路径。
- 后果：`verifyIsolation` 检查的是一条永不写入的路径；真实会话与旧 v1.0.0 共用一个**非 lumone 专属**目录，门禁只断言文件名含 `lumone` 而抓不到。这正是报告 §五.1「被继承」的底层原因 —— 现象描述对，但实现必须收口为单源。

其余 3 项为门禁加固（见 P2-0），不阻断。

---

## P2-0 · 前置整改（**阻断，最先做，单独 commit + 单独回报**）

| # | 任务 | 落点 |
| :- | :-- | :-- |
| T0.1 | 会话路径单源化：`LMSessionStore` 改用 `[LMStoragePaths shared].sessionFilePath`，删除自带 `buildSessionPath`；确保最终路径带 `lumone/` 子目录 | `Sources/Storage/LMSessionStore.m`、`LMStoragePaths.m` |
| T0.2 | 旧会话处置（见 §决策点，默认方案 C）：迁移或清除 + `schemaVersion=1`；旧文件**改名备份不静默删** | `LMSessionStore.m` |
| T0.3 | eapi **固定向量**回归：录一条真实 `eapiEncryptWithAPIPath:` 的已知密文，`LMAutotest` 断言等值；把 `crypto_eapi_shape`（只验 len%32）升级为向量比对 | `Sources/Debug/LMAutotest.m` |
| T0.4 | `verify.sh` 硬化：① 断言会话文件父目录为 `*/Application Support/lumone`（禁止落裸 Application Support）；② 禁用符号改 `strings -a` + `nm -u` 双查（现 `otool -oV` 对 strip 二进制会假绿）；③ 新增证据归档检查 | `scripts/verify.sh` |
| T0.5 | 工程housekeeping：`control` 补 `Depends: firmware (>= 6.0)` / `Priority: optional`；版本号 `0.1.0` → `2.0.0`（避免 dpkg 对旧 `1.0.0` 的降级语义）；`postinst` 的 `chown -R /var/mobile/LegacyApps` 收窄到具体 `$REAL` | `control`、`layout/DEBIAN/postinst` |
| T0.6 | 证据归档：`evidence/p2/` 放入 `verify.log`、`dpkg -l`（双包）、deb `sha256sum` | `evidence/p2/` |

**P2-0 出口**：`git diff` 无残留双路径；autotest 新增向量 PASS；`verify.sh` 全绿；`evidence/p2/` 齐备。**完成先回报一次**（这是唯一可能回滚 P1 的改动，确认后再进 P2-1）。

---

## P2-1 · R01 真实 NetEase TLS（**首日 spike，决定后续路线**）

- 触发：`lmone://p2tls`（`LMAutotest` 新增 `p2tls` 模式）。
- 做法：对 `https://music.163.com/` 与 `https://interface.music.163.com/eapi/song/enhance/player/url`（最小真实 eapi POST）分别用 **LNK `controlClient`** 与 **系统 NSURLConnection** 各打一次，记录：status、`LNKMetrics.tls`、`errCode`、协商 TLS 版本、证书链 subject/issuer/有效期。
- 预期（仅判断，须实测）：iOS 6 系统栈大概率只到 TLS1.0/1.2，可能被 163 弱套件拒绝；LNK（OpenSSL 3.5.8）走 TLS1.3 成功概率高。**以实测为准。**
- **判定门**：
  - LNK 通 → 后续控制面固定走 LNK；
  - 系统通 / 两者通 → 记录，仍优先 LNK（统一）；
  - **两者皆不通 → 立即停止，不写 P2-2 之后任何代码，回报 `evidence/p2/tls-netease.txt`。**
- 出口：`evidence/p2/tls-netease.txt` 逐请求一行，明确选定通道。

---

## P2-2 · eapi Provider（删明文降级）

- 新增 `Sources/Providers/NetEase/LMNetEaseProvider.{h,m}`（含 API 路径映射 + header 组装，复用 `KMAPIClient.m:245-417` 逻辑）。
- 组包：`LMCrypto eapiEncryptWithAPIPath:payload:` → POST `params=<hex>`；`Content-Type: application/x-www-form-urlencoded`；`Cookie` 仅 https 携带（`LMCredentialPolicy`）；POST 统一补 `Expect:` 抑制。
- **R08**：NetEase 恒 https，删除一切 http 降级；仅当 Provider 显式标 `allowsCleartext`（酷狗等，P5）且**不携带凭证**时才允许 http。
- 统一错误：301/需登录 → `LMErrorNeedsLogin`；401/403 → `LMErrorAuth`；网络 → `LMErrorNetwork`。
- 出口：`lmone://p2` 对匿名可用接口（搜索、歌单详情、匿名 128k 歌曲 URL）各 1 次 200。

---

## P2-3 · 二维码登录 + 会话持久化

- `Sources/Providers/NetEase/LMNetEaseAuth.{h,m}`：`/api/login/qrcode/unikey?type=1` 取 key → `/api/login/qrcode/client/login?key=&type=1` 轮询 800/801/802/**803**；803 时把 Set-Cookie（MUSIC_U/__csrf/NMTID…）多值落 `LMSessionStore`（保留重名）。
- `LMSessionStore` 增 `isLoggedIn`（MUSIC_U 非空）、`invalidate`；沿用多值 `setCookieHeaders`。
- 出口（真机）：扫码 → 803 → `isLoggedIn=1`；`killall LumoneIOS6` 重启 → 仍 `isLoggedIn=1`；打「用户信息」接口 200 且昵称正确。

---

## P2-4 · 曲库 API + 磁盘缓存 + 301 引导

- 接口（对齐 06 矩阵）：用户歌单、歌单详情/曲目分页、每日推荐、私人 FM、心动模式、云盘分页、歌手、专辑、搜索（单曲/专辑/歌单/歌手）、喜欢/取消喜欢。
- `Sources/Storage/LMDiskCache.{h,m}`：歌单/云盘 TTL（建议 10min / 24h），落 `Caches/lumone/*.json`，含 `schemaVersion`。
- 301/需登录统一 `LMErrorNeedsLogin` → 触发登录引导（P2 先用日志/toast 验证，P4 接 UI）。
- 出口：真机分页正确（offset/limit 边界、空页、末页）；构造过期/无效 cookie 触发 301 引导；二次进入日志 `cache=hit`。

---

## P2-5 · 歌词三层 + 封面双级缓存

- `Sources/Lyrics/LMLyricParser.{h,m}`（LRC 多时间标签、翻译行、逐字扩展预留）、`LMLyricIndex`（时间→行二分）、`LMLyricService`（song/lyric API + `LumoneLyrics` 外挂目录 + 缓存）。
- `Sources/Media/LMImageLoader.{h,m}`：内存 `NSCache` + 磁盘 `Caches/lumone/covers`，双级；后台解码 + 圆角预烘焙（供 P4 性能规范）。
- 出口：3 类样本（纯 LRC / 带翻译 / 无时间轴）解析与 `KMLyricParser` **逐行 diff 一致**；封面二次加载命中内存，RSS 稳定。

---

## P2 出口门禁（真机全绿才准进 P3）

1. 扫码登录成功，`killall` 后仍登录；
2. 歌单 / 搜索 / 云盘分页正确（含末页/空页）；
3. 301 触发过期引导；
4. 歌词 3 类样本与旧实现逐行一致；
5. eapi 固定向量 PASS；
6. 会话文件落在 `Application Support/lumone/`，`verify.sh` 全绿；
7. `evidence/p2/` 含 verify.log、`dpkg -l`、deb sha256、autotest.log、tls-netease.txt；
8. RSS ≤ 55 MB（P2 无播放，应远低于）。

---

## 决策点（**已拍板：C 先探活再定**，2026-12-12）

旧 `Application Support/lumone_session.json`（含真实 MUSIC_U）的处置 —— 执行方案 **C**：

1. 用旧 cookie 打一次用户信息接口（https，LNK 通道）判有效期；
2. 有效 → 按 A 迁移到新路径 + `schemaVersion=1`，旧文件改名 `.legacy.bak` 保留；
3. 无效/接口异常 → 按 B 备份旧文件（不导入），强制重新扫码。

备选（仅存档，不执行）：A 无条件迁移；B 无条件清除。无论走 A/B，旧文件一律改名备份、**不静默删除**。

---

## 风险映射 / 停止点

- R01 → P2-1；R07 → P2-0（向量）+ P2-3（多值 cookie）；R08 → P2-2（删降级，白名单仅无凭证音源）；R12 → 启动 CA 自检 + 数据分区热替换入口预留；R16/R17 → P2-0；R22 → P2-0 证据归档。
- **强制停止点**：P2-1 两栈皆不通 → 停；P2-0 完成 → 先回报一次再继续。

## 完工报告要求

DSH 收尾须附：`git status --short`、`git diff --stat`、`evidence/p2/` 清单、设备 `df -k`、`lmone://p2` 的 `summary: checks=N failures=M`。
