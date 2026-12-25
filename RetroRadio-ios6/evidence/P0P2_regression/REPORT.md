# RetroRadio P0–P2 回归整改报告（iPhone 4s / iOS 6.1.3）

## 1. 验收缺陷修复
- **[P0] 节点测速页越界**：`RRNodeCell` 新增 `layoutSubviews`，严格按 `self.contentView.bounds.size.width`（grouped cell 为 300pt）定位延迟文字（`649ms/1460ms/FAIL`）与 5 格信号条，右侧预留 12pt 内边距；实测截图右侧完整无裁切。
- **[P1] 迷你播放条台标串台**：`RRMiniPlayerBar` 改为按 `stationUUID` 追踪已加载台标，切台/Idle/冷启动恢复时同步刷新占位字母徽章，异步 favicon 回调比对 `stationUUID` 防串台；`CNR-1 中国之声` 正确显示 `C` 徽章。
- **[P1] 三处播放状态同步**：`RRAudioEngine` 新增 `isLivePlaying` / `isTransportPlaying` 统一状态源；`Playing` 三处均为绿灯 + 暂停图标，`Paused` 均为灰灯 + 播放图标。
- **[P1] 偏好默认与还原**：`verifiedOnly` 默认 `YES`；`RRAutotestRunner` 测试前快照全部偏好、`finish` 时恢复并写盘（日志 `autotest preferences restored`）。
- **收藏按钮**：右上角改为原生风格纯文字 `收藏 / 已收藏` 边框按钮（已收藏琥珀金文字），移除突兀的五角星字形；底部控制甲板不重复收藏按钮。

## 2. 全屏播放页拟物重构（06）
- 272×160 横向胡桃木台式收音机柜体：木纹渐变 + 黄铜包边 + 倒角高光/投影；
- 244×54 玻璃背光 FM 刻度窗：径向暖琥珀灯丝背光（起播预热/暂停变暗）、88–108 MHz 双层刻度（左右 14pt 安全边距）、对角线玻璃反光、右下凹槽嵌入式 5 格 LED 电平表、带发光珠头与投影的红色调谐指针（可拖拽吸附切台+震动）；
- 下半区：水平百叶声学格栅 + 黄铜 `FM STEREO` 铭牌 + 同心拉丝金属大旋钮与通电绿灯珠；
- 状态行/曲目行/172pt 拉丝金属控制甲板：双胶囊按钮（自绘时钟/波形图标）、58pt 铝质主控键、雕刻银色上一台/下一台、对称音量扬声器图标；
- 副标题去除固定 `LIVE ·` 前缀；全部位图 `CGContext` 预烘焙，零离屏阴影。

## 3. 回归验证（evidence/P0P2_regression/）
- `verify.txt`：Release 包 5 项硬门禁 + 静态 TLS/图标/中文目录/节点页/LF 全通过，`RRAutotestRunner strings=0`。
- `autotest.log`：`suite=all` **63 项断言 / 0 失败**，`rss=38.00MB`，CrashReporter 0 新增。
  - 新增：`search_hit_results query=音乐 rows=30`、`playing_green_led_pause_icon`、`now_playing_layout_bounds cab={{24,12},{272,160}} deck={{0,244},{320,172}} needleX=45.0 navFav=收藏 deckFav=absent`、`now_playing_playing_state led=green icon=pause`、`paused_gray_led_play_icon`
  - 回归：`discover_zero_offscreen=0`、`chinese_catalog_rows rows=441`、切台均值 `12.53ms`、峰值 RSS `38.00MB`
- 正式 Release `.deb` 已部署并冷启动：`rss=11.30MB`，无崩溃。
- `screenshots_composite.png`：8 屏总览（03 为真实搜索命中、05/06 为 Playing 绿灯+暂停键状态）。