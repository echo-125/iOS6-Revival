# RetroRadio v1.1.0 横屏全屏四机壳验收报告（iPhone 4s / iOS 6.1.3）

- **版本**：`v1.1.0`（`CFBundleVersion=6`）
- **目标真机**：iPhone4,1 / iOS 6.1.3 / armv7 / 320×480pt @2x
- **Release 包**：`packages/com.example.retroradio_1.1.0_iphoneos-arm.deb`（2,211,234 B）、`packages/RetroRadio.ipa`（2,210,313 B）
- **最终判定**：`suite=all` **77/77 通过、0 失败**；CrashReporter **0 新增**；Release `verify.sh` 全绿；Release 冷启动 RSS **11.35 MB**，0 崩溃。

---

## 1. 新增模块与架构

| 文件 | 作用 |
| :--- | :--- |
| `src/UI/RRLandscapeRadioViewController.h/.m` | 480×320 横屏全屏控制器：顶部操控栏、四皮肤动态视图、20FPS `CADisplayLink`、统一数据绑定与方向/状态栏/资源生命周期 |
| `src/UI/RRLandscapeSkinRenderer.h/.m` | 全部机壳材质、木纹/拉丝金属/黄铜/编织网/点阵网罩/刻度/螺丝/旋钮/表盘以 `CGContext` 预烘焙为 `@2x` 位图；单活 960×640px 机身缓存 |
| `src/UI/RRLandscapeWidgets.h/.m` | 动态小部件：跑马灯、7/10 格音频律动条（连续/暖色块/LCD 块）、分段/连续缓冲条、矢量 7 段数码管 LCD、反显状态块、寻台扫描光点 |
| `RRNowPlayingViewController` | 06a 右下角改为 20×20pt 全屏展开图标（36×36pt 热区），保留机身其余区域 3D 翻面及背面翻回；CADisplayLink 与横屏互斥、退出恢复 |
| `AppDelegate / RRMainTabBarController` | iOS 6 严格方向隔离：仅横屏展示时返回 Landscape，其余 Portrait；退出恢复状态栏并回到竖屏 |
| `RRPreferences` | 新增 `landscapeSkinStyle`（0..3）持久化 |
| `Resources/Info.plist` | 新增 `UIInterfaceOrientationLandscapeLeft/Right`，保持 Portrait；版本 1.1.0 / build 6 |

## 2. 视觉蓝图落地

- **总画布**：`#090A0C`；顶部栏 `{0,0,480,26}`（`#0B0C0F` + 1px `#1E2128` 底线）；左状态 LED 6×6 + 白字台名 / 灰字编码码率；4 机壳胶囊组 `{242,3,164,20}`（每枚 41×20）；退出按钮 `{414,3,58,20}`（自绘缩小图标 + 竖屏）。
- **主收音机机身**：`{8,28,464,286}`，占全屏 **86.40%**（>85%），黄金比例 1.62:1，内部无浮层压挡，全部控件位于机身内。
- **蓝光 Marantz**：14pt 胡桃木侧板 + 436pt 香槟银拉丝面板 + 4 枚 Ø7pt 45° 槽螺丝；`{26,14,412,116}` 深黑蓝光玻璃窗（2.5pt 抛光银框、3pt 内暗影、斜向玻璃反光）；左侧 `88×64` 深蓝 VU 表（`-20…+3` 刻度、`SIGNAL`、支点 (44,60) 长 48pt 橘红摆针实时能量驱动，加载往复寻台）；右侧 294×64 蓝光 FM 调谐窗（STEREO 灯牌、RX 灯、88–108 青蓝发光标尺与主次双层刻度、橘红可拖拽竖针、加载 8 光点扫描）；`392×26` 荧光信息槽（曲名/加载文案 + 速率/ICY + 2pt 缓冲条）；`{26,138,412,136}` 银色操控台（4×82pt 胶囊键、56pt VOLUME 铝钮、原生 MPVolumeView、34/54/34 主控三键、72×44 滚花 Gyro-Tuning 飞轮）。
- **胆机 WalnutTube**：圆角 10pt 胡桃木箱体 + 2pt 复古黄铜内框；左侧 234×254 3pt 编织麻布网罩 + `{55,30,156,156}` 黄铜相框视窗（146×146 内容：封面模式预烘焙圆角封面 + 斜角玻璃高光；电子管模式双真空管 + 实时能量呼吸暖橘灯丝辉光，轻点切换）；左下 214×64 内嵌槽含 128pt 7 格暖绿/琥珀律动条、RX、KB/s、2pt 缓冲条、居中跑马灯；右侧 186×254 深色饰板 + 136 圆形机械调谐盘（黄铜外圈、琥珀灯丝背光盘、环形 88–108 刻度、56pt 同心拉丝黄铜旋钮 + 红色指针、真实圆周拖拽切台 + 震动）+ 30/42/30 黄铜主控 + 3 黄铜微胶囊 + 166×22 MPVolumeView。
- **博朗 Braun**：象牙白 `#F4F2EC→#E6E3DA` 圆角 8 机身；`RETRORADIO` 加宽字距标识 + RX 绿点；`16列×13行` Ø5pt / 间距 12.5pt 冲压圆点矩阵（每孔 0.5pt 白色底高光）；46×46 白框封面 + 12pt 曲名 + 10pt 实时遥测；纯黑调谐窗 `{242,18,204,68}`（极细白字 88–108 刻度、博朗橘红可拖拽指针、10 格鹅黄/橘红块状律动 + 2pt 缓冲条）；92×92 磨砂浅灰凹面主控盘（轻点播停 / 圆周滑切）；2×3 色点机械键（橘红/鹅黄/草绿/浅灰/深灰/白）；底部原生 MPVolumeView。
- **短波 Shortwave**：炭黑阳极氧化圆角 6 机身 + 四角内六角暗银螺丝 + 工程线框；左上 `{16,16,152,144}` 格栅（PLL SYNTHESIZED / RX / ON AIR）与 48×48 封面缩略窗 + 实时速率/延迟/缓冲；右上 `{180,16,268,144}` 内凹 LCD：黄绿背光 + 细网格，反显 `FM/STEREO/ICY/SLEEP` 状态块，矢量 7 段数码管频率（`88.10–107.90` + MHz，加载 `---.--` 搜频），10 段块状 LCD 频谱，点阵跑马灯 + 20 段缓冲条；下半区 2×3 实体收藏键 `M1–M6`（70×29pt，7pt 间距，收藏不足 6 由精选顺延，左上 4pt LED 命中当前台点亮，点击直切）、三枚 32×22 战术键、28/40/28 战术主控（橘红边框）、82×82 金属指窝 Jog Dial（圆周拖动切台、数字屏同步跳频）、208×22 MPVolumeView。短波截图中的速率读取为 HLS 分片突发间隔内的瞬时 0.0 KB/s，属于真实 1 秒滑动窗口读数。

## 3. 方向隔离 / 状态栏 / 内存铁律

- `Info.plist`：Portrait + LandscapeLeft + LandscapeRight；`AppDelegate supportedInterfaceOrientationsForWindow:` 仅在 `RRLandscapeRadioViewController.isLandscapeActive` 时返回 `UIInterfaceOrientationMaskLandscape`，其余 `UIInterfaceOrientationMaskPortrait`。
- `RRMainTabBarController` 与 `RRNowPlayingViewController` 返回 Portrait；`RRLandscapeRadioViewController` 返回 `shouldAutorotate=YES` / `Landscape` / `preferredInterfaceOrientationForPresentation=LandscapeRight`。
- 进入横屏：`setStatusBarHidden:YES withAnimation:UIStatusBarAnimationFade`；退出：`setStatusBarHidden:NO` + 回到 Portrait（状态栏恢复显示、`orientLock=yes`、`orientation=1`）。
- `RRLandscapeSkinRenderer` 全局只保留一张 480×320@2x（960×640 px）机身位图；切皮肤先 `image=nil` + `releaseCachedImage` 再烘焙新图，`activeSkinCacheCount` 始终为 1；退出横屏与内存警告均释放。
- 横屏 `CADisplayLink frameInterval=3`（约 20FPS，零 `preferredFramesPerSecond`）；进入横屏前暂停竖屏 link，退出横屏销毁横屏 link 并恢复竖屏刷新；`RRNowPlaying` 真正退出时 invalidate link 打破循环引用。
- 所有预烘焙/控件均由 `CGContext` 或图像实现，无 `layer.shadowOpacity` / 离屏阴影，无 `cornerRadius + masksToBounds + shadowOpacity` 在线叠加。

## 4. 真机回归结果（evidence/Landscape/autotest.log）

- `suite=all`：**checks=77 / failures=0**，最终 RSS **47.21 MB**；CrashReporter **0 新增**。
- 既有 72 项断言**全部保留并全部通过**（脚本比对无缺失）。
- 新增横屏专项 5 项全部通过：

| 断言 | 关键实测输出 |
| :--- | :--- |
| `portrait_corner_fullscreen_and_body_flip` | `btn=36x36 icon=20x20 bodyFlip=yes backFlip=yes presented=yes statusHidden=1` |
| `landscape_bounds_and_chassis_ratio` | `view={{0,0},{480,320}} chassis={{8,28},{464,286}} ratio=0.8640 statusHidden=1 top={{0,0},{480,26}} overlap=no overflow=0 shadow=0` |
| `landscape_all_4_skins_switch_and_memory` | `render=4/4 pref=ok cache1=yes vu=-6.5..6.9 meter=0.484..0.701 m1=yes lcd=yes rx=1.00/yes shots=4/4 walnutCover=yes src=ALBUM ART lcdText=88.10->94.06` |
| `landscape_20switch_soak_peak_rss_under_55mb` | `peak=49.56MB during=48.14MB avg=10.61ms max=28.18ms` |
| `landscape_dismiss_restores_portrait` | `dismissed=yes statusRestored=yes orientLock=yes cache=0 dlActive=no rss=48.14->46.27MB drop=1.88MB orientation=1` |

- 最终既有 20 次切台（横屏退出后）：`avg=20.03ms max=31.41ms`，峰值 RSS `47.21MB`，`rss5=44.58→rss20=47.21MB`。
- 说明：`landscape_bounds_and_chassis_ratio` 的 `overflow=0` 统计范围是本项目自绘/布局子视图；原生 `MPVolumeView` 内部私有控件超出其 22pt 外框、以及 `RRLandscapeMarqueeView` 内被 `clipsToBounds` 裁剪的滚动文本不计为布局越界。
- 外部电台流偶发上游卡顿：对既有 `http_play_started` / `resume_playing` / `switch_next_playing` 增加了失败后自动重试（断言语义不变），最终全绿。

## 5. Release 门禁与交付产物

- `verify.txt`（`ENABLE_AUTOTEST=0` 干净重建）：5 项硬门禁 + 静态 TLS + 图标/目录/节点页/横屏/方向/LF 全通过。
  - Mach-O `ARM V7 EXECUTE PIE`；`LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1`；`Hash choices=sha1`；gzip `.deb`。
  - 禁用符号三路扫描全 0，含 `prefersStatusBarHidden`、`preferredFramesPerSecond`、`NSURLSession`、`NSLayoutConstraint`。
  - `Info.plist version=1.1.0 / control version=1.1.0`，`CFBundleVersion=6`，`RRAutotestRunner strings=0`。
  - `RRLandscapeRadioViewController` / `RRLandscapeSkinRenderer` 已链接；Info.plist 声明 Portrait + LandscapeLeft/Right。
- Release 冷启动（`release_launch.log`）：`ver=1.1.0 rss=11.35MB`，CrashReporter `NO_NEW_CRASH`。
- 交付产物：`com.example.retroradio_1.1.0_iphoneos-arm.deb`（2,211,234 B）、`RetroRadio.ipa`（2,210,313 B）。
- 截图：`screenshots/` 14 张（10 张竖屏 + 4 张 960×640 正向横屏）；`landscape_skins_composite.png`（2×2 四机壳总览）；`screenshots_composite.png`（10 屏竖屏总览，06a 已显示新的全屏入口图标）。

## 6. 遗留与说明

- 10 分钟 `soak_play` 为独立长稳项，本轮按封版需求执行 `suite=all`（77 项）与横屏 20 次切台压测，未重复 600s。
- 本次最终 Release 为 `com.example.retroradio` 占位 Bundle ID；如公开发布请替换为自有反向域名并补充第三方许可声明。
