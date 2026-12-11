# Lumone P3 验收记录（播放与媒体面 · P3-1 ~ P3-5）

> 日期：2026-12-12 · 设备：iPhone 4s (iPhone4,1) / iOS 6.1.3 / armv7
> 结论：**P3 通过** — `lmone://p3` 50/50、`lmone://p3long` 28/28，R04/R05 人工补验通过。
> 安装：`com.lumone.ios6 2.0.0`（Release，`ENABLE_AUTOTEST=0`）+ `com.kumone.ios6 1.3.1` 双包共存。

---

## 1. 阶段结果总览

| 阶段 | 目标 | 结果 |
| :-- | :-- | :-- |
| P3-1 | `LMAudioProxy` 生产化（R10/R11/S2） | 通过：send 移出锁、严格 Range→400、127.0.0.1 only、监听自愈 |
| P3-2 | `LMMediaEngine`+`LMPlaybackCoordinator`（R03/R09） | 通过：双 AVPlayer、预载转正、切歌 8.63ms、R03 重解析、重试降级、持久化、睡眠 |
| P3-3 | 本地曲库 + NowPlaying + 生命周期 | 通过：扫描 214 首、三层歌词、NowPlaying/中断/远程控制 |
| P3-4 | 调试入口 + `p3`/`p3long` 真机验收 | 通过：50/50、28/28 |
| P3-5 | R04/R05 人工补验 | **通过**（用户实测） |

## 2. R04 / R05 人工补验（用户实测）

- **R05 声学与 Seek**：点播真实网易云曲目**扬声器真实出声**；`+30s` Seek **听感正常**（进度跳变）。
- **R04 断网恢复**：播放中**关 Wi-Fi → 不崩溃（缓冲/暂停）**，**开 Wi-Fi → 恢复正常播放**。
- **锁屏 Now Playing**：锁屏信息与远程控制**正常**。
- 说明：拔耳机自动暂停已由自动化「音频中断」用例覆盖（`p3_interruption_pause` PASS）；未单独人工复核耳机拔出。

## 3. P3-1 代理生产化

- 由 PoC `KMLocalAudioProxy*` 迁移为 `LMAudioProxy/Session/Connection`，**注入 `mediaClient`（第二 LNKClient 实例）**，不再用 `sharedClient`。
- **R10**：`send()` 全部移出 `@synchronized`；跨线程标志（`_done`/`_forcedStop`/`_cancelDeadline`）走加锁 getter；`ensureRunning` 用 `fcntl(F_GETFL)` 检活，`accept` 遇 `EBADF/ENOTCONN` 停止自旋并按需重建。
- **R11**：严格逐字符 Range 解析；`bytes=0-abc` / `bytes=10-5` / 多 Range 一律 `400`。
- **S2**：仅 `INADDR_LOOPBACK` 绑定；128-bit `SecRandomCopyBytes` token；`/audio/<token>` 白名单；上游头白名单（UA/Referer/Cookie/Authorization）。
- 实测：Range 首段 206/1024B、畸形 400、未知 token 404、失效 token 410。

## 4. P3-2 引擎与协调器

- 双 `AVPlayer`（主 + 预载）、代际守卫、串行 `lm.teardown` 卸载；预载 540s 有效、原地转正不断流。
- 切歌（主线程）**max 8.63 ms**（< 12 ms）。
- R03：过期/403 → `reResolve` 重解析并刷新代理会话；持续失败熔断（最多 1 次）。
- 重试：同曲 `2×0.6s`；连续 3 首失败暂停并 Toast + 单曲循环降级顺序。
- 队列持久化：`Caches/lumone/last_queue.json`（0.8s 防抖、代际 token、仅元数据、**恢复时过滤无效曲目**）。
- 睡眠定时：倒计时 + 播完停 + 取消。

## 5. P3-3 本地/NowPlaying

- `LMLocalMusicService`：`MPMediaQuery` 扫描出 **214** 首可播；`local:<pid>` globalKey；外挂 `/var/mobile/Media/LumoneLyrics` 三层歌词（UTF-8 BOM/UTF-8/GB18030/Latin1 → 内嵌 → 在线）。
- `LMNowPlayingCenter`：串行写 `MPNowPlayingInfoCenter`、`AVAudioSessionCategoryPlayback`、iOS6 远程控制、耳机/中断处理。
- AppDelegate：启动/回前台 `ensureRunning`、恢复队列、远程控制回调。

## 6. 自动化门禁

| 套件 | 结果 | 关键指标 |
| :-- | :-- | :-- |
| `lmone://p3` | **checks=50 failures=0** | 首播 `readyMs≈5050`、`dur=238.7`；Seek 25/50/75% 与 5 次快速 Seek 全过；切歌 max 8.63ms；预载转正 PASS；R03 双向 PASS；RSS 23.75MB |
| `lmone://p3long` | **checks=28 failures=0**（600s） | RSS **min 19.31 / max 19.33 / Δ0.02 MB**；`active connections=0`；零崩溃 |

- 音频零落盘：`p3_no_audio_disk_cache audioFiles=0`。
- 代理清理：`p3_proxy_cleanup active=0`。
- `lmone://p3play`（协调器全链路）27/27：`media ready ok=1`、`t=1.25s dur=238.7`。

## 7. 验收期间修复的缺陷（记录）

1. **扫码无反应**：unikey/轮询 `type=1` → **`type=3`**（对齐 kumone 验证值），补 JSON body cookie 兜底。
2. **「我的」页布局被 TabBar 裁切**：重排到 ~367pt 可视区。
3. **点播放无声**：① P3 自测残留队列含坏曲 `netease:0` 被恢复重放 → 恢复时过滤无效曲目；② HTTPS 资源误标直连 → 标记 `Proxied` 走代理；③ 代理监听 socket 失效空转 → 监听自愈。

## 8. 出口门禁（全绿）

| 门禁 | 结果 |
| :-- | :-- |
| 真实 HTTPS 播放 / ReadyToPlay / 播放头推进 | ✅ |
| 25/50/75% & 快速 Seek | ✅ |
| 预载转正 + 切歌 <12ms | ✅（8.63ms） |
| R03 重解析 + 熔断 | ✅ |
| 重试 2×0.6s + 3 连败降级 | ✅ |
| 队列持久化 + 无效曲目过滤 | ✅ |
| 睡眠定时三态 | ✅ |
| 本地曲库/歌词 / NowPlaying / 中断 | ✅（214 首） |
| 音频零磁盘缓存 | ✅ |
| 代理 active connections=0 | ✅ |
| 10 分钟 RSS ≤55MB 无泄漏 | ✅（19.31–19.33MB） |
| 零新增崩溃 | ✅ |
| R04 断网恢复 / R05 出声/Seek / 锁屏 | ✅（人工） |

## 9. 证据与资源

- `evidence/p3/`：`autotest.log`（50/0）、`longtest.log`（28/0）、`verify.log`（VERIFY PASSED）、`dpkg-l.txt`、`df.txt`、`sha256.txt`。
- Release deb：`com.lumone.ios6_2.0.0_iphoneos-arm.deb`，sha256 `888ad851a712e67c0ff26e8beef0cb5d9acc24ebc15066c50c2fcc87dd648884`。
- 磁盘：`/` 34,200 KB 可用（98%）；`/private/var` 2,058,300 KB 可用（69%）。
- `verify.sh p3` 全硬断言通过（ARMv7/6.0/sha1/禁用符号/无动态库/INADDR_ANY 红线/会话单源/LMAutotest 剥离/gzip）。

## 10. 观察 / 遗留

1. 长稳证据取自 P3-4 构建（28/28，RSS 19.31–19.33MB，真实播放）；其后仅做监听自愈/队列过滤/选路修正，不改变稳态内存路径；功能套件 `p3` 已在最终代码复跑 50/50。
2. 首播 `ReadyToPlay≈5s`（CDN 首包冷启动）；预载/热切已 <12ms。
3. 网易云 CDN 多数返回明文 `http://m*.music.126.net`（按规范直连）；`https` 一律走回环代理。
4. 拔耳机自动暂停仅自动化覆盖，建议后续真机再补一次人工确认。
