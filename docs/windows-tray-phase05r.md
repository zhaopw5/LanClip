# Phase 05-R：远程复审修复（0.1.4 源码，未部署、未安装）

> 后续修订：Phase 05-R2（2026-12-19）按第二轮复审进一步修复安装器/回滚（`Directory.Delete` 非交互删除、安装目录枚举失败、当前+备份 marker 核对、回滚后重解析）并逐周期强化托盘 HWND 测试，见 [`windows-tray-phase05r2.md`](windows-tray-phase05r2.md)。本文件保留 05-R 原始记录；托盘实现未在 05-R2 改动。

> 对应远程复审（对 `d1bb61e` 后 main 的复审）对阶段 05 的三项修复：P1-01 托盘 HWND 失效、P1-02 安装器空目录删除、P2-01 回滚路径解析。**本轮没有安装/部署，没有读写正式数据，没有修改 `dist/` 或生产实例；没有提升版本号（源码仍 0.1.4），没有生成可交付的 EXE/APK。** 全部验证使用隔离产物、隔离数据、模拟文件与空闲端口。
>
> 阶段 06-R（仅设计修订）为另一个独立提交；本文件只记录 05-R 代码与测试。

## 1. P1-01：托盘绑定 MainForm.Handle 的 HWND 失效风险（已复现并修复）

### 1.1 修复前复现（未改代码的 0.1.4 隔离构建，`phase05\artifact`）

用隔离副本、隔离 `--data-dir`、空闲端口；外部探针记录每次隐藏/恢复后的 main HWND、tray 绑定 HWND（当时就是 MainForm.Handle）、`IsWindow` 与外部 `Shell_NotifyIconGetRect`。原始日志：`.tmp/phase05r/pre-hwnd.log`（测试临时文件，不提交）。

| 观察点 | 结果 |
|---|---|
| 初始 | main HWND `0x41870`，`IsWindow=True`，`GetRect(main,uID=1)=S_OK rect=(1479,1020,1519,1080)` |
| hide#1 后 | main `0x41870 → 0x51870`；**旧 main `IsWindow=False`**；新 main 存在但未绑定 |
| 外部 GetRect | 旧 main（=当时托盘绑定 HWND）仍返回 `S_OK`（**陈旧注册**）；新 main 返回 `0x80004005` |
| 10 次隐藏/恢复 | **10/10 次 main HWND 都变了**（`0x41870 → 0x51870 → 0x61870 → … → 0x181870`）；每次隐藏后旧 main `IsWindow=False` |
| 隐藏时 TaskbarCreated | 日志内部用旧 main 句柄得到 `existing registration still confirmed ... S_OK rect=(1479,1020,1519,1080)`，因而“无需 NIM_ADD”；该句柄已 `IsWindow=False`，真实 Shell 回调不可能送达 |
| `--minimized` 启动 → 恢复 | 隐藏时 main `0x11189E`（GetRect S_OK）；二次启动恢复后 main `0x12189E`，原句柄不再有效 |

结论：`HideToTray` 的 `ShowInTaskbar=false` 让 WinForms 每次隐藏/恢复都重建 MainForm 句柄；`TrayIconHost` 的 `readonly _hwnd` 仍是旧句柄。`Shell_NotifyIconGetRect` 对旧句柄还可能返回 S_OK（陈旧图标注册），所以旧测试“内部 GetRect 成功”不能证明 Shell 回调链路正常；必须绑定独立稳定窗口，并做真实的隐藏后注册/交互验证。

### 1.2 修复方案

- 新增 `TrayMessageWindow`（`windows/UI/TrayIconHost.cs` 内）：一个**独立、隐藏的顶层 WinForms 消息窗口**（标题 `LanClip Tray Host`，`WS_EX_TOOLWINDOW`，不显示、不在任务栏/Alt+Tab）；`TrayIconHost` 构造时创建并取得其 HWND，`Shell_NotifyIcon`、回调消息、`TaskbarCreated` 全部绑定此窗口。
- 它不随 `ShowInTaskbar=false`、隐藏/恢复或 MainForm 句柄重建而改变；`MainForm` 的 `OnHandleCreated`/`OnHandleDestroyed` 记录 main 句柄变化，但不再销毁/重建托盘宿主。
- `TrayIconHost` 现在发出 `LeftClicked` / `ContextMenuRequested` / `TaskbarRecreated` 事件；`MainForm` 订阅：左键→`ShowFromTray`、右键→`ShowTrayMenu`、重建→`RecreateTrayIcon`。`MainForm.WndProc` 不再处理托盘回调与 TaskbarCreated（它们由专用消息窗口处理）。
- `TaskbarCreated` 由 `TrayMessageWindow.WndProc` 接收（顶层窗口可收到广播）；`EnsureMessageWindow` 在注册前检查句柄存活，异常失效时重建并重新绑定（含 best-effort 清理旧注册）。
- 日志新增：`tray message window created/ready/disposed`、`tray message window received TaskbarCreated`、`main window handle created/destroyed`、`trayHwnd=... trayHwndAlive=... mainHwnd=...`。`NIM_ADD` 失败/确认失败/恢复逻辑保持原 Phase 05 行为（仅 `Confirmed` 才允许隐藏/最小化到托盘；失败/未确认时恢复窗口或保留任务栏入口）。
- 退出时在 `OnFormClosed`（`TrayIconHost.Dispose`）执行 `NIM_DELETE` 并释放消息窗口；`OnHandleDestroyed` 仅移除剪贴板监听。

### 1.3 修复后验证

**`tests/windows/test-tray-hwnd.ps1`（新，隔离副本）—— 11/11：**

- 初始：专用消息窗口存在、独立于 main HWND、`IsWindow=True`、外部 `GetRect(trayHwnd)=S_OK`。
- **10 次隐藏/恢复**：main HWND 仍 10/10 次变化（证明风险真实存在）；**tray-bound HWND 始终不变（0 次变化）**；每次隐藏后旧 main `IsWindow=False`，tray HWND `IsWindow=True`；外部 `GetRect(trayHwnd)=S_OK`（隐藏时与恢复后都成功）。
- 隐藏时 TaskbarCreated：专用窗口收到；日志 `state=Confirmed`；窗口保持隐藏；tray HWND 不变。
- `--minimized` 启动 → 恢复：tray HWND 不变，隐藏与恢复后 `GetRect=S_OK`。

**`tests/windows/test-tray-registration.ps1`（更新）—— 41/41：**

- T1 正常确认 + UIA 溢出区图标 + 关闭/隐藏/恢复/退出。T2/T2b/T2c 重建失败、未确认、成功；T3 初始失败；T4/T5 `--minimized` 确认/未确认；均适配专用窗口并通过。
- **T6 真实 Shell 交互（隐藏后）**：
  - 隐藏后打开系统溢出区，找到真实托盘图标（`LanClip · 局域网剪贴板`），用 UIA `InvokePattern` 激活 → **真实 Shell 回调**送达专用消息窗口 → 主窗口恢复（`HasVisibleMain` 变 true）。这不是向应用窗口直发回调消息。
  - 再次隐藏，用**真实鼠标右键**点击 UIA 给出的图标实际屏幕矩形 → 系统托盘菜单弹出（UIA 读到 打开 LanClip / 同步当前剪贴板 / 查看日志 / 退出）→ 点击「退出」→ 进程退出。
  - 旧 `PostTrayCallback` 仅作测试辅助保留，不再作为 T6 依据。
- 修复前主窗口句柄变化 10/10、旧句柄失效的复现数据见 §1.1；修复后不再影响托盘。

**未验证/限制**：**真实 Explorer 重启**未执行（只模拟 TaskbarCreated 广播到顶层窗口；真实重启后的 NIM_ADD 分支仍未真机走通，失败/未确认分支由故障注入覆盖）；真实鼠标左键点击未做（左键用 UIA Invoke 激活真实图标，右键用真实鼠标点击；两者都走真实 Shell 图标/回调链路）；0.1.4 未部署，正式版仍是 0.1.3 旧界面。

## 2. P1-02：安装器空目录删除安全

`scripts/install-windows.ps1`：

- **预检**：目标 `DataDir` 存在时用 `Get-ChildItem -LiteralPath $dataFull -Force -ErrorAction Stop` 统计**任何条目**（文件、子目录、隐藏项）；>0 即拒绝覆盖；读取失败直接抛错，不再用 `-ErrorAction SilentlyContinue` 把失败当空目录。
- **提交阶段**：不再 `Remove-Item -Recurse`。先 `Get-Item` 确认是目录；枚举失败 → 抛错并保留；有任何条目（含空子目录）→ 抛错并保留；只有**真正空目录**才调用**非递归** `Remove-Item -Force`；若并发写入使目录不再为空，非递归删除失败 → 抛错并保留现场，进入既有隔离回滚（数据/暂存/安装树保留并报告，不递归删除）。
- 测试专用环境变量（正常使用不设置）：`LANCLIP_TEST_FAIL_DATA_ENUM=1`（注入枚举失败）、`LANCLIP_TEST_RACE_DATA_WRITE=1`（在空目录检查后、删除前写入 `concurrent-write.txt`）。

**T11（`test-install-migration.ps1`）全部通过：**
- T11a 真正空目标目录 → 允许并成功迁移。
- T11b 只有空子目录的目标 → 拒绝，空子目录保留，无安装产物。
- T11c 提交阶段枚举失败（注入）→ 拒绝；目标目录保留且为空；无安装残留；旧数据完整。
- T11d 并发写入（注入，删除时目录非空）→ 拒绝；`concurrent-write.txt` 保留；旧数据/安装无半成品；输出含 `preserving it at`。
- T3（非空文件目标）仍拒绝；T9（迁移后故障回滚）仍保留数据；构建 B5 仍通过。

## 3. P2-01：回滚路径解析 + marker PS5.1/PS7 一致性

- 新增共享解析器 `scripts/installed-marker.ps1`（**同时兼容 Windows PowerShell 5.1 与 PowerShell 7**，不使用 PS7 专有语法或 .NET Core 才有的 `Path.IsPathFullyQualified`）；`install-windows.ps1` dot-source 使用。
- 规则（安装器与 `AppPaths` 一致）：marker 不存在 → Missing（回退默认）；旧 marker 无 `data-dir` → Legacy（回退默认）；`format=2` 或含 `data-dir` → 必须是绝对、非盘符根的合法路径；格式错误/缺少 data-dir/相对/空值/冲突/不支持的 format/读取失败/目录冒充文件 → **抛错，不静默回退**。
- **执行顺序修正**：`Read-InstalledMarker` 现在在 `-Rollback` 分支之前执行；`-Rollback` 无 `-DataDir` 时报告 marker 记录的真实数据目录（缺省回退 `%LOCALAPPDATA%\LanClip\data`），并注明来源（marker/legacy/missing）。若显式传了不同的 `-DataDir`，回滚给出 warning 说明回滚不使用它、实际启动目录以 marker 为准；不移动/删除数据。
- 升级/首次安装未传 `-DataDir` 时读取 marker 的自定义 data 目录；若显式传 `-DataDir` 仍优先（marker 会按新值重写，见既有语义）。
- `windows/Core/AppPaths.cs`：marker 解析与 PS 规则对齐；`format=2` 缺少 data-dir/错误行/非法条目/冲突/不支持的格式/目录冒充/读取失败 → 回退默认**并且**设置 `AppPaths.InstalledDataDirError`；`Program.Main` 在 `Logs.Init` 后把该错误以 `WARN` 写入 `app.log`（不再静默吞掉）。旧 marker/缺失 marker 不视为错误。
- `tests/windows/IntegrityRidTests` 的 marker 单测扩为 **38 项全部通过**（含错误属性；有效/旧/缺失/相对/空/缺 data-dir/格式错误/冲突/不支持格式/盘符根/目录冒充/带空格引号/无 format 的 data-dir）。

**PS 5.1 vs 7 一致性**：`tests/windows/test-marker-parser.ps1` + `marker-probe.ps1`（新）在 **Windows PowerShell 5.1.26100.10248** 与 **PowerShell 7.6.11** 下逐 fixture 调用同一解析器，比较退出码与输出：**17/17 通过**。覆盖有效 f2、引号、legacy、missing、无 format 的 data-dir、注释/未知 key；以及 malformed、缺 data-dir、相对、空、冲突、format=3、盘符根、marker 为目录、**marker 被独占锁定时读取失败**——后 8 类两个运行时均返回 `ERROR`（退出码 3），没有回退成功。 

**`test-install-migration.ps1` 新增/相关：**
- **T10**：首次用自定义 `DataDir` 安装 → 不带 `--data-dir` 启动（断言 marker 指向该自定义目录后才启动，防止误写真实默认目录）→ 升级（v2，**不传 `-DataDir`**，输出 `Using data directory recorded in installed marker: <custom>`）→ 不带 `--data-dir` 启动 → 回滚（**不传 `-DataDir`**，输出 `Data directory was not changed: <custom>` + marker 来源）→ 不带 `--data-dir` 启动；三次实际启动的日志 `main window loaded` 均显示自定义 DataDir；升级/回滚后 marker 仍指向自定义目录；未在安装目录旁创建 `data`。
- **T12**：malformed marker 时升级与回滚均被拒绝（输出 `Malformed installed marker`），未移动备份/未写安装或数据目录、marker 哈希不变。
- 既有 T1–T9 仍通过；T10–T12 使安装套件共 **74/74**。

## 4. 全部验证结果（05-R，隔离）

| 套件 | 命令 | 结果 |
|---|---|---|
| C# 构建 | `dotnet build windows\LanClip.Windows.csproj -c Release -v minimal` | 0 warnings / 0 errors |
| RID + marker 单测 | `dotnet run --project tests\windows\IntegrityRidTests.csproj -c Release` | **38/38** |
| marker PS5.1/PS7 | `powershell -File tests\windows\test-marker-parser.ps1` | **17/17** |
| build 安全/故障注入 | `powershell -File tests\windows\test-build-safety.ps1` | **23/23** |
| 安装/迁移/路径/回滚 | `powershell -File tests\windows\test-install-migration.ps1 -SourceDir <隔离 artifact>` | **74/74**（T0–T12） |
| 托盘 HWND 稳定性 | `pwsh -File tests\windows\test-tray-hwnd.ps1 -SourceDir <隔离 artifact>` | **11/11** |
| 原生托盘注册/真实交互 | `pwsh -File tests\windows\test-tray-registration.ps1 -SourceDir <隔离 artifact>` | **41/41**（T1–T6） |

隔离验证构建（**仅测试用，不是交付 EXE，不要作为新界面展示**）：`C:\Users\zpw\AppData\Local\LanClipTrayAB\phase05r\artifact\LanClip.exe`（源码 0.1.4 + 05-R 修复）；全部测试数据位于 `%LOCALAPPDATA%\LanClipTrayAB\...` 并在成功后清理；未安装、未替换生产 0.1.3、未写真实数据。Android 未改动（05-R 无 Android 代码变化）。

## 5. 说明 / 未验证

- **真实 Explorer 重启**仍未执行（需用户同意）；本轮验证的是模拟 `TaskbarCreated` 广播到独立消息窗口（与真实广播的接收路径一致），以及真实 Shell 图标左键/右键交互。真实重启后“旧注册失效 → NIM_ADD”分支仍未真机走通；失败/未确认分支由故障注入覆盖。
- 真实鼠标左键未用；左键激活用 UIA `InvokePattern` 操作真实托盘图标，右键用真实鼠标 `mouse_event` 点击图标实际屏幕矩形；两者均走系统托盘/Shell 回调链路（非应用窗口直发）。
- malformed marker 下**应用启动**的 `InstalledDataDirError` 日志没有做端到端启动验证（为避免错误 fallback 写入真实默认数据目录）；由 C# 单测覆盖错误属性/解析语义，且 `Program.Main` 明确记录 WARN；安装器侧 malformed marker 已由 T12/PS 双运行时测试。
- 源码仍 **0.1.4**；未重新构建可发布 EXE/APK，未更新 Android APK，未部署；正式环境仍是旧界面 0.1.3（及隔离的 0.1.4 旧界面构建）。阶段 06-R 的设计修订另见后续提交，不改变本阶段结论。
