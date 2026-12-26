# agent.md — iOS6 Revival 仓库协作与提交硬规范

本文件约束所有在此仓库（`iOS6-Revival`）工作的 AI Agent（Antigravity / DSH 等）与自动化脚本。本机私有环境信息、真机 IP/口令与实验备忘一律放在被 `.gitignore` 忽略的 `AGENT.local.md` 或 `.mh_secrets` 中，**严禁写入本文件或任何入库文件**。

---

## 一、远端仓库洁净红线（强制）

1. **严禁向 Git 提交任何过程产物与验收材料**：
   - 所有 `evidence/` 目录（`**/evidence/`：真机自测日志、部署日志、CrashReporter 对比、中间过程截图、验证输出）；
   - 开发计划与规范草稿（`*DEVELOPMENT_PLAN*.md`、`PLAN*.md`、`SPEC*.md`）；
   - 阶段/最终验收与复盘报告（`*ACCEPTANCE_REPORT*.md`、`FINAL_ACCEPTANCE_REPORT.md`、`POC_RETROSPECTIVE_REPORT.md`、`*REPORT*.md`、`*ACCEPTANCE*.md`）；
   - AI 施工提示词（`*PROMPT*.md`）、方案评审提案（`*PROPOSAL*.md`）、审计草稿（`*AUDIT*.md`）、过程归档（`HISTORY.md`、`docs/local/`）及临时实验记录。
2. **仅本地保留，绝不强制入库**：上述文件统一受根目录 `.gitignore` 保护，**严禁使用 `git add -f`** 将其推送至远端。
3. **只取消追踪、不擅删本地证据**：清理已误追踪的过程文件时，一律使用 `git rm -r --cached`，保留本地磁盘文件供排查与复盘。

---

## 二、允许入库的文档与图片范围

- **文档**：仅限 `README.md`、`CHANGELOG.md`、`LICENSE`、`agent.md`、以及极少数面向开源用户/维护者的精简架构或工程手册（如 `docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md`、`docs/skill-ios6-jailbreak-app.md`、`docs/README.md` 及各项目必要的技术参考）。
- **展示图片**：`README.md` 如需配图，**只允许**在对应项目的 `<project>/assets/`（或仓库根 `docs/`）存放极少数最终成品展示图；**严禁在 `README.md` 中直接引用 `evidence/` 路径或会随忽略而失效的相对链接**。

---

## 三、子项目隔离与凭据安全红线

1. **一项目一目录，禁止越界混改**：修某个子项目时，只修改该子项目内文件；不得顺手改动 `LegacyNetworkKit/`（冻结基线）或其他同级项目（`PiliPlus-ios6/`、`MorningHubIOS6/`、`lumone-ios6/`、`kumone-ios6/`、`RetroRadio-ios6/`、`WeatherIOS6/`）。
2. **禁止在仓库根盲目暂存**：严禁在仓库根执行 `git add -A` 或 `git add .`；必须精确暂存目标路径。
3. **零凭据泄露**：禁止读取、打印或提交 `.mh_secrets`、账号 plist、Cookie/Token、私钥、真实手机局域网 IP、root 密码或本机绝对隐私路径。部署/测速脚本统一通过环境变量或 `.mh_secrets` 读取。
4. **产物落位**：构建缓存（`.theos/`）、打包产物（`packages/`）、临时脚本与日志必须落在项目子目录内且被 `.gitignore` 忽略，禁止写入磁盘根、桌面、用户主目录或系统临时目录。

---

## 四、iOS 6 硬性构建门禁（摘要）

- 仅限 **Objective-C / C / C++**（ARC 开启），无 Swift / Flutter / RN / OpenGL ES。
- 每个工程 `Makefile` 必须满足：
  - `TARGET := iphone:clang:6.1:6.0`
  - `ARCHS := armv7`
  - `TARGET_CODESIGN_FLAGS := -Hsha1 -S`
  - `THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip`
  - `_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh`
- 全部 `.sh` 与 `layout/DEBIAN/*` 必须为 LF 换行；始终验证从 `.deb` 解出的二进制（而非 `.theos/obj/` 未签名副本）；正式版须剥离自测代码（`ENABLE_AUTOTEST=0`）。
- 设备端无 `ps/top/head/tail/awk/sort/screencapture`；音频测试前先 `killall -9 'Music~iphone'`，严禁在测试前 `killall -9 SpringBoard`。

---

## 五、提交前强制自检清单

每次 `git commit` 前必须依次核对：

1. 执行 `git status` 与 `git diff --cached --name-only`，确认暂存区：
   - **0 个** `evidence/` 目录或文件；
   - **0 个** `*PLAN*`、`*REPORT*`、`*ACCEPTANCE*`、`*PROMPT*`、`*PROPOSAL*`、`*AUDIT*`、`HISTORY.md` 等过程文档；
   - **0 个** `.deb` / `.ipa` / `.theos/` / `packages/` / `*.log` 大文件或构建缓存；
   - **0 个** 跨子项目误改文件。
2. 扫描 `git diff --cached` 新增行，确认不含真实局域网 IP、root 密码、Cookie/Token、私钥或本机绝对路径。
3. 若改动了 `README.md`，确认全部相对链接与图片路径有效（无指向 `evidence/` 或已移出文件的死链）。
4. 未经用户明确要求，不擅自删除未跟踪的本地文件或 POC 目录。
