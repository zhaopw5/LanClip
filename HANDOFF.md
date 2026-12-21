# LanClip 交接文档（2026-12-17 21:20，Windows 0.1.2 / Android 0.1.2）

> **勘误（2026-12-17 21:45，阶段 1 对照实验后；保留原文记录）**
>
> 本文 §3、§6 对 Windows 完整性 RID 的映射写错了，并由此得出「Explorer 以管理员运行、必须提权」的错误结论，**该解释撤回**。正确基准：**4096 = Low，8192 = Medium，12288 = High**。实测：`myApps` 显式 Low（OI/CI），`lanclip`、`dist`、`LanClip.exe` 继承 Low；Explorer、任务栏、`standUp`、当前普通 PowerShell 均为 **Medium (8192)**。A/B 对照（同一构建和 SHA-256）：放在原 Low 树下的 `LanClip.exe` 进程为 Low (4096)，无托盘图标；放到 `%LOCALAPPDATA%` 无 Low 标签目录后进程为 Medium (8192)，UIA 在 `^` 溢出区观察到 `LanClip · 局域网剪贴板`，最小化到托盘/再次启动恢复/退出均成功。结论：**Low 标签继承 → Low 进程 → 无法向 Medium 任务栏注册图标**，不是管理员权限问题。**不要把提权作为默认方案**；0.1.2 的 UAC/管理员重启入口与误导文案将在阶段 2 移除。详见 [`docs/windows-tray-ab-results.md`](docs/windows-tray-ab-results.md)。以下 §3、§6 的原始实验记录仅保留作历史，不再作为结论。

> **阶段 4 最终状态（2026-12-17 22:00，0.1.3）**：托盘问题已通过**普通权限安装到 `%LOCALAPPDATA%\\Programs\\LanClip`** 解决（进程 Medium 8192、无 UAC、UIA 溢出区可见 `LanClip · 局域网剪贴板`）；数据已迁移到 `%LOCALAPPDATA%\\LanClip\\data`（20 历史/2 设备/4 媒体，迁移前备份与旧数据一致）；旧 `dist\\...\\data` 与 0.1.2 便携程序归档保留作回滚。已移除管理员/UAC 入口。完整结果、验证、待验证与回滚见 [`docs/windows-tray-resolution.md`](docs/windows-tray-resolution.md)。下方 §1–§8 为 21:20 的历史交接；凡与阶段 4 冲突处，以本勘误和阶段 4 文档为准。

> **Phase 05（2026-12-18 18:50，0.1.4 源码/隔离构建）**：远程复审的 P1-01（build 回滚禁止删除仍含数据的目录）、P1-02（OutputDir 归属校验）、P2-01（自定义 DataDir 与安装版默认路径统一，marker format=2）、P2-02（原生 TrayIconHost + Shell_NotifyIconGetRect 真实注册确认与失败恢复）、P3-01（断言括号/负向测试）及安装器回滚/目录重叠/长期记忆三项检查均已修复/验证；全部用隔离测试目录，**未部署、未读写真实数据、未操作正式实例**。0.1.4 隔离产物与 Android APK 已构建；生产仍是 0.1.3。详见 [`docs/windows-tray-phase05.md`](docs/windows-tray-phase05.md)。

> **Phase 06 设计评审（2026-12-18，未实施）**：计划分支 `plan/device-transfer`（`636dbea`）已合并（`964d4be`）。按新路线，剪贴板保留为独立模块，新增文件传输为第二模块；本轮只交付架构、Windows/Android 12 屏 UI 原型与三套原创图标候选，**未改生产代码/资源/图标/包名/安装与数据路径，未开始 07**。评审入口：[`docs/roadmap/06-design-review.md`](docs/roadmap/06-design-review.md)；待用户审阅/选定后再按阶段 07–12 逐步实施，每阶段独立提交与推送。

> **Phase 05-R（2026-12-18 21:00 后，0.1.4 源码修复，未部署）**：远程复审的 P1-01 托盘 HWND 失效（已复现 MainForm 句柄重建/陈旧注册；改为独立 `TrayMessageWindow` + 真实 Shell 交互验证）、P1-02 空目录删除（仅真正空目录非递归删除；读失败/非空/并发保留）、P2-01 回滚路径（marker 先解析；PS5.1/PS7 共享解析器 17/17；malformed 报错；T10 实际启动验证）已修复。**未改界面/未发布/未安装；生产仍是 0.1.3 旧界面；真实 Explorer 重启仍待验证。** 详见 [`docs/windows-tray-phase05r.md`](docs/windows-tray-phase05r.md)。

> **Phase 06-R（2026-12-18 21:30 后，仅设计修订，未实施、未开始 07）**：按远程复审修订设计：架构保留模块化单体，改为 `LegacyClipboardHost`(HTTP 8765) + `SecureTransferHost`(HTTPS 8766) 两个独立宿主/故障隔离；Android 峰值空间公式；剪贴板未来迁 HTTPS 仅 post-12；TTL 统一 10min/离线规则/Android 单电脑/不持久化离线历史/401 只清文件凭据/Phase 07 占位；UI 16 屏（精简原 12 屏 + W7/A7 发送等待三态 + W8/A8 占位，辅助文字 −31~49%）；图标 A–C 保留 + D/E/F 新增，**新推荐 F「双屏一线」**并已用于全部界面 + A–F in-context。**未改生产代码/资源/数据、未生成/部署 EXE/APK；旧 EXE/APK 仍是旧界面。** 评审入口：[`docs/roadmap/06-design-review.md`](docs/roadmap/06-design-review.md)。

> **Phase 05-R2（2026-12-19，安装器/回滚复审修复；未部署）**：空目录删除改 `[System.IO.Directory]::Delete(path,false)`（非递归/不提示/内容出现即失败）+ T11e 非交互并发写入；安装目录归属枚举移除 `SilentlyContinue` + T13 注入读失败；回滚前同时核对当前与备份 marker，V1 A→V2 B→不带 DataDir 回滚明确披露 B→A、回滚后重读 marker 断言报告=实际启动 A、A/B 数据不动（T14），malformed 备份 marker 移动前拒绝（T15）；`test-tray-hwnd.ps1` 每周期逐项断言，33/33。**托盘实现未改；未升版本/未生成安装包/未部署；安装 91/91。** 详见 [`docs/windows-tray-phase05r2.md`](docs/windows-tray-phase05r2.md)。

> **Phase 06-R2（2026-12-19 中午，仅设计修订，未实施、未开始 07）**：按第二轮复审定向修订：Android 底栏固定屏幕底部、发送/接收/拒绝操作栏固定在底部安全区、中间独立滚动；TTL 统一自邀请创建起算 10 分钟；PC→手机离线可等待/手机→PC 离线不能发起；文件角标只计 incoming pending invitations（W1/W4/A1=1，其余无）；A4 预计需预留约 77 MB、W4 约 90 MB；新增源文件在邀请后变更/替换/删除规则（预检整批 0 字节失败/旧邀请失效/无旧重试；传输中失败不落盘；已校验/保存中不追溯；重试复验指纹；推荐 A 待确认）；W7/A7 三态仅设计对照、运行时单态；A–F 保留、不新增候选、F 仍推荐但暂不替换正式图标；已审查的模块化架构/双宿主/托盘实现未改。UI `verify.py` 255 PASS；**未升版本、未生成/部署 EXE/APK、未改生产代码/资源/数据；旧 EXE/APK 仍是旧界面。** 评审入口：[`docs/roadmap/06-design-review.md`](docs/roadmap/06-design-review.md)。

> **Phase 05-R3（2026-12-19，安装目录归属定向修正；未部署）**：安装目录归属预检由 `Get-ChildItem -Recurse -File` 改为直接子项 `Get-ChildItem -LiteralPath $installFull -Force -ErrorAction Stop`（无 `-File`/无 `-Recurse`，含隐藏项）；无 marker 时只有零子项才允许替换；枚举失败拒绝。新增 T16a（仅空子目录）、T16b（仅隐藏文件）、T16c（仅隐藏空子目录）：全部拒绝，结构快照/隐藏属性/内容不变，无半成品/回滚/staging/backups 残留。安装套件 **97/97**（T0–T16），其余回归通过。**只改安装器归属预检与安装测试；托盘/架构/应用源码未动；未升版本/未生成安装包/未部署。** 详见 [`docs/windows-tray-phase05r3.md`](docs/windows-tray-phase05r3.md)。

> **Phase 06-R3（2026-12-19 下午，第三轮定向设计修订；未实施、未开始 07）**：修复总览板 CSS `display:block` 覆盖（改 `display:flex`）、重建三份内嵌 CSS 的 HTML、重导 Windows 2880×4539/Android 1840×2389 总览板、16 屏核对（Android 底栏/操作栏贴底、Windows 侧栏到底）；`verify.py` 正常 **390 PASS**，并新增实际板图检查与 `--negative-control`（对 `d1db9cb` 缺陷板同一套检查：Windows 16/34 FAIL、Android 40/66 FAIL；fixture 入库并标注非交付）。源文件语义修正：源版本检查=文件属性+身份（best-effort，不保证所有内容变化，原地覆盖可能漏检）；SHA-256 仅传输完整性、不兜底源版本；整批 0 字节仅正式传输前预检；正式传输中每文件读取前再次 revalidate，后续文件变化保留已 saved、停该文件与剩余未发送（不称整批 0 字节）；多文件后续变化进测试清单；架构/transfer-contract/UI 同步。A–F 保留、F 推荐不替换正式图标；架构/双宿主/托盘未改；未升版本/未生成 EXE/APK；旧 EXE/APK 仍旧界面。评审入口：[`docs/roadmap/06-design-review.md`](docs/roadmap/06-design-review.md)。

 > **剪贴板图片双击打开（2026-12-21，preview.3；开发分支 `feature/phase07-app-shell`；未部署）**：最新交付为 **0.2.0-preview.3**（构建代码 `914c46b`；Windows ZIP `C:\Users\zpw\AppData\Local\LanClipTrayAB\image-open\delivery\windows\LanClip-0.2.0-preview.3-win-x64.zip`，61,872,894 B，SHA-256 `CD1C7AC5…`；EXE `1692E0D7…`/DLL `B9FEC408…`，FileVersion 0.2.0.3；Android APK `...\image-open\delivery\android\LanClip-android-0.2.0-preview.3.apk`，7,280,445 B，code 8，SHA-256 `7A021764…`）。**双击图片卡片**→ Windows 默认查看器打开完整缓存图；单击/复制仍复制；文字卡/复制芯片双击不打开；图片卡提示“双击打开”；Ctrl+Enter 打开选中图片；缺失文件给出安全错误、不崩；不改协议/历史/Android UI。验证：单测 63/63；`verify-image-open` 最终包 5/5（真实默认查看器窗口打开 + 缺失路径）；最终包截图 `docs/roadmap/evidence/phase07-r1-image-open/`（W1 可见提示）；物理鼠标双击未自动化（opt-in handler seam + 真实查看器验证，见 `docs/roadmap/07-r1-image-open.md`）。preview.2 已被 preview.3 取代；未部署/未合并 main/未进入 08。

> **Phase 07-R1 返工（2026-12-19，开发分支 `feature/phase07-app-shell`；未合并 main/未部署/未进入 08）**：针对 `docs/LanClip-07-R1-review-plan.md`。最新交付为 **preview.2**（构建代码 SHA `0f33a5a`）：Windows ZIP `C:\Users\zpw\AppData\Local\LanClipTrayAB\phase07-r1\delivery\windows\LanClip-0.2.0-preview.2-win-x64.zip`（SHA-256 `63FC1CC1…`；EXE `7E4B0867…`/DLL `98A2F02C…`/FileVersion 0.2.0.2）；Android APK `...\phase07-r1\delivery\android\LanClip-android-0.2.0-preview.2.apk`（versionCode 7；7,280,189 B；SHA-256 `F2D3D123…`）。R1 结果：剪贴板默认测试隔离 runner 30/30、0 次 OS 调用/无快照，旧真实运行/真实 E2E SKIP（独立会话/VM 当前无）；Android 绑定 receiver+session、JVM 16 类 113 例、A→B 旧文字/图片 0，无设备真机未测；Windows 安全 seam 合并刷新/增量列表，100 条×3 轮 max gap 500/500/500ms、突发 4500→500ms、0 告警，原 6890ms 未精确复现（OS 写回显成本排除）；安装器 marker 内容核对/夹具注入/回滚真实位置，T0–T22 157 passed (T0–T22 + T22c/d)（PS5 外層；T22 实际子进程 PS5.1/PS7 均记录；外层 pwsh7 全量未完成）；导航 100 往返=200/200 切换、断连 10/10、托盘 30/30、启停 10/10；协议级新×旧 9/9（模拟）；旧真实运行/旧→新升级/真机互通仍 SKIP/未测。最终 preview.2 冒烟 18 PASS/0 FAIL（S1/S2=200 切换/断连 10/托盘 30/启停 10；interop/stress 在同修复代码 artifact-after 通过、最终包未复跑；矩阵 §11）；最终包 W1/W8 截图 `docs/roadmap/evidence/phase07-r1/windows/`。完整报告 `docs/roadmap/07-r1-rework-report.md`、矩阵 §9/§10/§11、`tests/phase07/README.md`、`android/PHASE07-R1-2-EVIDENCE.md`、`docs/roadmap/evidence/phase07/win-r1-3/SUMMARY.md`。**待远程复审；不合并 main、不部署、不进入 08。**

> **Phase 07 预览版交付（2026-12-19 16:20，开发分支 `feature/phase07-app-shell`；未部署、未合并 main、未开始 08）**：Windows 预览 `0.2.0-preview.1`（FileVersion 0.2.0.1；真实 Windows 新界面截图 21 张，W2 QR/配对码/IP 与 settings/logs 用户名已脱敏；Android 无设备/模拟器无截图）；Android 预览 APK `505E237A…`（8,603,620 B / versionCode 6）。Windows 单测 52、安装 142、便携 9、build 安全 23、托盘 HWND 33、托盘注册 41；Android JVM 66、Lint 0 error。真实 07 新旧互通/新 Windows 稳定性结果见 `07-regression-matrix.md`；Android 真机/UI/相机/SAF/互通、Windows 真实 Explorer 重启/跨屏 DPI/完整压力矩阵未测或部分未测；**待复审/用户验收，不部署、不合并 main、不进入 08**。另记一次测试事故：QA 旧基线脚本恢复剪贴板瞬态异常导致原系统剪贴板 657 字符文本丢失（未入日志/仓库；脚本随后加固），详见 `07-implementation-report.md`。

> **Phase 05-R4 / 07（2026-12-19 下午，开发分支 `feature/phase07-app-shell`；未部署、未开始 08）**：按 `docs/LanClip-05-R4-07-Agent.md` 执行。05-R4 先提交：R4-01 回滚命令（字面量备份匹配、最终绝对脚本/目录、T17 受控执行）、R4-02 便携安全探测（随机 CreateNew、单测 52、运行时 8/8）、R4-03 最终 marker 路径（T18）、R4-04 并发目录保护（T19a–i）、R4-05 文档勘误（单独提交）；安装套件 142 passed（T0–T19）+ 预期 T0 负向失败。随后 07-A..07-G：Windows/Android 模块化 + Signal Paper 新界面（Android 已完成构建/66 测试；Windows 见 07 实现报告）、回归/互通、Windows ZIP 与 Android 预览 APK、真实截图与报告（详见 [`docs/roadmap/07-implementation-report.md`](docs/roadmap/07-implementation-report.md)）。**不部署正式版、不合并 main、不进入 08、不动真实数据/自启/防火墙/ACL。**

> 用户已要求停止继续排查，先交接给下一位工程师分析。**Windows 托盘图标问题尚未解决**；0.1.2 目前是「解释 + 降级 + 提权重启入口」方案，根因仍未闭环。下面把已确认的事实、做过的实验、当前代码状态和下一步建议全部列清楚。

## 0. 一分钟摘要

- 项目：`C:\Users\zpw\Desktop\myApps\lanclip`；远端：`https://github.com/zhaopw5/LanClip`；分支 `main`。
- 最新功能提交：`b5dac2a fix: portrait laser-free scanner, tray/close prompts, and non-blocking network refresh (0.1.2)`（本交接文档在其后另有一个提交）。
- Windows **0.1.2**：已修「UI 特别卡/点不动」（61 个网络接口的同步枚举移出 UI 线程，实测 `WM_NULL` 最大 1ms）；点 X 不再静默（弹关闭选择框）；启动时若检测到任务栏权限高于本进程，弹「让托盘图标显示出来」→「以管理员身份重启」（UAC）；「暂不」则继续普通权限。
- Android **0.1.2**：扫码页改为自定义竖屏 `PortraitCaptureActivity`，并用 `ViewfinderView.setLaserVisibility(false)` 去掉红线；语言选择器重复「简体中文」已修（只列有 `_language_name` 的词典、同名去重）。38/38 JVM 单测通过。
- **仍未解决**：Windows 托盘图标。当前 LanClip 在用户机器上总是以 **Medium（0x1000）**运行，而任务栏 Explorer 是 **High（0x2000）**；Medium 进程调用 `Shell_NotifyIconW(NIM_ADD)` 直接返回 `False`，Windows 不允许低完整性进程在 High 任务栏加图标。`standUp` 的托盘能用，是因为它的进程是 **High**（18:23:45 由 Explorer 以 `--tray` 启动，Run 键自启动）。
- 关键未解疑点：**从 High Explorer 进程启动的 LanClip 仍变成 Medium**（21:16:37 pid 2088，父进程 explorer 20496，Explorer 也是 8192）。而 `stand up.exe`（manifest 也是 `asInvoker`）是 High。已排除「manifest 的 assemblyIdentity 写法」这一单一原因；已发现「同一个 7zFM.exe，从 `C:\Software\7zip\7-Zip\` 启动是 High，复制到项目 `.tmp\pathtest\` 启动却变 Medium」这一重要线索。下一步最值得查 **路径/位置/启动方式（Run 键 vs 双击）/安全策略**。
- 当前机器上还留着一个用户启动的 LanClip 进程（pid 2088，Medium，服务在 8765，已 defer 提权重启）；不要随手杀它。`dist\LanClip-win-x64\data` 现有 **14 条历史、2 台已配对设备**（请勿删用户数据）。
- `dist/` 被 `.gitignore` 忽略，所以 GitHub 上只有源码和文档，没有 exe/APK；本地 `dist\` 产物仍在（见 §2）。

## 1. 用户反馈时间线（本轮）

1. 用户反馈：
   - Android 扫码框中间有红色横线，且扫码默认横屏（习惯竖屏）。
   - Windows 依然没有托盘图标；点 X 直接消失、无提醒；找不到托盘图标。
   - Windows 有时候特别卡，按钮都没反应，X 也点不掉。
2. 已交付 0.1.2：
   - 扫码：`PortraitCaptureActivity`（portrait + 关激光线）。
   - 卡顿：网络枚举移到后台（见 §4）。
   - 关闭：`ChoiceDialog` 关闭选择框（托盘可用时「最小化到托盘 / 退出 / 取消」；不可用时「以管理员身份重启 / 最小化到任务栏 / 退出 / 取消」）。取消/Esc 返回窗口。
   - 启动时权限不匹配：弹「让托盘图标显示出来」→「以管理员身份重启」/「暂不（继续使用）」。
3. 用户测试后仍反馈「还是没有托盘图标，参考 standUp，它就可以最小化到托盘」，并给出 `C:\Users\zpw\Desktop\myApps\standUp`。随即用户要求停止排查，写交接、提交并推送。

`app.log` 关键记录（`dist\LanClip-win-x64\data\logs\app.log`）：

- `21:05:55` 用户点「以管理员身份重启」→ `21:05:59` `elevated restart was not started (Win32 error 1223 ... 操作已被用户取消)`。
- `21:09:39` 再次点「以管理员身份重启」→ `21:09:40` 同样 `Win32 error 1223`（0.74s）。
- `21:16:09` 第三次点「以管理员身份重启」→ 日志到 `user requested an elevated restart from settings; launching LanClip as administrator` 后**没有** `not started`。**注意**：当时本会话为了做别的实验 `Stop-Process` 了 pid 19416，正好在 UAC 等待期间；因此这次 UAC 被中断，不能判断 UAC 是否本可成功。**以后不要在提权等待期间杀 LanClip。**
- `21:16:37` 用户从资源管理器重新启动：pid 2088，**ParentProcessId=20496（explorer，8192 High）**，但 pid 2088 integrity=**4096 Medium**；`tray capability check: taskbarElevatedAboveCurrent=True`；`21:16:45` 用户选了「暂不」；`21:17:50` 第二次启动触发已有实例唤起；`21:17:54/56` 语言 en→zh。

## 2. 当前产物与运行状态

- 本地最新构建（不是 git 跟踪内容）：
  - Windows：`C:\Users\zpw\Desktop\myApps\lanclip\dist\LanClip-win-x64\LanClip.exe`，FileVersion `0.1.2.0`，ProductVersion `0.1.2+a0705fc...`（注意：构建时 HEAD 是 `a0705fc`，随后才提交 `b5dac2a`；功能代码包含 b5dac2a 的改动）。
  - Android：`C:\Users\zpw\Desktop\myApps\lanclip\dist\LanClip-android.apk`，**7,225,039 字节**，SHA-256 `A5ECD84BB627F0994F715A03EAD036618CBB3BF85B81EABEF316743348CCCB88`，`versionCode=3`，`versionName=0.1.2`，debug 签名。
- 运行中的进程：`LanClip.exe` pid **2088**（21:16:37 启动，Medium，parent explorer 20496；用户已点「暂不」；语言已切回 zh）。**不要默认杀掉它**；如果要重启做实验，先考虑用户可能正在用。
- 用户数据：`dist\LanClip-win-x64\data\`：
  - `history.json`：14 clips，`nextSeq=15`；
  - `devices.json`：2 台已配对设备；
  - `settings.json`：`language=zh, port=8765, serverName=ZPW, autoStart=false`；
  - 日志：`logs\app.log`、`server.log`、`clipboard.log`（2 MiB 轮转，保留 `.1`）。
- `dist/`、`.tmp/` 都被 `.gitignore` 忽略（`dist` 不在 GitHub 仓库里；`.tmp` 已在交接前清理，里面是本轮测试产物）。**没有删除用户 data。**
- 工作区状态：功能提交 `b5dac2a` 之后应为干净；本交接文件是新提交。

## 3. 托盘问题：已确认的事实与实验

### 3.1 结论一：Medium 进程无法在这台机器的任务栏加图标

- 任务栏 `Shell_TrayWnd` 的 owner 是 explorer.exe（当前 **10636**，8192 / High；另有 `/factory` 窗口进程 8564、20496，也都是 8192）。
- 在本机，LanClip 的所有普通启动（从 Explorer 双击、从 Shell.Application、从本会话 `Process.Start`）实测都是 **4096 / Medium**；`TraySupport.IsTaskbarElevatedAboveCurrent()` 记录 `True`。
- 原始 Win32 探针（net10 WinExe，Medium）：直接 `Shell_NotifyIconW(NIM_ADD)` → **返回 `False`，`GetLastError()=0`**，UIA 溢出不显示。
- 高权限（High）PowerShell WinForms `NotifyIcon` 探针（`powershell.exe`/`pwsh.exe` 作为 High 子进程）→ 图标出现在 `^` 溢出区。说明「High 进程的托盘机制在本机可用」。
- 根因不是 `NotifyIcon` 创建时机（虽然 0.1.1 修的「Show 之后延迟 350ms」也是真问题）；**现在是完整性级别屏障**。

### 3.2 standUp 为什么可以

- `stand up.exe` 当前进程 **21128**：`integrity=8192 (High)`，`ParentProcessId=10636`（主 Explorer），`StartTime=2026/12/17 18:23:45`，`CommandLine="...stand up.exe" --tray`。
- `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 有：`stand up = "C:\Users\zpw\Desktop\myApps\standUp\dist\stand-up-windows-x64\stand up.exe" --tray`。它是在 18:22:50 Explorer 重启/登录后约 55s 由启动项启动的（High）。
- `stand up.exe` 的 manifest **也是** `requestedExecutionLevel level="asInvoker" uiAccess="false"`，且是 PyInstaller 打包的原生启动器；**并不能证明「双击 standUp 图标」也一定是 High**（用户看到的托盘很可能是这个 Run 键启动的 High 实例）。`C:\Users\zpw\Desktop\stand up.lnk` 存在。
- 可以试：把 `stand up.exe` 复制到项目 `.tmp` 后从 Explorer/高权限 shell 启动、以及看它的 `--tray` 启动路径，对照验证「路径/启动方式」哪个决定性。

### 3.3 已跑过的完整性实验（都在本轮 21:10–21:20）

通过 C# `OpenProcessToken + GetTokenInformation(TokenIntegrityLevel)` 读取 RID（0x2000=High，0x1000=Medium；所有相关进程 `TokenElevationType=3 (Limited)`、`TokenElevated=0`，即「High 但非完全提权」的受限令牌；**不要只按常规 UAC 语义推断**）。

| 启动对象 | 启动方式/路径 | 结果 |
|---|---|---|
| `LanClip.exe` pid 2088 | **Explorer 20496 (High)** 启动，path=`dist\...` | **Medium 4096**（21:16:37） |
| `LanClip.exe` | Shell.Application.ShellExecute | Medium 4096（pid 12728，parent 10788） |
| `LanClip.exe` | 本会话 `Process.Start`（一般测试） | Medium 4096 |
| `stand up.exe` 21128 | Explorer 10636 + Run 键 `--tray`（18:23:45） | **High 8192** |
| `7zFM.exe` | 原路径 `C:\Software\7zip\7-Zip\7zFM.exe`，从 High pwsh 启动 | **High 8192** |
| `7zFM_copy.exe` | 同一 exe **复制到 `lanclip\.tmp\pathtest\`** 后启动 | **Medium 4096**（关键线索！） |
| `pwsh.exe` / `powershell.exe` / `cmd.exe` | 从 High pwsh 启动 | High 8192 |
| `notepad.exe` / `charmap.exe` | 从 High pwsh 启动 | High 8192 |
| 小 .NET 10 WinExe（`win32tray` / `mtest`） | 从 High pwsh；3 种 manifest 变体（有 assemblyIdentity 无 type / 无 assemblyIdentity / 有 type="win32"） | 全部 Medium 4096 |
| .NET Framework `csc` 编译的 WinForms（`fxtest.exe`） | 放在 `.tmp\fxtest\` 启动 | Medium 4096 |
| 高权限原始托盘探针 | High 的 PowerShell WinForms `NotifyIcon` | 图标出现在溢出区 |
| Medium 原始托盘探针 | `.tmp\win32tray`（Win32 `Shell_NotifyIconW(NIM_ADD)`） | **False, err=0**，不显示 |

**重要未决问题**：为什么同一个 7zFM.exe 换个目录就从 High 变 Medium？为什么 Explorer High 启动 LanClip 仍 Medium，而 Run 键启动的 standUp 是 High？可能方向（尚未验证）：

1. **路径/位置策略**：`C:\Software\...`、`C:\Program Files` 等受信路径 vs `Desktop\myApps\...`、项目 `.tmp`；Windows 11 的 Administrator protection / Smart App Control / WDAC / AppLocker / Defender 可能对 Desktop/用户目录里的未签名程序降权（或按「受信位置」给 High）。
   - 建议矩阵：把同一份 LanClip **复制到 `C:\Software\LanClipTest\`、`C:\ProgramData\LanClipTest\`、`C:\Users\zpw\Desktop\LanClipTest\`**，分别用 Explorer 双击/ShellExecute 启动，测 integrity + 是否出托盘。若 `C:\Software` 下是 High，则解决方案是部署到项目外固定目录 + 桌面快捷方式（注意 myApps 全局规则允许「需要固定位置才能运行」的部署产物放外面；源码仍在 myApps）。
   - 同时比较 `7zFM_copy.exe` 的 Alternate Data Streams（Zone.Identifier）、ACL、父目录属性；比较原始 7zFM（High）与复制品（Medium）。`Get-Item -Stream *`、`icacls`、`Get-ItemProperty ... AppCompatFlags\Layers` 都未发现 LanClip 的条目。
2. **Run 键/启动项路径**：Run 键启动时 Explorer 可能是 High 且没有窗口进程的降权；`standUp` 的 `--tray` 就是 Run 键。可试：在 `HKCU\...\Run` 增加 LanClip `--minimized`，注销/重新登录后看进程 integrity 是否 High；或者用 Startup 文件夹快捷方式。**不要在本机随意重启 Explorer/注销**；先问用户。
3. **Smart App Control / Windows 安全策略 / 企业策略**：查 `Get-MpComputerStatus`、`Get-AppLockerPolicy -Effective`、`Get-CimInstance Win32_DeviceGuard`、事件日志；看是否有「未签名/来自用户目录的 .NET 程序按标准用户运行」的策略。`whoami /priv` 当前只有 SeShutdown/SeChangeNotify/SeUndock/SeIncreaseWorkingSet/SeTimeZone，没有 SeDebug/SeImpersonate；**当前会话无法用 CreateProcessWithTokenW 直接启动 High**（此前尝试返回 Win32 1314）。`Start-Process -Verb RunAs` / `Shell.Application` 从自动化会话启动常卡住；UAC 需要用户点。
4. **Manifest 之外的可执行属性**：已排除「只改 assemblyIdentity 写法」；还可比较 `stand up.exe`（PyInstaller）与 LanClip apphost 的 PE 加载器/签名/包。

### 3.4 提权重启（当前 fallback）情况

- 代码：`windows/Program.cs` 的 `TryRelaunchElevated(args)`（`ProcessStartInfo { Verb = "runas", UseShellExecute = true }`）；`MainForm` 通过 `Program.RestartElevatedRequested=true; ExitApplication()` 触发；等 form closed、释放 mutex/event 后才 `Process.Start`，失败 Win32 1223 时弹 `windows.error.elevate_cancelled`。
- 用户三次点过「以管理员身份重启」：前两次返回 `Win32 error 1223`（用户/系统取消了 UAC）；第三次被本会话的 Stop-Process 打断（见 §1）。**从未确认过 UAC 接受后 LanClip 是否真的 High、托盘是否出现**。
- 因此下一步第一件事：**请用户重新点一次「以管理员身份重启」并点 UAC 的「是」**，观察：
  - 新进程 integrity 是否 8192；
  - `HKCU\Control Panel\NotifyIconSettings` 是否出现 LanClip 条目；
  - `^` 溢出区是否出现 LanClip；
  - `app.log` 是否 `tray capability check: taskbarElevatedAboveCurrent=False`。
  如果 High LanClip 仍然没图标，那就不是完整性屏障（虽然 Medium 的 NIM_ADD=False 已证明）；需要另查 High 下的 WinForms NotifyIcon/tooltip/窗口创建。

### 3.5 当前托盘相关代码位置

- `windows/Core/TraySupport.cs`：比较 `Shell_TrayWnd` owner 与当前进程的 TokenIntegrityLevel；`IsTaskbarElevatedAboveCurrent()`。
- `windows/UI/MainForm.cs`：
  - `OnShown` + `_trayInitTimer`（350ms 后 `BuildTray()`；之前修过 Show 前创建导致不注册）；
  - `OnShown` 定时器里：`tray capability check`、`offering an elevated restart`、`ChoiceDialog` 启动提示、`windows.status.tray_elevated`；
  - `OnFormClosing`/`HandleClosePrompt`/`PromptCloseDecision`/`MinimizeToTaskbar`：关闭选择框；
  - `HideToTray`、`ShowFromTray`、`RecreateTrayIcon`（TaskbarCreated）。
- `windows/UI/ChoiceDialog.cs`：本轮新增的纵向按钮选择框（关闭选择 / 提权提示 / UAC 取消提示）。
- `windows/Program.cs`：单实例 mutex + `_show` 事件、`SignalExistingInstance`、`TryRelaunchElevated`、`Environment.Exit(0)`；`windows/Core/AppPaths.cs` 的 `--minimized`/`--no-elevate`（`NoElevate` 目前未使用）。
- `windows/UI/SettingsDialog.cs`：已加「退出 LanClip」「以管理员身份重启」、`windows.settings.elevated_hint`。
- 相关 locale key：`windows.tray_prompt.*`、`windows.close.*`、`windows.error.elevate_cancelled`、`windows.status.tray_elevated`/`tray_minimized`、`windows.settings.restart_elevated`/`elevated_hint`。

## 4. 本轮已解决、但请复核的改动

### 4.1 Windows UI 卡顿

- 原逻辑：`MainForm.RefreshConnectionUi()` 每 2s（`_tickCount % 4`）在 UI 线程同步 `NetworkAddresses.GetCandidates()` → `NetworkInterface.GetAllNetworkInterfaces()`。本机 61 个网络接口，实测首次 ~206ms + 属性 ~100ms；Wi-Fi Direct/热点切换会触发 `NetworkAddressChanged`，进一步连发 → UI 线程周期阻塞。
- 0.1.2：`RequestAddressRefresh()` 用 `Task.Run` 枚举，`BeginInvoke` 回 UI `ApplyAddresses`；≥1s 节流；`AddressCombo_SelectedIndexChanged` 不再同步枚举；`ApplyStatusVisual`/二维码文本/地址 tooltip 做变更判断；新增 `UI timer stalled for Nms`（>1.5s）与 `network address enumeration took Nms off the UI thread`（>150ms）日志。
- 实测（独立实例，`--minimized` + 非提权）：8s 内 74 次同权限 `WM_NULL` 探测，**max 1ms，0 次 >200ms，0 次超时**。此前没有基线数据，但每 2s 200–400ms 的同步枚举足以解释卡顿。
- 关闭：`OnFormClosed` 中 Kestrel `StopAsync` 最多等 1s（`Task.Run(...).Wait(1000)`），随后 `Application.ExitThread()`，`Program.Main` 末尾 `Environment.Exit(0)`，避免旧版本「停服等 5 分钟 + 僵尸进程占着 mutex」。真实 `WM_CLOSE`（CloseReason=TaskManagerClosing）与 `WM_SYSCOMMAND SC_CLOSE`（CloseReason=UserClosing）均已验证。

### 4.2 Android 扫码

- 新文件 `android/app/src/main/java/com/lanclip/app/PortraitCaptureActivity.java`：
  - `extends CaptureActivity`；`initializeContent()` 调 `super.initializeContent()` 后 `view.getViewFinder().setLaserVisibility(false)`（zxing 4.3.0 的默认激光 `#ffcc0000`，`onDraw` 里由 `laserVisibility` 门控）。
- `AndroidManifest.xml`：新 Activity，`screenOrientation="portrait"`、`theme="@style/zxing_CaptureTheme"`、`exported=false`、`configChanges=...`。
- `PairActivity.launchScanner()`：`options.setCaptureActivity(PortraitCaptureActivity.class)`（保留 `setOrientationLocked(true)`、`QR_CODE`、prompt、`beep false`）。
- 验证：APK `versionCode=3/versionName=0.1.2`；`aapt2 dump xmltree` 确认 `PortraitCaptureActivity` `screenOrientation=1`（portrait）且 theme 存在；dex 含类与 `setLaserVisibility`；**无真机**，竖屏取景、相机方向、实际扫码未验证。原本的解码逻辑没动。

### 4.3 Android 语言列表重复「简体中文」

- 根因：`LocaleCatalog.languageName(code)` 对没有 `_language_name` 的词典回退 zh 的「简体中文」，而 `I18n` 列 assets 根下所有 `*.json`；旧构建若有额外 JSON（残留/测试文件）就会显示多条「简体中文」。
- 0.1.1/0.1.2：`LocaleCatalog.fromJson` 对缺 `_language_name` 的 JSON 记 error 但仍保留取词；`languages()` 只返回有非空 `_language_name` 的词典，并对显示名去重（trim + lowercase）；`languageName()` 对未知 code 返回 code，不再借 zh。`LanClipApp` 启动日志：`locale=...; languages=[zh=简体中文, en=English]`；`BaseActivity.showLanguageDialog()` 写 `language picker opened; languages=[...]`。
- 测试：`LocaleCatalogTest` 改/增：「无 `_language_name` 的 JSON 被隐藏且不借用 zh 名称」「同名只列一次」；其他 37 项保留。8 类 **38/38** 通过。
- APK `assets/` 仅 `zh.json`、`en.json`，各 **293 key**，与根 `locale/` 逐字节一致（en `9fc6aa82…`、zh `49d05a09…`）；当前 `locale/` 也仅这两个文件。用户尚未回报覆盖安装后是否仍重复；若仍重复，看 `app.log` 的 `languages`/`language picker opened`。

### 4.4 其它 0.1.1 历史

- 第二次双击唤起已有窗口（命名事件 `_show`；先 `Mutex.TryOpenExisting` 再信号）；窗口显示后延迟 350ms 建托盘（旧 bug：Show 前创建不注册）；`TaskbarCreated` 重建；构建脚本保留 `dist\...\data`；设置页「退出 LanClip」。
- 备用：`--no-elevate` 选项存在于 `LaunchOptions.NoElevate`，但 0.1.2 已不再自动提权，目前未用。

## 5. 构建 / 测试 / 部署

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip

# Windows Release 编译
dotnet build .\windows\LanClip.Windows.csproj -c Release -v minimal

# Windows + Android 一起发布（会重建 Windows；保留 dist\LanClip-win-x64\data）
powershell -NoProfile -ExecutionPolicy Bypass -File .\deploy.ps1

# 只发布已有 Android APK，不重建 Windows
powershell -NoProfile -ExecutionPolicy Bypass -File .\deploy.ps1 -SkipWindowsBuild

# Android 构建+单测（建议直接 gradlew 并重定向，避免 Gradle daemon 握管道导致外层命令挂住）
cd android
$env:JAVA_HOME='C:\Android\jdk'; $env:ANDROID_HOME='C:\Android\Sdk'
.\gradlew.bat assembleDebug testDebugUnitTest --console=plain *> ..\tests\android-build.log

# Android 只跑单测
.\gradlew.bat testDebugUnitTest --console=plain
```

- `scripts\build-windows.ps1` 默认只替换程序文件，**保留 `data`**；`deploy.ps1` 复制 README/CHANGELOG/allow-firewall/APK；`dist/` 不是 git 内容。
- `deploy.ps1` 默认会重建 Windows；参数只有 `-SkipWindowsBuild`、`-RebuildAndroid`。
- 测试：`tests\e2e_smoke.py`（31/31，旧轮）、`tests\qa_reverify_fixes.py`（17/17，旧轮）；本轮没有跑 Windows 自动化 e2e（只做了 UI 消息探测/关闭流程/手动日志核对），Android 38/38。
- 本轮新增 debug 发现：`Start-Process` / `Shell.Application.ShellExecute` 在自动化会话里启动本 exe 常卡住或慢（SmartScreen/UAC/COM）；测试请优先 `System.Diagnostics.Process.Start`（`UseShellExecute=false`）。同权限助手发 `WM_CLOSE` 得到 `CloseReason.TaskManagerClosing`，**不会**触发 UserClosing 的关闭提示；要模拟 X 请发 `WM_SYSCOMMAND, 0xF060 (SC_CLOSE)`。CUA 对 explorer.exe 的访问审批超时，不能依赖；UIA `Invoke` 对 Explorer 里的 item 在本环境没成功启动 exe。
- CUA 权限：`systemInput=false`，只能窗口级输入；对 Explorer 的 `getApp` 返回 `APP_ACCESS_TIMED_OUT`，已停止使用。`dotnet-stack` 曾临时安装又卸载。

## 6. 给下一位的建议顺序

1. **先确认 UAC 提权路径**：让用户点启动提示的「以管理员身份重启」并在 UAC 点「是」，看 high LanClip 是否真的出现托盘图标（`NotifyIconSettings`/溢出区/日志）。如果 High 仍无图标，另查 High 下的 `NotifyIcon`；如果有图标，问题就变成「让普通启动无需 UAC 就变 High」。
2. **查路径/位置对 integrity 的影响**：把 `LanClip-win-x64` 整个文件夹复制到 `C:\Software\LanClipTest\`（或 `C:\ProgramData`）与 `C:\Users\zpw\Desktop\LanClipTest\`，分别从 Explorer/Shell 启动，测 RID + 托盘；把 `7zFM.exe` 复制到 `C:\Software\...`、`C:\Users\zpw\Desktop\...`、项目 `.tmp` 重复对照（已知：原位置 High，项目 `.tmp` Medium）。查 `Zone.Identifier`/ACL/AppCompatFlags、Smart App Control/WDAC/AppLocker/Defender 事件。
3. **对照 Run 键**：在用户同意下，临时加 `HKCU\...\Run\LanClip` = `"...\LanClip.exe" --minimized`，注销/登录（或在安全窗口外重新登录）测新实例是否 High；或把 `standUp` 复制到项目 `.tmp` 看它是否也 Medium。注意不要随意重启 Explorer。
4. 若找到「目录/启动方式」差异：改用项目外的部署目录（myApps 规则允许 fixed-location 产物）、配桌面快捷方式或 Run 键；验证托盘 + 关闭提示；保留现有 UAC fallback。
5. 只有根因明确后再精简 0.1.2 的提示框（现在每次启动普通权限都会弹「让托盘图标显示出来」；`--minimized` 自启动不弹；关闭提示每次点 X 都会弹）。用户尚未抱怨提示频率，但注意别让用户点太多次。
6. 复核 Android 真机：扫码竖屏、红线是否消失、语言选择器是否只剩两项。旧 APK 未做真机测试，无设备/模拟器。

## 7. 已知限制 / 未验证

- `HKCU\...\Run` 写权限：本环境写 Run 曾被 DSH 策略拒绝（历史记录）；手动设置 AutoStart 未验证成功。当前 `autoStart=false`。
- UAC 提权重启后 LanClip 托盘：**未验证**（见 §3.4）；`Win32 error 1223` 是用户取消或系统取消；第三次被错误打断。
- High PowerShell 探针的图标显示成功，但 High LanClip 未验证。
- Android 扫码页真机取景、相机方向、红线去除视觉未验证；仅静态/dex 检查。
- Android 语言选择器修复未真机确认；assets 仅两份词典。
- `dist/` 不在 GitHub；本轮 APK/Windows 二进制仅本地存在；`tests/qa_report.md` 的 0.1.0 历史记录保留，最新补记在顶部。
- 没有 push 历史（本轮之前从未 push）；`git remote` 原先为空。本交接后已添加 `origin=https://github.com/zhaopw5/LanClip.git` 并尝试推送（见最终消息）。

## 8. 关键文件索引

| 文件 | 说明 |
|---|---|
| `windows/Program.cs` | mutex、单实例信号、提权重启、退出清理 |
| `windows/Core/TraySupport.cs` | 任务栏/当前进程完整性比较 |
| `windows/UI/MainForm.cs` | 主窗口、托盘、定时器/网络异步刷新、关闭/提权提示 |
| `windows/UI/ChoiceDialog.cs` | 本轮新增通用选择框 |
| `windows/UI/SettingsDialog.cs` | 退出/提权重启/语言/网络说明 |
| `android/app/src/main/java/com/lanclip/app/PortraitCaptureActivity.java` | 竖屏无红线扫码 |
| `android/app/src/main/AndroidManifest.xml` | 新扫码 Activity（portrait） |
| `android/app/src/main/java/com/lanclip/app/LocaleCatalog.java` | 语言隐藏/去重 |
| `locale/zh.json`, `locale/en.json` | 293 key；改文案/加语言只动这里（含 `_language_name`） |
| `scripts/build-windows.ps1`, `deploy.ps1` | 保留 data 的构建/发布 |
| `android/scripts/build-android.ps1` | Android 构建+测试 |
| `CHANGELOG.md`, `README.md`, `android/README.md` | 0.1.2 说明与验证边界 |
| `dist/LanClip-win-x64/data/logs/` | 当前运行实例日志（用户数据，勿删） |

---

**最后更新：2026-12-17 21:20（Asia/Shanghai）。** 接手后如要改代码，先 `git pull` 再在 `myApps\lanclip` 里改，不要在 `dist` 里直接改源码；每次交付后给用户完整 exe/APK 路径并 `present` 文件卡（用户 2026-12-17 明确要求）。
