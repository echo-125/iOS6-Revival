# agent.md — iOS6 Revival 仓库协作与提交硬规范

本文件约束所有在此仓库（`iOS6-Revival`）工作的 AI Agent（Antigravity / DSH 等）与自动化脚本。本机私有环境信息、真机 IP/口令与实验备忘一律放在被 `.gitignore` 忽略的 `AGENT.local.md` 或 `.mh_secrets` 中，**严禁写入本文件或任何入库文件**。

> 底层工程方法学（现代 TLS 通道隔离、回环代理 206/HLS 铁律、512 MB 性能调优、证伪清单、iOS 6 UI 陷阱与老机型迁移路线）已统一沉淀至 [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md) 与 [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md)，本文件只固化协作边界、开工流程与提交红线。

---

## 一、远端仓库洁净红线（强制）

1. **严禁向 Git 提交任何过程产物与验收材料**：
   - 所有 `evidence/` 目录（`**/evidence/`：真机自测日志、部署日志、CrashReporter 对比、中间过程截图、验证输出）；
   - 开发计划与规范草稿（`*DEVELOPMENT_PLAN*.md`、`PLAN*.md`、`SPEC*.md`）；
   - 阶段/最终验收与复盘报告（`*ACCEPTANCE_REPORT*.md`、`FINAL_ACCEPTANCE_REPORT.md`、`POC_RETROSPECTIVE_REPORT.md`、`*REPORT*.md`、`*ACCEPTANCE*.md`）；
   - AI 施工提示词（`*PROMPT*.md`）、方案评审提案（`*PROPOSAL*.md`）、审计草稿（`*AUDIT*.md`）、交接快照与待办计划（`HANDOFF.md`、`NEXT_WORK.md`）、过程归档（`HISTORY.md`、`docs/local/`）及临时实验记录。
2. **仅本地保留，绝不强制入库**：上述文件统一受根目录 `.gitignore` 保护，**严禁使用 `git add -f`** 将其推送至远端。
3. **只取消追踪、不擅删本地证据**：清理已误追踪的过程文件时，一律使用 `git rm -r --cached`，保留本地磁盘文件供排查与复盘。

---

## 二、允许入库的文档与图片范围

- **文档**：仅限 `README.md`、`CHANGELOG.md`、`LICENSE`、`agent.md`、以及极少数面向开源用户/维护者的精简架构或工程手册（如 `docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md`、`docs/skill-ios6-jailbreak-app.md`、`docs/README.md` 及各项目必要的技术参考）。
- **展示图片**：`README.md` 如需配图，**只允许**在对应项目的 `<project>/assets/`（或仓库根 `docs/`）存放极少数最终成品展示图；**严禁在 `README.md` 中直接引用 `evidence/` 路径或会随忽略而失效的相对链接**。
- **公开文档去私有化**：根 `README.md` 与公开手册不写入本机私有目录名、未入库调研稿、内部对话编号或个人设备信息。

---

## 三、子项目隔离与权限边界

| 任务类型 | 允许修改范围 | 严禁操作 |
| :--- | :--- | :--- |
| 修复/迭代某个 App | 仅该子项目目录内对应文件 | 越界修改 `LegacyNetworkKit/`（冻结基线）或其他同级子项目 |
| 修改底层网络/模板/根规范 | `LegacyNetworkKit/`、`templates/`、根 `docs/`、根 `scripts/`（需明确授权） | 未经全量回归直接升级 `LegacyNetworkKit`（冻结 `eb85009`） |
| 清理临时产物 | 仅 gitignored 的构建缓存（`.theos/`）、旧包与临时日志 | 删除任何 Git 追踪文件、`.mh_secrets`、应用资源或未跟踪的本地 POC 目录 |
| 文档与经验沉淀 | 根 `README.md`、根 `docs/`、`agent.md`、`.gitignore` 最小补充 | 写入真实 Cookie/Token/密码/IP 或指向 gitignored 文件的死链 |
| 真机与远端操作 | 仅在用户明确授权下执行 SSH 部署/测试/push | 未经授权 SSH 真机、编译部署、`git push`、读取账号文件内容 |

补充铁律：
1. **禁止在仓库根盲目暂存**：严禁在仓库根执行 `git add -A` 或 `git add .`；必须精确暂存目标路径。
2. **零凭据泄露**：禁止读取、打印或提交 `.mh_secrets`、账号 plist、Cookie/Token、私钥、真实手机局域网 IP、root 密码或本机绝对隐私路径。部署/测速脚本统一通过环境变量（`DEVICE_IP` / `DEVICE_PW`）或 `.mh_secrets` 读取。
3. **产物落位**：构建缓存（`.theos/`）、打包产物（`packages/`）、临时脚本与日志必须落在项目子目录内且被 `.gitignore` 忽略，禁止写入磁盘根、桌面、用户主目录或系统临时目录。

---

## 四、标准开工流程（Read-First Protocol）

1. **只读盘点**：先执行 `git status --short`、`git branch -a`、`git log --oneline -n 10`，确认分支、基线与未跟踪目录。
2. **先读规范再进项目**：依次阅读本文件、`docs/README.md`，涉及网络/媒体/性能时再读 [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md) 与 [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md)。
3. **读目标子项目上下文**：先读子项目 `README.md`、`HANDOFF.md`（如有）、`Makefile`、`control`、`scripts/verify.sh` 及 `docs/`。
4. **先基线、后改动**：性能或内存优化先在旧代码上跑固定口径的 3 轮中位数基线；一次只改一个变量；无收益即回退并删死代码。
5. **收尾核验**：按任务范围运行 `scripts/verify.sh`、真机自测（确认 CrashReporter 差量 `0`）、`python scripts/check_md_links.py` 及凭据扫描。

---

## 五、iOS 6 硬性构建门禁（摘要）

- 仅限 **Objective-C / C / C++**（ARC 开启），无 Swift / Flutter / RN / OpenGL ES。
- 每个工程 `Makefile` 必须满足：
  - `TARGET := iphone:clang:6.1:6.0`
  - `ARCHS := armv7`
  - `TARGET_CODESIGN_FLAGS := -Hsha1 -S`
  - `THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip`
  - `_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh`
- 全部 `.sh` 与 `layout/DEBIAN/*` 必须为 LF 换行；始终验证从 `.deb` 解出的二进制（而非 `.theos/obj/` 未签名副本）；正式版须剥离自测代码（`ENABLE_AUTOTEST=0`）。
- 设备端无 `ps/top/head/tail/awk/sort/screencapture`；音频测试前先 `killall -9 'Music~iphone'`，严禁在测试前 `killall -9 SpringBoard`。
- 修改图标后如需强制刷新 SpringBoard 缓存，须更新 plist 缓存身份并清理 `com.apple.IconsCache/<bundle>*` → `uicache` → `sbreload`。

---

## 六、提交前强制自检清单

每次 `git commit` 前必须依次核对：

1. 执行 `git status` 与 `git diff --cached --name-only`，确认暂存区：
   - **0 个** `evidence/` 目录或文件；
   - **0 个** `*PLAN*`、`*REPORT*`、`*ACCEPTANCE*`、`*PROMPT*`、`*PROPOSAL*`、`*AUDIT*`、`HANDOFF.md`、`NEXT_WORK.md`、`HISTORY.md` 等过程文档；
   - **0 个** `.deb` / `.ipa` / `.theos/` / `packages/` / `*.log` 大文件或构建缓存；
   - **0 个** 跨子项目误改文件。
2. 扫描 `git diff --cached` 新增行，确认不含真实局域网 IP、root 密码、Cookie/Token、私钥或本机绝对路径。
3. 若改动了 Markdown 文档，运行 `python scripts/check_md_links.py` 确认全部相对链接有效（无指向 `evidence/` 或已移出文件的死链）。
4. 未经用户明确要求，不擅自删除未跟踪的本地文件或 POC 目录。
