# RetroRadio（iOS 6.1.3 / armv7）最终验收报告（v1.2.1）

- **项目目录**：`RetroRadio-ios6/`
- **应用标识**：`com.example.retroradio` / `RetroRadio` / URL Scheme `retroradio://`
- **最终封版版本**：`v1.2.1`（`CFBundleVersion=9`，`Info.plist` 与 `control` 一致）
- **目标真机**：`iPhone4,1`（iPhone 4s / iOS 6.1.3 / armv7 / A5 / 512 MB RAM / 320×480pt @2x）
- **封版日期**：2026-12-27
- **最终判定：全部通过** —— `ENABLE_AUTOTEST=1` 真机 `suite=all` **90/90 PASS、0 失败、CrashReporter 0 新增**；`ENABLE_AUTOTEST=0` 纯净 Release `scripts/verify.sh` **18/18 禁用符号全 `0`、`RRAutotestRunner strings=0`**；冷启动 **`ver=1.2.1 rss=10.88MB`**，15 秒前后台往返 **0 新增崩溃**。
- **完整明细报告**：[evidence/v1.2.1/FINAL_ACCEPTANCE_REPORT.md](evidence/v1.2.1/FINAL_ACCEPTANCE_REPORT.md)
- **历史里程碑归档**：[evidence/HISTORY.md](evidence/HISTORY.md)

---

## 1. 版本演进总览

| 版本 | 真机回归 | 关键内存 / 性能指标 | 核心成果 |
| :--- | :---: | :--- | :--- |
| `v1.0.0` (M4) | `49/49` | `soak_20 46.37 MB / 9.48 ms` · `soak_play 600.2s peak 17.36 MB` | 完整 TLS/ICY/HLS 音频链、4-Tab 拟物界面、4× 超采样图标 |
| `v1.1.0` | `77/77` | 横屏 20 切台 `49.56 MB / 10.61 ms` | 4 款 480×320 横屏拟物机壳、严格方向隔离 |
| `v1.1.1` | `84/84` | 横屏 20 切台 `47.40 MB / 11.09 ms` | 机壳精修、HLS 4s 平滑防 `0 KB/s`、横屏方向崩溃根治、音量旋钮居中 |
| `v1.2.0` | `87/87` | 横屏 20 切台 `48.96 MB / 9.64 ms` · 冷启动 `10.85 MB` | 统一 1,479 华语 + 懒加载世界库、3× 超采样 + 1:1 矢量聚焦地图、卡带盲盒、`292×168` 滚轮播放页 |
| **`v1.2.1`** | **`90/90`** | **横屏 20 切台 `49.20 MB / 10.37 ms` · `soak_20 47.29 MB / 19.85 ms` · 冷启动 `10.88 MB`** | **`320×321 pt` 全幅地图 + 三档可拖拽滑盖抽屉、双向智能联动、博朗曲名尾部省略号修复、18/18 禁用符号门禁** |

---

## 2. Release 构建与安全门禁（`evidence/v1.2.1/verify_release.txt`）

- 正式交付包（`packages/`，本地保留不入库）：
  - `com.example.retroradio_1.2.1_iphoneos-arm.deb`（`2,752,540 B`）
  - `RetroRadio.ipa`（`2,752,864 B`）
- `Mach-O`：`ARM V7 EXECUTE PIE`，`LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1`，`Hash choices=sha1`，gzip `.deb`
- 禁用 iOS 7+ 与 OpenGL ES 符号（含 `usingSpringWithDamping`）：**18/18** `otool=0 strings=0 nm=0`
- Release 剥离：`RRAutotestRunner strings=0`
- 数据分区安装：`/var/mobile/LegacyApps/RetroRadio.app` + `/Applications/RetroRadio.app` 软链
- 全部 `.sh` 与 `layout/DEBIAN/*` 为 LF 换行；部署/测速脚本均改为读取 `.mh_secrets` / 环境变量，仓库内无硬编码设备 IP 或口令。

---

## 3. 终版证据清单（`evidence/v1.2.1/`）

- `sheet_3states_composite.png`：全幅地图 + 三档滑盖抽屉 3×1 对比图
- `v121_ui_composite.png`：真机 10 屏竖屏总览
- `landscape_skins_composite.png`：真机 4 屏横屏机壳总览
- `verify_release.txt`：Release `verify.sh` 完整输出
- `autotest.log` / `crash_check.txt`：`90/90 PASS` 全量日志与崩溃差量检查
- `release_launch.log` / `release_crash_check.txt`：Release 冷启动与 15s 前后台往返验证
- `screenshots/`：全套 `@2x` 原始截图
