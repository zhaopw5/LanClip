# Windows 托盘 A/B 对照实验（2026-12-17 21:45）

> 阶段 1 结果；严格按 [`windows-tray-plan.md`](windows-tray-plan.md) 执行。
> **结论：根因已确认 —— `myApps` 的 Low 强制完整性标签被 `lanclip\...\LanClip.exe` 继承，Low 进程无法向 Medium 任务栏注册托盘图标；把同一构建放到 LocalAppData（无 Low 标签）后，进程为 Medium，托盘图标立即出现。**
> 未修改 myApps/ACL，未结束用户进程，未迁移/删除任何用户数据。所有测试使用独立空白数据目录和空闲端口。

## 0. 勘误（推翻 HANDOFF 旧解释）

- Windows 完整性 RID 的正确基准（Microsoft，Event 4688 / Mandatory Integrity Control）：
  - **4096 = Low (0x1000)**
  - **8192 = Medium (0x2000)**
  - **12288 = High (0x3000)**
  - （System = 0x4000；高于 System 的 Protected 级别不在本次范围）
- 之前 `HANDOFF.md` 第 3/6 节把 4096/8192 各高估一档，进而把「Explorer/任务栏比 LanClip 高一级」错解成「Explorer 是管理员、必须提权」。**该结论撤回**。Explorer、任务栏、standUp、当前普通 PowerShell 均为 **Medium (8192)**；LanClip 是 **Low (4096)**。不是管理员/普通用户问题，而是 **Low 标签继承**。
- `0.1.2` 里「以管理员身份重启」、`taskbarElevatedAboveCurrent` 的启动/关闭提示文案都是基于这个错误解释，**阶段 2 将移除**；在阶段 2 之前不要据此建议用户提权。
- 原始实验记录保留在旧 HANDOFF/CHANGELOG 中；以本文件与勘误为准。

## 1. 基线与诊断（阶段 1 步骤 1–2）

- 工作区：`main`，从 `e964179` 快进整合远程分支 `diagnose/tray-integrity` 到 `b973b79`（未覆盖已有工作；无 stash 需要）。执行本实验时 HEAD=`b973b79`。
- 用户生产实例：开始阶段 1 时 **没有 LanClip 进程在运行**（`Get-CimInstance Win32_Process -Filter "Name='LanClip.exe'"` 为空；`http://127.0.0.1:8765/api/ping` 失败）。因此没有结束/干扰生产进程；`dist\LanClip-win-x64\data` 未改动。
- 普通/Agent 终端：`PowerShell PID=22712 Medium S-1-16-8192 (0x2000)`（同一会话；工具终端为 Medium，不是 Low）。`Shell_TrayWnd PID=10636 Medium S-1-16-8192 (0x2000)`。`stand up PID=21128 Medium (0x2000)`。
- **脚本修正**：远程提供的 `scripts/inspect-tray-integrity.ps1` 在 `ConvertSecurityDescriptorToStringSecurityDescriptorW` 里传了 `8`（SACL），导致文件标签一律输出 `no explicit or inherited label returned`。改用 `0x10`（LABEL_SECURITY_INFORMATION）后正确输出 `S:AI(ML;…;LW/ME)`（已在本阶段提交中修复，并保留注释说明原因）。进程 RID 读取逻辑不变。
- 修正后的脚本输出（节选，完整见 `.tmp/phase1/diagnostic-baseline-fixed.txt`，`.tmp` 不提交）：
  - `myApps => S:AI(ML;OICI;NW;;;LW)`（显式 Low，OI+CI，无 I）
  - `lanclip => S:AI(ML;OICIID;NW;;;LW)`（继承 Low）
  - `dist、LanClip-win-x64、LanClip.exe => S:AI(ML;...;LW)`（继承 Low）
  - `standUp => S:AI(ML;OICI;NW;;;ME)`；`stand up.exe => S:AI(ML;ID;NW;;;ME)`
  - `Desktop、C:\Users\zpw、C:\Users => no explicit or inherited label returned`（即按 Medium 默认/无显式标签）
  - `C:\ => S:P(ML;OINPIO;NW;;;HI)`（系统根，勿动）
- `icacls` 独立复核：`myApps` 末行 `Mandatory Label\Low Mandatory Level:(OI)(CI)(NW)`；`lanclip`/`dist`/exe 为 `(I)` 继承 Low；`standUp` 目录 `Medium (OI)(CI)(NW)`，exe `(I)(NW)` Medium；`AppData\Local` 无 Mandatory Label 行。与脚本/进程结果一致。
- 谁设置的 Low/Medium 标签**未知**；ACL 里能看到的 `CodexSandboxUsers` 等条目不能证明操作者（见远程 AGENTS 的提醒）。本阶段**未改任何 ACL/完整性标签**。

## 2. A/B 准备（阶段 1 步骤 3）

- 同一可信源码（HEAD b973b79）、同一 SDK/发布脚本，构建一次到 staging：
  - staging：`C:\Users\zpw\AppData\Local\LanClipTrayAB\stage`（无显式标签 → Medium 目录）
  - 命令：`scripts\build-windows.ps1 -OutputDir <stage>`（自包含 win-x64 Release）
  - `LanClip.exe` SHA-256：`49623F4C7A9E292A0BCFA108437CC346D20078148F13834B7C87DB2B2375F623`
- 两个测试目录（全新，不含 data，不复制安全描述符）：
  - **A（原 Low 树下）**：`C:\Users\zpw\Desktop\myApps\lanclip\.tmp\phase1\A\LanClip-win-x64`
  - **B（LocalAppData 普通目录）**：`C:\Users\zpw\AppData\Local\Programs\LanClipTrayTestB`
- 复制后核对：两边各 **361 个文件**，相对路径 + SHA-256 全集 `Compare-Object` 差异 **0**；A/B 的 exe SHA 相同。
- 标签核对：`icacls A\LanClip.exe` → `Mandatory Label\Low Mandatory Level:(I)(NW)`；`icacls B\LanClip.exe` **无 Mandatory Label 行**（无显式/继承 Low → 按 Medium 运行）。
- 测试数据/端口：A=`--data-dir "...\phase1\A-data" --port 18765`；B=`--data-dir "C:\Users\zpw\AppData\Local\LanClipTrayAB\B-data" --port 18766`；均空白、未配对真实手机、未复制用户 data。端口启动前空闲（已核对）。

## 3. A/B 结果表（阶段 1 步骤 4–5）

| 轮次 | 版本 / exe SHA-256 | exe 标签 | 启动者 → 应用 → 任务栏 RID | 新 PID | 图标（任务栏/隐藏区） | 隐藏后恢复 | 结论 |
|---|---|---|---|---|---|---|---|
| **A** | 0.1.2 / `49623F4C…5F623` | **Low** `(I)(NW)`，继承自 myApps | 当前普通终端 **Medium 8192** → A **Low 4096** → 任务栏 **Medium 8192** | 8656 | **无**：溢出区 7 项无 LanClip；`NotifyIconSettings` 中 LanClip 相关仅 2 条旧 PowerShell 探针（`LanClipMediumProbe`、`LanClipTrayProbe`），无 LanClip.exe 条目 | 未测（无托盘可恢复） | Low 进程加不上 Medium 任务栏图标；**失败** |
| **B** | 0.1.2 / `49623F4C…5F623` | **无标签**（= Medium） | 当前普通终端 **Medium 8192** → B **Medium 8192** → 任务栏 **Medium 8192** | 5672 | **有**：打开 `^` 后 UIA 观察到 `LanClip · 局域网剪贴板`（在 NVIDIA/命令面板等 7 项之前）；任务栏无同名窗口按钮误判 | **成功**：关闭选择框 →「最小化到托盘」→ 窗口隐藏、进程存活、18766/api/ping 正常；再次启动同 exe + 同 data/port → 日志 `activation request received` / `showing main window`，窗口恢复 | Medium 进程可正常注册托盘图标；**成功** |

### A 详情（Low）

- 启动：`--data-dir C:\Users\zpw\Desktop\myApps\lanclip\.tmp\phase1\A-data --port 18765`（普通 `Process.Start`，无 runas）。
- 进程：pid **8656**，integrity **4096 Low**；`ParentProcessId` 为当前 pwsh（Medium）。
- 日志（`A-data\logs\app.log`）：`tray capability check: taskbarElevatedAboveCurrent=True`；`tray icon registered after main window was shown`（**注**：这里只说明创建了控件，系统实际未接受；阶段 2 修正日志语义）；随后弹出误导性的「让托盘图标显示出来」启动提示；点「暂不（继续使用）」后进入主窗口。
- 图标检查：UIA 打开 `^` 溢出区列出 7 项（NVIDIA、Windows 命令面板、PowerToys Awake、网易邮箱大师、Snipaste、PowerToys、蓝牙设备），无 LanClip；`NotifyIconSettings` 无 LanClip.exe 条目（仅旧 PowerShell 探针）。→ **没有托盘图标**。
- 关闭：发 `WM_SYSCOMMAND SC_CLOSE`（模拟点 X，`CloseReason=UserClosing`）→ 弹出关闭选择框（当前文案仍含「以管理员身份重启 / 最小化到任务栏 / 退出程序 / 取消」）；UIA/helper 点「退出程序」→ `LanClip exit` / `process exit`，进程结束。**未测** A 的「最小化到任务栏」。
- 结论：Low exe → Low 进程 → 任务栏无法接受 `Shell_NotifyIcon`；与 Medium 原始 Win32 探针 `NIM_ADD` 返回 False、UIA 无图标的历史观察一致。

### B 详情（Medium）

- 启动：`--data-dir C:\Users\zpw\AppData\Local\LanClipTrayAB\B-data --port 18766`（普通 `Process.Start`，无 runas）。
- 进程：pid **5672**，integrity **8192 Medium**；日志 `tray capability check: taskbarElevatedAboveCurrent=False`；**没有**启动提示，直接主窗口；`tray icon registered after main window was shown`。
- 图标：UIA 打开 `^` 溢出区，第一项即 `LanClip · 局域网剪贴板`（`overflow=[ LanClip · 局域网剪贴板 | NVIDIA 设置 | ... ]`）。→ **托盘图标出现**。
- 关闭/恢复：`SC_CLOSE` → 关闭选择框（「要让 LanClip 继续在后台同步剪贴板吗？」；按钮「最小化到托盘 / 退出程序 / 取消」）；UIA 调用「最小化到托盘」→ 日志 `close prompt: user chose minimize to tray`、`window hidden to tray`；隐藏后 helper 可见窗口列表为空，pid 5672 存活，`http://127.0.0.1:18766/api/ping` 返回 0.1.2；再次启动同 exe + 同 data/port → 新进程 14664 退出，日志 `activation request received...`、`showing main window on request from a second launch`，窗口恢复可见。
- 退出：再次 `SC_CLOSE` → 关闭选择框 → UIA 调用「退出程序」→ `close prompt: user chose exit` → `LanClip exit` → `process exit`（0.11s 内），进程结束、18766 不再监听。
- **未自动验证**：托盘图标右键菜单的像素级显示与菜单项点击（UIA 曾打开溢出区确认图标存在；后续溢出区开关时机不稳定导致未重开菜单；helper 的 WM_MSG 点击对 B 的 Medium 对话框无效，改用 UIA `InvokePattern` 成功）。需要用户/接手者手动确认菜单；`菜单/视觉` 标为**待验证**，但不影响「Low 失败 / Medium 成功」的根因判定。
- B 用 LocalAppData 临时目录，**不是**最终安装路径；没有改自启动/快捷方式；B 测试数据与目录保留供复核（阶段 4 清理或迁移后处理）。

## 4. 结论与对计划的判定

- 合法结论：**A 为 Low 且失败，B 为 Medium 且成功**（且同一份构建、同一哈希、同一 Medium 启动者，仅路径/继承标签不同）。根因是 **Low 标签继承到 exe → Low 进程无法在 Medium 任务栏注册**；不是 Explorer 管理员、不是 UAC、不是 `NotifyIcon` 创建时机、不是 `.NET` 框架本身。
- 仍未证明「标签是唯一原因」（路径同时变化，但 7zFM 复制到 `.tmp` 从 Medium 变 Low 的历史观察、以及 `Shell_NotifyIcon` 在 Low/Medium 的差异，支持标签是直接原因；阶段 1 的 A/B 已满足计划中「A Low 失败 + B Medium 成功 → 复测一次，可将普通目录部署作为已验证解决方案」的判定条件。复测将留到阶段 3 正式暂存部署后一次做）。
- 部署方向（阶段 3，尚未执行）：把 Windows 产物发布到用户普通目录（建议 `%LOCALAPPDATA%\Programs\LanClip`），默认数据放 `%LOCALAPPDATA%\LanClip\data`；不改 myApps/myApps ACL；保留 `--data-dir`、便携模式、`-SkipWindowsBuild`、Android 发布；迁移需先备份、校验、演练回滚，且未经授权不结束生产进程/不迁真实数据。
- 阶段 2 代码修订（尚未执行）：`TraySupport` 改原始 RID + 区间解码 + 查询状态；单测覆盖 4096/8192/8448/12288/查询失败/相等；移除「管理员重启」和误导文案/入口；把「创建 NotifyIcon」「系统确认注册」「用户可见可交互」分开记录；无法确认时保留可恢复的任务栏入口。

## 5. 边界与未验证

- 未改 myApps/ACL/完整性标签；未删除/迁移用户 `dist\LanClip-win-x64\data`（14 clips、2 devices 不变）；未配对真实手机；未复制敏感内容。
- 测试使用的 `.tmp\phase1\A`（Low 树）、`C:\Users\zpw\AppData\Local\LanClipTrayAB`、`C:\Users\zpw\AppData\Local\Programs\LanClipTrayTestB` 是本阶段自建，已保留备查；B 退出后无残留 LanClip 进程；A 也正常退出。
- A/B 的「图标可见/菜单点击」是系统观察：图标由 UIA 溢出区确认；菜单/双击托盘的视觉与点击需人工确认（待验证）。
- 真实用户的生产实例在本阶段开始时未运行；如果用户在本阶段重新启动旧 `dist` 实例，它是 Low/无托盘，应等阶段 3 部署到 LocalAppData 后验证。
- 本文件与脚本修正、HANDOFF 勘误一起作为 **阶段 1** 提交并推送；下一阶段从本结果继续。
