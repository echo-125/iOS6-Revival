# RetroRadio 音乐律动电平表 + 流遥测 + 加载态验收报告（iPhone 4s / iOS 6.1.3）

> 本报告对应工作区未发布构建（`CFBundleShortVersionString` 仍为 `1.0.0`，build 5）；性能数字以 `evidence/FinalV2/autotest.log` 原始日志为准。

## 一、5 格电平表重构（06a 刻度窗内）
- **几何修复**：`meterBezelView` 72×12pt，内边距左右 4pt / 上下 3pt，5 根等宽柱 10.4pt + 4 个 3pt 间距 = 64pt，严格落在 bezel 内；`clipsToBounds = YES`。自动化 `meter_bars_strictly_inside_bezel` 逐根 `CGRectContainsRect` 通过。
- **真实音频能量分析（RRStreamRelay）**：
  - MP3 (`audio/mpeg`)：轻量扫描 MPEG-1 Layer III 帧头与 Side Info 提取 `global_gain`（并叠加帧体字节变化）归一化为 0..1；
  - AAC / HLS (`.aac`/`.ts`)：ADTS 帧体长度 + 滑动窗口能量变化率（TS 回退为滑动窗口字节方差）；
  - 128 槽带时间戳环形缓冲；引擎按 `loadedTimeRanges - currentTime` 的缓冲延迟取样（clamp 2s，样本不足回退最新样本），避免声画脱节。
- **CADisplayLink 渲染**：`frameInterval = 3`（~20 FPS，iOS 6 API），5 组差异化灵敏度/相位权重 + 快起慢落重力阻尼；高电平琥珀橙、中电平亮黄绿、低电平翠绿。`Paused/Idle`、3D 翻到背面、页面消失、App 退入后台均立即 `paused = YES` 并按场景归零/冻结。

## 二、流数据吞吐独立展示
- **RX 脉冲灯**：机身下半区新增 `RX` 丝印与凹槽灯座，转发新数据块时翠绿/琥珀光芒脉动，无数据约 0.4s 自动熄灭。
- **实时遥测行**：`● LIVE · 延迟 <ms|s> · <速率> KB/s · 缓冲 <X.Xs|流畅> · ICY`（已恢复原起播延迟读数）（速率由 relay 1 秒滑动窗口字节差；缓冲由 `loadedTimeRanges` 计算；起播延迟保留在「流信息」弹窗）。
- **2.5pt 缓冲微条**：居中 160pt 凹槽微条，宽度与颜色随缓冲充裕度变化（翠绿/琥珀/重连红）。

## 三、切台 Loading 全链路
- **阶段文案**：`正在解析电台地址…` → `正在建立连接…` → `正在缓冲音频 (XX KB · X.Xs)` → `网络波动，重连中 (n/3)…`；relay 收到 HTTP 200 与首批数据即向主线程推送（节流 0.3s）。
- **全屏播放页**：加载期 5 格灯切换琥珀左右往复寻台扫描、背光呼吸、中央播放键旋转白色菊花（可点击取消）、状态行琥珀闪烁。
- **迷你播放条**：右侧旋转菊花 + 副标题实时阶段文案。
- **电台列表行**：目标行右侧状态灯位即时切换小号 `UIActivityIndicatorView`。

## 四、真机验收（evidence/FinalV2/）
- `autotest.log`：`suite=all` **72 项断言 / 0 失败**，`summary rss=43.27MB`，CrashReporter 0 新增：
  - `meter_bars_strictly_inside_bezel`：`bezel={{0, 0}, {72, 12}} clips=1 barsInside=5`
  - `stream_telemetry_throughput_live`：`rate=2.9KB/s bufferBar=44.9px rxPulse=56->62 energy=0.459..0.587 bars=3.00..4.71`
  - `audio_meter_reacts_and_pauses`：`energy=0.459..0.587 bars=3.00..4.71 pausedDL=paused pausedBars=0.00 resumedDL=running`
  - `now_playing_3d_flip_cover`：`back=visible inNP={{24, 76}, {272, 160}} overflow=0 shadow=0 labelsOK=yes source=ALBUM ART backToFront=ok displayLinkPausedOnBack=yes resumed=yes`
  - `loading_state_ui_verified`：`state=Buffering stage=正在建立连接… miniSpin=yes npSpin=yes cellSpin=yes shot=yes`
  - `icy_album_artwork_resolved`：`icy=yes resolved=YES degraded=no attempts=3 successes=3 failures=0 source=ALBUM ART infoArtwork=yes uuidMatch=yes`
  - 性能：20 次切台 **`avg=20.15 ms`**（门禁 `<25 ms` 通过）、**`max=210.00 ms`**（第 1 次切台产生明显尾延迟，待优化）；峰值 RSS **`43.27 MB`**（`<55 MB`）；`rss5=41.50 MB → rss20=43.27 MB`（`delta=+1.77 MB`，无单调泄漏）。
- `verify.txt`（`ENABLE_AUTOTEST=0` Release）：5 项硬门禁 + 静态 TLS + 图标/目录/节点页/LF 全通过；`preferredFramesPerSecond otool=0 strings=0 nm=0`、`RRAutotestRunner strings=0`。
- Release 冷启动：`rss=11.31MB`，无崩溃。
- `screenshots_composite.png`：10 屏总览（5×2），含 06a 音乐律动正面、06b 3D 翻面封面卡、06c 切台加载态。

## 五、已知遗留（发版前）
- 首次切台主线程 `210.00 ms` 尾延迟：需定位一次性初始化来源，并给 `soak_20` 门禁增加 `max` / `p95` 上限。
- 本构建尚未重跑 10 分钟 `soak_play`；`suite=all` 不能替代 600 s 连续播放稳定性验证。
