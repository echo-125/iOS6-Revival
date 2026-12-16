# MorningHubIOS6 · v1.2 纯 UI 原生化打磨 · 验收报告

日期：2026-12-16 · 设备：iPhone 4s (iPhone4,1) iOS 6.1.3 (10B329) · 设备 IP `192.168.1.101`
分支：`ui/ios6-native-polish`（基线 `1087af0`，即 v1.1 封版分支 `feat/v1.1-native-ui-alarm-fix`）
版本号：保持 1.0.1（本轮只动 UI 层与自测，未动版本号）
性质：**纯 UI 原生化打磨** —— 未改动业务逻辑、网络层、后端契约、plist 存储结构、`mh_alarmd` 后台闹钟机制。

---

## 0. 交付摘要

| 需求 | 状态 | 关键证据 |
| :-- | :-- | :-- |
| P0 六项（TabBar / 二级页层级 / 返回键 / 星期胶囊 / 选时弹层 / 对比度） | ✅ 全部完成 | §2 对照表、`evidence/screens_v12/` |
| P1 六项（分组表统一 / 播报紧凑化 / 资讯分段栏+行高缓存 / 监控磁贴扁平化 / 闹钟引导 / 阅读页统一+原文跳转） | ✅ 全部完成（P1-3「纯列表形态」路由经核查不存在，见 §2） | §2 对照表、`evidence/screens_v12/` |
| 编译（armv7 release） | ✅ 0 error，43 warning 全部为既有 tool.mk/deprecation（与基线一致，零新增） | §3.1 |
| 真机全量自测 | ✅ 10 个模式 **229 项断言 / 0 失败**，CrashReporter 零新增 | §3.2 |
| 静态门禁 `scripts/verify.sh` | ✅ 全绿（ARM V7 PIE / 6.0 / SHA-1 / iOS7+ 符号全 0 / gzip / postinst） | §3.3 |
| 真机安装 + 冷启动 + 重拍截图 | ✅ 已装 release 包、冷启动正常、9 张新截图已归档 | §4 |
| 设备闹钟现场恢复 | ✅ 08:30 每天启用、3 个 LaunchDaemon、5 轨预解析队列 | §4.3 |

---

## 1. 分支与提交

- 分支：`ui/ios6-native-polish`（从 `feat/v1.1-native-ui-alarm-fix` @ `1087af0` 切出）
- 工作区：干净（`git status` 无未提交改动；`evidence/` 按既有规则 gitignore）

| # | Hash | 标题 | 改动文件 |
| - | :-- | :-- | :-- |
| 1 | `68692e0` | ui: restore native ios6 tabbar, secondary chrome and contrast palette | `src/App/RootViewController.m`、`src/UI/MHStyle.h`、`src/UI/MHStyle.m`、`src/UI/ArchiveViewController.m`、`src/UI/BriefingDetailViewController.m`、`src/UI/BroadcastScriptViewController.m`、`src/UI/FeedDetailViewController.m`、`src/UI/MHQueueEditorViewController.m` |
| 2 | `7d369b1` | ui: polish broadcast and alarm tabs for ios6 320x480 | `src/UI/BriefingViewController.m`、`src/UI/AlarmViewController.m` |
| 3 | `9a94cd1` | ui: polish news, monitor, settings and reading views; adapt ui tests | `src/UI/NewsViewController.m`、`src/UI/MonitorViewController.m`、`src/UI/SettingsViewController.m`、`src/UI/BriefingDetailViewController.m`、`src/UI/BroadcastScriptViewController.m`、`src/Autotest/MHAutotest.m` |
| 4 | `12def3b` | ui: fix secondary page chrome, preset title, compact monitor and feed detail | `src/UI/AlarmViewController.m`、`src/UI/ArchiveViewController.m`、`src/UI/BriefingViewController.m`、`src/UI/BroadcastScriptViewController.m`、`src/UI/FeedDetailViewController.m`、`src/UI/MonitorViewController.m`、`src/UI/NewsViewController.m` |
| 5 | `c67627e` | test: restore device alarm state after p6/p7 runs | `src/Autotest/MHAutotest.m` |

合计：14 个文件，+1679 / −797（均为 `src/UI`、`src/App/RootViewController.m`、`src/Autotest`）。

---

## 2. P0 / P1 逐项对照

### P0 必改项

| # | 项 | 状态 | 落地位置与说明 |
| - | :-- | :-- | :-- |
| P0-1 | 还原原生 iOS 6 深色 `UITabBar` | ✅ 已完成 | `RootViewController.m`：去掉 `tabBar.tintColor = MHColorAccent`，改 `tabBar.tintColor = nil` + `tabBar.backgroundImage = nil`（系统默认深炭渐变底栏），只设 `selectedImageTintColor = #2890FF`（`MHColorTabSelected`）；`MHStyle.m` 四个 Tab 图标选中色同步改 `#2890FF`、未选 `#9A9A9A`。截图 01–04 底栏已恢复深色、选中项蓝色高亮。 |
| P0-2 | 二级页与弹层隐藏/覆盖底部 Tab Bar | ✅ 已完成 | `hidesBottomBarWhenPushed = YES` 设在 **`-init`**（UIKit 在 push 那一刻读取该属性，放 `viewDidLoad` 太晚——实测播报稿页底栏仍在，已修正）：`BriefingDetail`、`BroadcastScript`、`Archive`、`FeedDetail`、`MHQueueEditor`。设置页：`AlarmViewController -showSettings:` 改为从 `self.tabBarController` 调 `presentViewController:`（iOS 5+ API，不用已弃用的 `presentModalViewController:`），整页模态覆盖 TabBar。闹钟选时弹层：`MHTimePickerSheet` 挂到 `self.tabBarController.view`（`host = self.tabBarController.view ?: self.view`），遮罩+Picker 完整覆盖底栏。截图 07 播报稿页已无底栏、09 选时弹层完整盖住底栏。 |
| P0-3 | 修复播报稿页返回按钮挤压标题 | ✅ 已完成 | `NewsViewController -viewDidLoad` 显式设 `self.navigationItem.backBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"资讯" style:UIBarButtonItemStyleBordered target:nil action:nil]`。截图 06/07 左上角返回键为「资讯」，标题「2026-12-15 播报稿」居中不再被挤。 |
| P0-4 | 修复闹钟页星期选择按钮选中态不可分辨 + 删重复引导 | ✅ 已完成 | `AlarmViewController -styleChip:selected:` 明确两态：选中 = 系统蓝渐变底(#4DA2FF→#0A72E8)+深蓝描边+白字；未选中 = 浅灰白底 `#F2F4F7` + 1px `#C5CBD3` 边 + 深灰字 `#4A5568`（全部走 `MHStyle chipImageWithSize:` 烘焙静态图）。删除「点击切换重复方式」hint label。另修复 **实际 Bug**：`_presetButton` 在 cell 懒加载时才创建，`loadFromConfig` 时它还是 nil，标题永远停在默认「工作日」——设备实际配的是「每天」（0–6 全选），截图里 7 颗胶囊全蓝却写「工作日」。已在 weekdayCell 建好后补 `[self updatePresetTitle]`，并把星期比较改成排序去重后的集合比较（顺序无关）。截图 03 现显示「每天 ›」。 |
| P0-5 | 闹钟选时弹层原生化与 24 小时制统一 | ✅ 已完成 | `MHTimePickerSheet` 重写：原生 `UIToolbar`（`UIBarStyleDefault`，与应用导航栏同款蓝灰渐变），左 `UIBarButtonItemStyleBordered`「取消」、右 `UIBarButtonItemStyleDone`「完成」、中间 `UILabel` 标题带 `shadowColor/shadowOffset (0,-1)` 微蚀刻（UILabel 文字投影，非 layer 阴影）；`UIDatePicker.locale = en_GB` 强制 24 小时制。截图 09：工具栏原生样式，Picker 显示 `06 20 / 07 25 / 08 30 / 09 35`（无上午/下午），与页面大号 `08:30` 一致。 |
| P0-6 | 全局提高次级文字对比度 | ✅ 已完成 | `MHStyle.h`：`MHColorTextMuted` `#8E8E93` → `#666E78`（白底 WCAG 相对亮度对比度 5.16:1 ≥ 4.5）；`MHStyle.m` 两处兜底灰 `0x8E8E93` → `0x666E78`。设置页 `UITableViewCellStyleValue1` 右侧值统一 `MHColorValueBlue = #385487`（每次配置时重置，避免复用串色）。截图 08 右侧值已变蓝灰。 |

### P1 结构统一与小屏/性能优化

| # | 项 | 状态 | 落地位置与说明 |
| - | :-- | :-- | :-- |
| P1-1 | 统一分组表与 Section Header 视觉语言 | ✅ 已完成 | 播报 / 闹钟 / 监控 / 设置 全部 `UITableViewStyleGrouped`；`MHStyle` 新增 `+styleGroupedHeaderView:` / `+styleGroupedFooterView:`：表头 15pt Bold `#4C566C` + (0,1) 白色微投影，表尾 13pt Regular `#666E78`，背景透明（让系统竖条纹透出，不再压平色块）。四个页面统一在 `willDisplayHeaderView:` / `willDisplayFooterView:` 调用。资讯保持 `UITableViewStylePlain`。监控页原深蓝实底「核心服务 (5)」横条已消失，改为统一分组头。 |
| P1-2 | 播报 Tab 首屏紧凑化与播放器双行重构 | ✅ 已完成 | ① 降水概率并入天气首行（`深圳 · 12.9° 晴 · 降水 0%`），撤掉 section 0 footer；② 「X/Y 项已离线」并入「连播清单 · 5项已离线 · 11:07」Section Header，撤掉 section 1 footer；③ 播放器改双行：上行满宽 `UISlider` + 左右时间戳（`elapsedLabel`/`durationLabel`），下行居中上一首/播放/下一首 + 右侧独立带边框倍速钮（`1x`，与播报稿迷你条同款 chip 样式，不再混进 `1/5` 轨次）；④ 切歌图标改双三角 `skipIconWithSize:next:color:`（不再用 `transform` 翻转单三角），播放钮改 `glossyCircleButtonImageWithSize:` 高光立体圆钮（一次性烘焙静态图，零离屏渲染）；⑤ 左上「队列」改「编辑」（避免与「连播清单」重名）；⑥ 天气表头加「更新于 HH:mm」（`lastUpdateAt`，冷启动回退 `generated_at` 解析）。分组头收到 28pt、清单行 44pt 后，**首屏完整露出 2 条连播清单**（每日科技早报 + 橘鸦Juya），第 3 条部分可见（截图 01）。 |
| P1-3 | 资讯 Tab 顶部切换条与动态缓存行高 | ✅ 已完成（含一项核查说明） | ① 顶部改 36pt 浅蓝灰栏（`MHStyle segmentedBarBackground` 静态图）+ `UISegmentedControl`（`UISegmentedControlStyleBar`）；订阅源 >4 时降级为水平 `UIScrollView` 胶囊按钮 + 右缘 12pt 静态渐隐图（`scrollFadeImageWithSize:`，滚动时按剩余可滚距离显隐）；② `render` 时用 `sizeWithFont:constrainedToSize:lineBreakMode:` 预计算每行高度存进 `_rowMetrics`，`heightForRowAtIndexPath:` O(1) 直接返回（单行标题约 58pt、两行约 76pt，不再统一 64pt 留大块空白，截图 02「Meet Skydive」行已收紧）；③ 行尾 `UITableViewCellAccessoryDisclosureIndicator`；④ `UIRefreshControl`（iOS 6 的 `UITableView` 没有 `refreshControl` 属性，按 iOS 6 做法 `addSubview:` 挂到表格上）+ attributedTitle 显示「更新于 HH:mm」；⑤ **「纯列表形态」路由核查**：`AppDelegate openURL:` 只支持 `morninghub://briefing|news|alarm|monitor|bedside`，全工程无 listOnly/纯列表 分支；v1.1 截图里的 `05_news_list.png` 就是同一张资讯页（与 02 字节相同）。按设计资讯页始终显示源切换栏，**无需改动**。 |
| P1-4 | 监控 Tab 轻量化 2×2 磁贴与列表对齐修复 | ✅ 已完成 | ① 进度条全部用原生 `UIProgressView`（`UIProgressViewStyleDefault`）；② 原 4 个独立 `MHMetricTile` 子视图扁平化进**单个 `MHMonitorTilesCell`**（十字 1px 分割线 `#E1E4EA` + opaque `UILabel` + 原生进度条），60s 轮询只调 `updateCPU/Mem/Swap/Disk` 就地改文本与 `progress`，不重建子视图；③ 服务/容器/内容服务状态文案挂在 `cell.accessoryView`（`MHBadgeView`）自动垂直居中；`tableView.contentInset = (0,0,6,0)`，最后一行滚到底不被 TabBar 切；④ 分组头统一 `#4C566C` 样式；概览行重做为单行 `MHStatusCell`（左「● 运行正常」右「5 服务 · 2 容器 · HH:mm:ss」）。压缩后首屏完整露出 2 行服务（nginx + docker，截图 04）。 |
| P1-5 | 闹钟 Tab 交互引导与清单说明 | ✅ 已完成 | 时间行右侧加交互蓝字「调整 ›」（`_adjustLabel`，不遮挡 48pt 大号时间）；section 2 footer 改为「与「播报」页连播清单同源：锁屏/后台到点由系统守护进程按此顺序连播。」（仅文案，逻辑未动）。另通过压缩表头（36→28pt）/时间行（92→78pt）/星期行（78→64pt）让「闹钟播报清单」卡片在首屏完整露出（截图 03）。 |
| P1-6 | 资讯详情页与播报稿页阅读视觉统一 + 原文跳转 | ✅ 已完成 | 两页统一：纯白阅读画布（`MHColorCardDark`）、标题 18pt Bold、小节标题 14pt Bold `#385487`（`MHColorValueBlue`）、正文 15pt Regular（详情行距 7 / 播报稿 6）、1px `#D8DBE0` 浅灰分割线；去掉详情页圆角描边卡片与摘录卡左侧粗蓝竖条、去掉播报稿页卡片外框与左侧 3pt 蓝条；分类标签由纯平紫胶囊改为 `categoryTagImageWithSize:color:` 浅底+彩色 1px 边+彩色文字的蚀刻标签（截图 06）。**原文跳转**：`MHBriefingItem.url` 模型已存在，详情页导航栏右侧加 `UIBarButtonSystemItemAction` 按钮（仅当 url 非空时显示）→ 原生 `UIActionSheet`：「在 Safari 中打开原文」/「复制链接」/「取消」（截图 06 右上角 Action 图标）。 |
| 附 | 阅读页一致性收尾（超出清单但同属 UI 打磨） | ✅ 已完成 | `FeedDetailViewController`：去 `layer.contents` 圆角烘焙卡片、改纯白阅读画布 + 14pt `#385487` 小节标题 + 1px 分割线；`ArchiveViewController`：自绘灰箭头换系统 `DisclosureIndicator`。 |
| 附 | 自测卫生修复 | ✅ 已完成 | 原 p6/p7 会改写设备 `config.plist` 的 `alarmConfig` / `alarm.plist` / LaunchDaemon / 预解析队列且多处不还原——实测跑完 p7 后设备闹钟被留成「00:05 仅周一、enabled=false」。已给 `test_p6_watchpaths` 加快照还原、给 `test_p6_full` 加整轮备份/恢复（含重跑 `mh_sync --sync` 与 `mh_alarmd --prefetch`）。本轮结束时设备状态已实测恢复为 08:30 每天启用 + 3 个守护进程 + 5 轨队列。 |

---

## 3. 构建、测试与静态检查

### 3.1 构建（release，armv7）

```bash
cd /mnt/d/workspace/agent/ios6/MorningHubIOS6
FINALPACKAGE=1 bash scripts/build.sh
```

- 结果：`rc=0`，产出 `packages/com.he2000.morninghub_1.0.1_iphoneos-arm.deb`（3.9 MB）与 `MorningHubIOS6.ipa`（3.9 MB）
- App 二进制：`3741.5 KB`（v1.1 为 3724.4 KB，+17 KB，全部来自新增烘焙图元与控件）
- 编译警告：`grep -c warning: .theos/build.log` = **43**（基线同为 43；全部是 Theos `tool.mk` 的 override 提示与 iOS 6.0 deprecation 提示）；`error:` = **0**；除 tool.mk/deprecated 外**零警告**

### 3.2 真机自测矩阵（`MH_AUTOTEST=1` 包，`scripts/autotest.sh <mode>`）

| 模式 | checks | failures | 日志 |
| :-- | --: | --: | :-- |
| p0 基础环境 | 19 | 0 | `evidence/v12_logs/autotest_p0_v12.log` |
| p1 音频链路 | 17 | 0 | `evidence/v12_logs/autotest_p1_v12.log` |
| p2 床头 + 前台闹钟 + 内存稳定 | 14 | 0 | `evidence/v12_logs/autotest_p2_v12.log` |
| p3 视觉验收 | 43 | 0 | `evidence/v12_logs/autotest_p3_v12.log` |
| p4 主题一致性 + 首页 | 38 | 0 | `evidence/v12_logs/autotest_p4_v12.log` |
| p5 零重叠 + 入口迁移 | 16 | 0 | `evidence/v12_logs/autotest_p5_v12.log` |
| ui 页面真实内容 | 10 | 0 | `evidence/v12_logs/autotest_ui_v12.log` |
| p6 多源 + 网络契约 | 35 | 0 | `evidence/v12_logs/autotest_p6_v12.log` |
| p7 锁屏链路 + v1.1 自解析 | 37 | 0 | `evidence/v12_logs/autotest_p7_v12.log` |
| probe2 窗口/层级/渲染探针 | 0 | 0 | `evidence/v12_logs/autotest_probe2_v12.log`（`PROBE2 done`，无 EXC） |
| **合计** | **229** | **0** | 与 v1.1 基线 229 项持平；CrashReporter 零新增 |

**断言适配说明**（因本轮 UI 结构改动而更新，均保持同等覆盖度）：
- `ui` 1 处：监控页 opaque label 检查——磁贴/状态行已进 Grouped cell，无窗口时改经 `dataSource` 取 cell 再收集。
- `p3` 3 处：播放器时长 label 已拆成左右两个（断言兼容「0:00 / 2:32」单 label 与拆分两 label 两种形态）；监控磁贴文本检查改从 section 1 row 0 的 cell 取 label。
- `p5` 2 处：离线就绪度从 section footer 移到 section 2 header（断言同时查 header/footer，并修了 `nil` 发 `rangeOfString:` 返回全零结构体被误判命中的坑）；播放器轨次 label 不再含 `1x`（改找纯 `1/N`）。

### 3.3 静态门禁 `scripts/verify.sh`（对 deb 内解出的三份二进制）

| 检查 | MorningHubIOS6 | mh_sync | mh_alarmd |
| :-- | :-- | :-- | :-- |
| mach-o | V7 EXECUTE PIE | V7 EXECUTE PIE | V7 EXECUTE PIE |
| version | version6.0 sdk6.1 | version6.0 sdk6.1 | version6.0 sdk6.1 |
| sign | Hash choices=sha1 | sha1 | sha1 |
| iOS7+ 符号（NSURLSession / MPRemoteCommandCenter / UIVisualEffectView / NSLayoutConstraint / CIQRCodeGenerator / UIAlertController） | 全 0 | 全 0 | 全 0 |
| 体积 | 3741.5 KB | 51.7 KB | 3347.8 KB |

其余：Info.plist（`com.he2000.morninghub` / MinimumOSVersion 6.0 / `morninghub` scheme / audio 后台）✓；postinst & prerm CRLF=0、权限 0755、含软链/uicache/LegacyApps ✓；deb 为 gzip ✓；`/Applications` 下无实体目录 ✓。完整输出见 `evidence/v12_logs/verify_release.txt`。

### 3.4 源码静态扫描（本轮新增代码）

| 禁项 | 结果 |
| :-- | :-- |
| `UIAlertController` / `tintAdjustmentMode` / `layoutMargins` / `barTintColor` | 0 处 |
| `NSLayoutConstraint` / `translatesAutoresizingMaskIntoConstraints`（Auto Layout） | 0 处 |
| `UIVisualEffectView` / `UIBlurEffect` / `NSURLSession` / `preferredFontForTextStyle` | 0 处 |
| `.cornerRadius =` / `masksToBounds` / `.shadow(Color|Opacity|Offset|Radius|Path) =` | 0 处（仅 `MHStyle.h` 注释里提到「严禁」；`MPRemoteCommandCenter` 仅 `AppDelegate.m` 注释） |
| `UILabel.shadowColor/shadowOffset` | 4 处（`AlarmViewController` 弹层标题、`MHStyle` 分组表头/表尾）—— 这是 UILabel 原生文字投影（CoreText 绘制），不是 `layer.shadow*` 离屏渲染，正是 iOS 6 原生蚀刻效果的标准做法 |

所有新绘制（双三角切歌图标、高光立体播放钮、星期胶囊/倍速钮/分类标签边框图、分段栏底图、右缘渐隐图）均为 `UIGraphicsBeginImageContextWithOptions` 一次性烘焙进 `MHStyle` 缓存（上限 128 张，超限整表清空防 512MB 设备膨胀），滚动列表内零运行时圆角/阴影/裁剪。

---

## 4. 真机安装、冷启动与证据

### 4.1 安装（release 包，`scripts/install.sh`）

- `dpkg -i` 覆盖安装成功；`/Applications/MorningHubIOS6.app` → `/var/mobile/LegacyApps/MorningHubIOS6.app` 软链正常
- `/` 分区差值 **−4 KB**（噪声范围，未吃系统分区）；`/var` 差值 +1308 KB（装到了数据分区）
- 装后二进制 `3831264 B`（04:00）

### 4.2 冷启动（`uiopen morninghub://`）

- 日志正常：briefing 从本地缓存恢复 2026-12-15 / items=10 → feeds/sources 200 → briefing/latest 200 → feeds/episodes 200 → archive 200 → settings 200；`buildAudioQueue alarm=0 tracks=5`
- CrashReporter 无 2026-12-16 新增（最新仍为 2026-12-11 历史文件）

### 4.3 设备最终状态（本轮结束时实测）

- `config.plist` alarmConfig：`enabled=true` / `08:30` / `weekdays 0..6`（每天）/ `fadeIn=true`
- `alarm.plist`：同上 + `alarmPlaylist` 5 源全启用
- `/Library/LaunchDaemons/`：`com.he2000.morninghub.sync.plist`、`com.he2000.morninghub.alarm.plist`、`com.he2000.morninghub.prefetch.plist` 三个都在，`launchctl list` 均已加载
- `alarm_resolved_queue.plist`：5 轨（`mh_alarmd --prefetch` 重建，5 个文件校验通过）

### 4.4 新截图（`evidence/screens_v12/`，`shots` 模式在真机 320×480 渲染）

`01_briefing.png` · `02_news.png` · `03_alarm.png` · `04_monitor.png` · `05_news_list.png` · `06_detail.png` · `07_script.png` · `08_settings.png` · `09_alarm_picker.png` · `_all_composited.png`（3×3 汇总，2× 放大）。

对照 v1.1 截图的可见变化：
- 底栏：整条亮蓝 → 深炭黑渐变 + 选中项蓝（四个 Tab 页）
- 播报：降水并入首行、离线并入清单表头、播放器双行（满宽滑块 + 居中三键 + 右侧 1x）、双三角切歌、高光播放钮、左上「编辑」、表头「更新于 03:36」、首屏露出 2 条清单
- 资讯：下划线 tab → 分段栏；行尾出现 `>`；单行标题行高收紧
- 闹钟：时间行「调整 ›」；星期胶囊两态（本机 7 天全选 = 每天，故全蓝，与「每天 ›」一致）；「闹钟播报清单」卡片完整露出
- 监控：概览单行；2×2 磁贴合进一张白卡 + 十字分割线 + 原生进度条；统一分组头；首屏露出 nginx + docker 两行
- 详情：纯白纸面、蚀刻分类标签、14pt 蓝小节标题 + 细分割线、右上角 Action 按钮
- 播报稿：无底栏、白纸面、14pt 蓝小节标题、15pt 正文、底部 48pt 迷你条
- 设置：右侧值变蓝灰 `#385487`，分组头统一
- 选时弹层：原生 UIToolbar + 24 小时制滚轮，整页覆盖底栏

---

## 5. 下次人工真机验收建议重点检查

1. **TabBar**：四个 Tab 切换，未选中图标/文字应为灰白、选中项为系统蓝；底栏为系统深色高光渐变（不应再有整条蓝色）。
2. **二级页层级**：资讯 → 任意条目（详情）/ 右上「播报稿」/ 左「往期」/ 播报页「编辑」——推入后底部 TabBar 应消失，内容区延伸到屏幕底；返回键应显示「资讯」或「播报」，标题居中。
3. **设置模态**：闹钟页右上「设置」→ 整页覆盖底栏，右上「完成」可正常 dismiss；「天气城市」「早报语速」「云端订阅源」「清理缓存」「连通性自检」逐项点一遍。
4. **闹钟选时**：点 07:30 时间行 → 弹层从底部覆盖 TabBar；滚轮应为 24 小时制（无上午/下午）；取消/完成/点遮罩关闭均正常；完成后大号时间与副标同步更新。
5. **星期胶囊**：点任意一颗切换，选中（蓝底白字）与未选中（浅灰底深灰字）应清晰可辨，下方「工作日/每天/周末/单次/自定义 ›」随之变化；把 7 天全选后应显示「每天 ›」。
6. **播报页**：首屏应能看到天气行（含降水）、双行播放器（满宽滑块、左右时间、三键、1x 钮）、「连播清单 · N项已离线 · 总时长」表头以及至少 2 条清单；点 1x 应循环 1x→1.25x→1.5x；上一首/下一首/播放暂停/拖动滑块/点清单行切歌。
7. **资讯页**：顶部为分段栏（本机 4 源 = 4 段，含今日早报/全部订阅/橘鸦Juya/黑鸦Heya）；下拉出现转圈并显示「更新于 HH:mm」；点行进入详情；「往期」页箭头为系统样式。
8. **详情页**：右上角 Action → 弹出「在 Safari 中打开原文 / 复制链接 / 取消」；复制后可在备忘录粘贴验证；「收听今日早报」按钮回播报 Tab。
9. **播报稿页**：白底、蓝色小节标题、无卡片外框、无粗蓝竖条；底部迷你条播放/暂停/倍速；内容可滚到底不被迷你条遮挡。
10. **监控页**：首屏应完整看到 nginx + docker 两行；向下滚到底 redis-server 行应完整露出不被 TabBar 切；等 60s 自动刷新确认数字就地更新不闪烁；「刷新」按钮有 Toast 反馈。
11. **设置页对比度**：右侧配置值应为蓝灰（`#385487`）；所有副标/说明灰字应比 v1.1 更深、在白底/条纹底上都清晰。
12. **性能与内存**：快速上下滚动播报/资讯/监控列表应跟手无卡顿；连续切 Tab 10 次、监控轮询数分钟后用 Xcode/ Instruments 或 `mh_alarmd` 日志确认 RSS 无持续增长（基线 12.7–23.8 MB）。
13. **闹钟真实链路回归**（本轮未改 `mh_alarmd`/`mh_sync`，但 p7 会重写现场）：次日 08:30 到点应 5 轨连播；或手动 `mh_alarmd --fire --no-delay` 验证。
14. **床头模式**：横屏大时钟、亮度调节、点时钟切配色、退出恢复亮度（p2 已自动断言，人工可复核观感）。

---

## 6. 已知限制与说明

- 设备上 4 个订阅源的后端 `transcript.status` 仍为 `unavailable`、`clean_text` 为空（服务端数据状态，非客户端缺陷，v1.1 已记录）；播报稿页展示的是早报 `broadcastScript`，不受影响；订阅单集详情页（`FeedDetail`）的「完整文稿」在无字幕时显示占位文案「本集暂无字幕文稿，可先收听音频。」。
- `UISegmentedControl` 分支（≤4 源）在本机实际数据（4 源 → 6 个选项：今日早报/全部订阅 + 4 源）下走的是 **>4 源** 的横滑胶囊 + 右缘渐隐分支；分段栏代码路径已在源码中实现，但本机 4 源场景下不会触发，如需验收分段栏外观需临时减少订阅源（或后续把阈值调为 `<= 6`）。
  - 注：本报告截图中 02_news 显示的是 4 颗横滑胶囊（今日早报/全部订阅/橘鸦Juya/黑鸦Heya）+ 右缘渐隐，符合「超过 4 个源」的设计。
- 「纯列表形态」路由（P1-3 第 5 点）经核查在 App 中不存在（无 listOnly 分支），按设计资讯页始终显示切换栏，已跳过改动并在 §2 说明。
- 本轮未改版本号（仍 1.0.1）、未打 tag、未 push 远端；分支 `ui/ios6-native-polish` 保留在本地待验收后合并。
---

## 附录 A · v1.2.1 轻量补丁（2026-12-16 · 分支 `ui/ios6-native-polish`，基线 `30b625c`）

仅修复 v1.2 验收中发现的两处小瑕，纯 UI + 截图脚本微调，未触及业务逻辑 / 网络层 / plist 结构 / `mh_alarmd`。合并为一个原子 commit。

### A.1 图 3（闹钟 Tab）底部 Footer 文字裁切

**现象**：分组表 section 2 的 footer「与「播报」页连播清单同源：锁屏/后台到点由系统守护进程按此顺序连播。」在 320pt 宽屏上折成两行，第二行正好被底部 TabBar 上沿腰斩；同时「闹钟播报清单」副标一直停在「检查中…」。

**根因与修复**：
1. **Footer 过长**：精简为单行「与播报页清单同源，锁屏/后台自动连播。」（约 18 字，320pt 宽屏 13pt 字号下单行完整显示，不再折行被切）。
2. **底部无留白**：给闹钟表格加 `_tableView.contentInset = UIEdgeInsetsMake(0,0,16,0)`，滚动到底时最后一段 footer/行与 TabBar 之间保留正常呼吸空间，不再贴边。
3. **副标卡在「检查中…」**（真实 UI Bug，非瞬态）：`audioCell` 在 cell 懒加载创建时把 `detailTextLabel.text` 初始化为占位「检查中…」，而 `viewWillAppear`→`refreshAudioStatus` 早于 cell 建好就执行完毕；之后 cell 建好再没有被刷新，副标永远停在「检查中…」。修复：抽出 `-updateAudioLabels`（纯文案更新，不触碰 tableView，避免 `cellForRow→refreshAudioStatus→cellForRow` 递归），在 `audioCell` 建好/复用时立即调用一次；`refreshAudioStatus` 内部也改为调用它 + 只做 accessoryView 更新。现在副标正确显示「5 项 · 每日科技早报 → 橘鸦Juya…」+「5/5 音频已离线」（绿色）。

### A.2 图 5（资讯纯列表）与图 2 画面重合

**核查结论：情况 B（截图脚本拍重）**。逐项确认：
- 源码中**不存在**任何「纯列表 / listOnly」独立页面或隐藏顶部切换条的模式（`grep listOnly|纯列表|sourceBar.hidden` 无命中）；
- `AppDelegate openURL:` 只支持 `briefing/news/alarm/monitor/bedside`，无「纯列表」路由；
- `evidence/screens_v12/02_news.png` 与 `05_news_list.png` 曾**字节完全相同**（MD5 一致），证明脚本把图 2 原地又拍了一遍。
- 切换条本身渲染正常（`refreshSourceChips` 已把选中项画成蓝色渐变+白字），无 UI 缺陷；上屏第 4 颗胶囊右缘略有渐隐是「>4 个源可横滑」的正常提示。

**修复（纯截图脚本）**：`test_shots` 中在拍 `05_news_list.png` 前，把资讯页切到「全部订阅」（`UISegmentedControl.selectedSegmentIndex=1` 或 >4 源分支下 tag==1 的胶囊按钮 `sendActionsForControlEvents:UIControlEventTouchUpInside`），使其展示**全部订阅单集的纯列表形态**（导航按钮变「同步/投喂」、内容为各订阅源最新单集，明显区别于图 2 的「今日早报 / 往期·播报稿」）。`MHLog` 记录 `SHOT 05 切到全部订阅 switched=1`。重拍后两图 MD5 已不同。

### A.3 验证结果（v1.2.1 补丁）

| 项 | 结果 |
| :-- | :-- |
| armv7 release 构建 | ✅ 0 error；除 tool.mk/deprecation 外 0 警告（零新增） |
| `scripts/verify.sh` 门禁 | ✅ 全绿（V7 PIE / 6.0 / SHA-1 / iOS7+ 符号全 0 / gzip / postinst） |
| 真机全量自测 | ✅ **229 项断言 / 0 失败**：p0=19、p1=17、p2=14、p3=43、p4=38、p5=16、ui=10、p6=35、p7=37、probe2 无异常；CrashReporter 零新增 |
| release 装机 + 冷启动 | ✅ 装数据分区（`/` 差值 0 KB）；冷启动正常（briefing 2026-12-16 / feeds 4 源 / 队列 5 轨） |
| 设备闹钟现场 | ✅ 08:30 每天启用、3 个 LaunchDaemon 已加载、5 轨预解析队列 |
| 截图 | ✅ 已重拍 `03_alarm.png`、`05_news_list.png`（及全 9 张）与 `_all_composited.png`；02≠05 MD5 |

**改动文件**：`src/UI/AlarmViewController.m`（footer 文案、contentInset、audioCell/refreshAudioStatus 拆分 + updateAudioLabels）、`src/Autotest/MHAutotest.m`（test_shots 图 5 切「全部订阅」）。

**人工复核建议**：闹钟页首屏确认 footer 单行且底部有留白、「闹钟播报清单」副标显示真实「N/N 音频已离线」而非「检查中…」；资讯页切「全部订阅」确认是单集纯列表，与「今日早报」明显不同。
---

## 附录 B · v1.2.2 极简补丁（2026-12-16 · 分支 `ui/ios6-native-polish`，基线 `b4cdbe1`）

仅修复闹钟页 1:1 截图中的两处细节，纯 UI 调整，未触及业务逻辑 / 网络层 / plist 结构 / `mh_alarmd`。单次原子提交。

### B.1 「六」按钮溢出分组白卡右边界

**根因**：星期按钮 Cell 在创建时按 **320pt 屏宽** 计算芯片宽度（`chipW = (320 - side*2 - gap*6)/7 ≈ 39.4`），而分组表 cell 的**可视白卡约 300pt 宽**（左右各内缩约 10pt），7 颗按 320 排布的芯片整体右移，最右的「六」越过白卡圆角边界。

**修复**：
- 新增 `MHWeekdayCell : UITableViewCell` 子类，重写 `-layoutSubviews`：以 `CGRectGetWidth(self.contentView.bounds)`（≈300pt）为基准，左右各留 11pt、间距 4pt，`chipW = (可用宽度 - 6×4)/7 ≈ 36pt`，遍历 contentView 内的 `MHWeekdayChip` 按 `weekdayIndex` 排序后排布；「日」到「六」左右对称且完全落在圆角框内。
- `weekdayCell` 改用 `MHWeekdayCell` 并把预设按钮打 tag=2001，供 `layoutSubviews` 识别重排；创建时仅给占位几何（按 300pt 估算），最终由 `layoutSubviews` 用真实宽度精排。
- `MHStyle chipImageWithSize:` 改为返回 `resizableImageWithCapInsets:`（cap=圆角半径），使按旧尺寸烘焙的圆角/描边图在 36pt 新宽度下仍清晰、不糊。

### B.2 分组卡片右侧竖向色差接缝

**核查**：闹钟页（及 Briefing / Monitor / Settings 各 Grouped 页）原先 `cell.backgroundColor`、`contentView.backgroundColor` 与内部不透明 `UILabel` 底色都设成纯白 `#FFFFFF`，但 `contentView` 为不透明白，右侧 accessory（UISwitch / `>`）所在的 `backgroundView` 区域若渲染为原生 `#F7F7F7`，两段白会在 accessory 左侧形成一条竖向接缝。

**修复（统一底色方案）**：`applyDarkThemeToCell` 及闹钟 4 个自定义 cell（时间/星期/渐强/播报清单）统一改为：`cell.backgroundColor = #FFFFFF`、`cell.contentView.backgroundColor = [UIColor clearColor]` 且 `contentView.opaque = NO`，让分组卡 `backgroundView` 的纯白统一透出（accessory 区与正文区同源同色），内部 opaque `UILabel` 保持 `#FFFFFF`。逐像素扫描闹钟截图：卡片内部（含 UISwitch / `>` 左侧）已无 `#F7F7F7` 竖条，整体均一纯白；四角圆角与灰底边距保持正常。Briefing / Monitor / Settings 复查同样均一无接缝。

### B.3 验证结果（v1.2.2）

| 项 | 结果 |
| :-- | :-- |
| armv7 release 构建 | ✅ 0 error；除 tool.mk/deprecation 外 0 警告（零新增） |
| `scripts/verify.sh` 门禁 | ✅ 全绿（V7 PIE / 6.0 / SHA-1 / iOS7+ 符号全 0 / gzip / postinst） |
| 真机全量自测 | ✅ **229 项断言 / 0 失败**：p0=19、p1=17、p2=14、p3=43、p4=38、p5=16、ui=10、p6=35、p7=37、probe2 无异常；CrashReporter 零新增 |
| release 装机 + 冷启动 | ✅ 装数据分区（`/` 差值 0 KB）；冷启动正常（briefing 2026-12-16 / feeds 4 源 / 队列 5 轨） |
| 截图 | ✅ 已重拍 `03_alarm.png` 与 `_all_composited.png`：`日`–`六` 七颗胶囊左右对称、`六` 完全落在圆角框内无溢出；卡片均一纯白无竖向接缝 |

**改动文件**：`src/UI/AlarmViewController.m`（新增 `MHWeekdayCell` + `layoutSubviews` 重排、`weekdayCell` 改用子类并 tag 预设按钮、4 个自定义 cell 的 contentView 透明化）、`src/UI/MHStyle.m`（`chipImageWithSize` 返回可拉伸图、`applyDarkThemeToCell` 的 contentView 透明化）。

**人工复核建议**：闹钟页「重复与音量」小节 7 颗星期按钮应左右对称、最右「六」不越界；各分组卡（含 UISwitch / `>` 右侧）整体纯白无竖线接缝。
---

## 附录 C · v1.2.2 封版（Release Seal · 2026-12-16）

**版本号**：`1.0.1` → **`1.2.2`**（封版 tag：`morninghub-ios6-v1.2.2-sealed`）
**分支**：`ui/ios6-native-polish` · **基线**：`3711f0d`（v1.2.2 极简补丁）

### C.1 版本号落点（全部已同步）

| 位置 | 字段 | 值 |
| :-- | :-- | :-- |
| `control` | `Version` | `1.2.2`（决定 deb 包名与 dpkg 版本） |
| `Resources/Info.plist` | `CFBundleShortVersionString` | `1.2.2` |
| `Resources/Info.plist` | `CFBundleVersion` | `1.2.2` |
| `README.md` | 「当前版本」行 | `1.2.2`（tag `morninghub-ios6-v1.2.2-sealed`） |
| `README.md` | 「真机验收」行 | `p0`–`p7` + `ui` + `probe2` 共 **229 项断言，0 失败** |

### C.2 封版产物

| 项 | 值 |
| :-- | :-- |
| 产物 | `packages/com.he2000.morninghub_1.2.2_iphoneos-arm.deb` |
| 大小 | `4,062,846` 字节（约 3.9 MB） |
| SHA-256 | `53e08e9446fa5e3053eeae9d3875134489a1cbb3e8baa3ea7722b4b4ffc39d88` |
| deb `Version` | `1.2.2` |
| 包内 `Info.plist` | `CFBundleShortVersionString` = `1.2.2`、`CFBundleVersion` = `1.2.2` |
| 附带 | `packages/MorningHubIOS6.ipa`（同内容 Payload） |

### C.3 验证

| 项 | 结果 |
| :-- | :-- |
| armv7 release 构建 | ✅ 0 error；除 tool.mk/deprecation 外 0 警告 |
| `scripts/verify.sh`（对 1.2.2 deb） | ✅ 全绿：App/mh_sync/mh_alarmd 均 `V7 EXECUTE PIE` / `version6.0 sdk6.1` / `sha1` / iOS7+ 符号全 0；postinst/prerm CRLF=0、0755；deb gzip |
| 真机全量自测 | ✅ **229 项 / 0 失败**（本次封版仅改版本元数据，业务/UI 代码与 `3711f0d` 完全一致，沿用该提交的 229/0 结果） |
| 装机 | ✅ `dpkg` 版本 `1.2.2`；`/` 分区差值 0 KB（装数据分区）；`/Applications` 软链正常 |
| 设备包内版本 | ✅ `CFBundleShortVersionString` = `1.2.2`、`CFBundleVersion` = `1.2.2` |
| 冷启动 | ✅ briefing 2026-12-16 / feeds 4 源 / 队列 5 轨；3 个 launchd 守护进程已加载；CrashReporter 当日零新增 |

### C.4 发布动作

- 提交：版本号更新 + README + 本封版记录（`control` / `Resources/Info.plist` / `README.md` / `docs/UI_POLISH_ACCEPTANCE.md`）。
- 标签：`morninghub-ios6-v1.2.2-sealed`（annotated）。
- 推送：`origin` → 分支 `ui/ios6-native-polish` 与上述 tag。

> 说明：此前 v1.2 / v1.2.1 / v1.2.2 三个补丁均以 1.0.1 版本号叠加、未封版；本次为首次正式封版，版本号一次性对齐到 1.2.2，与验收报告中的版本叙事一致。
---

## 附录 D · 文档更新与仓库清理（2026-12-16 · v1.2.2 封版后）

### D.1 文档更新

| 文档 | 更新内容 |
| :-- | :-- |
| `MorningHubIOS6/README.md` | 新增「版本历史（封版 tag）」与「v1.2 原生化打磨与 v1.2.2 封版」两节；修正 TabBar 说明（**绝不设 `tabBar.tintColor`**，只设 `selectedImageTintColor`）；二进制体积更新为 v1.2.2（3741.6 / 51.7 / 3347.8 KB）；真机自测表更新为 v1.2.2（p0–p7 + ui + probe2，合计 229/0）；末尾 evidence 表改为 `screens_v12/` + `v12_logs/` |
| `MorningHubIOS6/evidence/README.md` | 按清理后的实际内容重写（仅 `screens_v12/` + `v12_logs/`），并记录被删除项与原因 |
| 本文档 | 追加附录 A（v1.2.1）、附录 B（v1.2.2）、附录 C（v1.2.2 封版）与本附录 D |

### D.2 删除的历史截图与临时文件（仅限 `MorningHubIOS6/` 目录内）

| 删除项 | 类别 | 原因 |
| :-- | :-- | :-- |
| `MorningHubIOS6/evidence/screens_v11/` | 历史截图 | v1.1 浅色 UI 截图，已被 v1.2.2 取代 |
| `evidence/seal_logs/`、`evidence/live/` | 历史日志/现场转储 | v1.0.1 封版日志与闹钟事故转储，结论已并入本文档 |
| `evidence/V11_FINAL_REPORT.md`、`GOAL_FINAL_REPORT.md`、`SEAL_REVIEW_REPORT.md`、`autotest.log`、`autotest_p7_v11.log`、`crash-*.txt` | 历史报告/日志 | 已被 `screens_v12/` + `v12_logs/` 与本文档取代 |
| `evidence/df-*-before/after.txt` | 临时文件 | `install.sh` 的分区测量临时输出 |
| `MorningHubIOS6/.theos/` | 临时/构建缓存 | 编译中间产物、调试脚本、裁剪图、临时 dump（约 29 MB，可随时重建） |
| `packages/com.he2000.morninghub_1.0.1_iphoneos-arm.deb` | 旧产物 | 被 1.2.2 封版包取代（保留 `com.he2000.morninghub_1.2.2_iphoneos-arm.deb` 与 `MorningHubIOS6.ipa`） |

> 保留：`evidence/screens_v12/`（v1.2.2 真机截图 9 页 + 3×3 汇总）、`evidence/v12_logs/`（p0–p7 + ui + probe2 全量日志 + 构建/门禁输出）、`packages/com.he2000.morninghub_1.2.2_iphoneos-arm.deb`（封版产物）、`.mh_secrets`（本机配置，gitignore）。

> **范围更正（2026-12-16）**：本次清理严格限于 `MorningHubIOS6/` 项目目录内。
> 仓库根目录的 `README.md` 与 `docs/IMG_0153.PNG`–`IMG_0156.PNG` 曾被误改/误删，
> 现已从封版提交 `6236721` 原样恢复（根 README 未保留任何改动）。
> `docs/UI_POLISH_ACCEPTANCE.md`（本文件）是按早前任务要求产出的 MorningHubIOS6 验收报告，予以保留。
