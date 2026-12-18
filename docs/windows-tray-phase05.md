# Phase 05：远程复审问题修复（0.1.4 源码 / 隔离验证）

> 后续修订：Phase 05-R（2026-12-18）修复了本阶段遗留的托盘 HWND 失效、安装器空目录删除、回滚 marker 解析问题，见 [`windows-tray-phase05r.md`](windows-tray-phase05r.md)。本文件保留阶段 05 原始交付记录；其中“已确认注册/隐藏窗口”的验证局限已在 05-R 复现并修正。

> 对应远程复审意见：P1-01、P1-02、P2-01、P2-02、P3-01 及三项附加检查。
> **本轮未安装、未部署、未更新真实用户数据或正式实例**；全部验证使用 `%LOCALAPPDATA%\LanClipTrayAB\` 下的隔离测试目录、隔离端口与模拟数据。已安装的生产版仍是 **0.1.3**（`C:\Users\zpw\AppData\Local\Programs\LanClip\LanClip.exe`），真实数据（`%LOCALAPPDATA%\LanClip\data`、`dist\LanClip-win-x64\data`）未被读写/修改。0.1.4 仅构建了隔离验证产物与 Android APK，等待复审后再决定是否部署。

## 1. P1-01：build 回滚时禁止删除仍含用户数据的目录

`scripts/build-windows.ps1`：

- 回滚先尝试把新树里的 `data` 移回旧备份（保留原有正常回滚路径）；若移动失败，**不会**再递归删除新树。
- 新树仍含 `data` 时：
  - 优先把整棵新树改名为 `<outFull>.rollback-preserved-<stamp>-<guid>`，恢复旧程序到原路径（旧数据不在旧树里），并报告：
    `NEW TREE (including user data) preserved at: ...`、`USER DATA LOCATION: ...\data`、`RECOVERY: ...`（先备份该 data；再把它移入 `outFull\data` 或 `--data-dir` 启动）。
  - 若改名也失败：原地保留新树不删；旧程序留在 `.lanclip-previous-*` 备份；同样报告数据位置和恢复步骤。
- 只有确认新树**不含 `data`** 时，才删除新的程序目录并恢复旧树（B4 覆盖正常回滚）。
- 新增测试专用故障注入（正常使用绝不设置）：`LANCLIP_TEST_FAIL_AFTER_DATA_MOVE=1`、`LANCLIP_TEST_FAIL_MOVE_DATA_BACK=1`。

故障注入测试（`tests/windows/test-build-safety.ps1`，隔离输出目录）**23/23**：
- B0 基线构建；B1 无关哨兵目录被拒且字节不变；B2 只有假 `LanClip.exe` 的目录仍不被确认、哨兵不变；
- B3 确认属于 LanClip 的构建被替换，`data` 迁移保留；B4 数据移入新树后失败 → 正常回滚，数据与旧树都恢复；
- **B5 数据移回失败**：新树保存在 `portable5.rollback-preserved-*`，`data\history.json` 的哨兵 JSON 与 `media\sentinel.bin` 都在、旧程序恢复在原路径、输出含 `USER DATA LOCATION`/`RECOVERY`/`rollback-preserved-`，无 `.lanclip-previous-*` 残留。

## 2. P1-02：OutputDir 归属验证

`scripts/build-windows.ps1` 在构建前检查已有 `-OutputDir`：

- 空目录允许；非空目录必须是**确认的 LanClip 构建产物**：含 `LanClip.exe`、`LanClip.dll`、`LanClip.deps.json`、`LanClip.runtimeconfig.json`，且至少有 `README.md` / `CHANGELOG.md` / `allow-firewall.ps1` 之一；含 `lanclip-installed.flag` 的安装副本始终拒绝。
- 不满足即抛错，**发生在 staging/构建/改名之前**，不触碰任何文件。
- B1（`unrelated\keep-me.txt` + `notes\important.txt`）与 B2（假 `LanClip.exe` + `keep-me.txt`）均被拒绝，哨兵逐文件 SHA-256 不变，无 `LanClip.exe` 新文件或 `.lanclip-*` 残留。

## 3. P2-01：自定义 DataDir 与安装版默认路径统一

采用「安装器记录 + AppPaths 解析」方案，而不是限制自定义目录：

- 安装器写 `lanclip-installed.flag`（format=2）：
  ```
  format=2
  installed-at=<stamp>
  source=<SourceDir>
  data-dir=<resolved DataDir>
  ```
- `windows/Core/AppPaths.cs`：新增 `ResolveInstalledDataDir(markerPath, fallback)`；安装版优先读取 marker 的 `data-dir=`（只接受绝对路径，`Path.GetFullPath` 规范化），旧 marker、缺行、空值、相对路径或读取失败一律回退到 `%LOCALAPPDATA%\LanClip\data`。显式 `--data-dir` 仍最优先。
- 双击、快捷方式（都指向同一个安装 exe）、`HKCU\...\Run` 自启（`"<exe>" --minimized`）都不带 `--data-dir`，因此全部走 marker 记录的同一 DataDir。
- 安装器未显式传 `-DataDir` 时：如果目标安装目录已有 marker 的 `data-dir=`，沿用该路径（升级/回滚保持一致），否则用默认 `%LOCALAPPDATA%\LanClip\data`。
- 安装器 `-Rollback` 只动程序文件；报告的数据路径也按上述规则解析。数据迁移仍先校验备份/暂存，目标非空拒绝覆盖。

验证：
- `tests/windows/IntegrityRidTests` 增加 5 项 marker 解析检查（自定义绝对路径采用、旧 marker 回退、相对路径拒绝、空值拒绝、缺失 marker 回退）→ **27/27**。
- 安装测试 **T8**：隔离安装到自定义 `InstallDir`/`DataDir` 后，**不带 `--data-dir`** 启动 `LanClip.exe`；日志出现在自定义 `DataDir\logs\app.log`，记录 `dataDir=<自定义 DataDir>` 与 `port=<隔离端口>`；安装目录旁**没有**创建 `data` 文件夹。**T1** 另断言 marker 含 `data-dir=<DataDir>`。
- T6 程序回滚在自定义目录下仍通过（`-Rollback` 报告的数据路径按 marker 解析）。
- Android 无需改动（Windows 专用 marker）；根 `locale/` 新增/更新了 3 个 Windows 状态/关闭提示词条 → 286 key，Android 0.1.4 APK 已重建对齐（见 §7）。

## 4. P2-02：托盘注册的真实确认与可靠恢复

### 研究结论与实现

WinForms `NotifyIcon` 不暴露 `Shell_NotifyIcon(NIM_ADD)` 的返回值，也不公开实际 UID/GUID，无法可靠确认「系统真的登记了这个图标」；PermissionSufficient 只是必要条件。改为 **原生 `TrayIconHost`**（`windows/UI/TrayIconHost.cs`）：

- `Shell_NotifyIconW(NIM_ADD, ...)` 的布尔返回值 + `GetLastError` 记录；
- `NIM_ADD` 返回 true 后调用 **`Shell_NotifyIconGetRect`**（`NOTIFYICONIDENTIFIER`：主窗体 `hWnd`、`uID=1`、`guidItem=Empty`）：`S_OK (0x00000000)` + 返回矩形才记为 `Confirmed`；
- 状态：`NotAttempted / Confirmed / Unconfirmed / Failed / Removed`，日志分别记录：
  - `tray icon registered: NIM_ADD=true; Shell_NotifyIconGetRect=0x00000000; rect=(...); systemRegistration=confirmed; userVisibility=unverified`
  - `NIM_ADD=true; Shell_NotifyIconGetRect=0x80070490; icon not confirmed by shell`（Unconfirmed）
  - `Shell_NotifyIcon(NIM_ADD) returned false; Win32=...`（Failed）
- **`Confirmed` 才允许**：`HideToTray`、关闭框「最小化到托盘」、`--minimized` 隐藏到托盘。
- `Unconfirmed` / `Failed` 时：关闭框没有「最小化到托盘」，保留「最小化到任务栏 / 退出程序 / 取消」；`--minimized` 保留可见任务栏按钮（最小化到任务栏）；`HideToTray` 自身也做防御：未确认时拒绝隐藏并调用 `ShowFromTray()`。
- 关闭框、`--minimized`、`HideToTray` 的托盘可用性判断全部改为 `_trayHost.IsConfirmed == true`，不再用对象非空或权限比较。
- 托盘左键/双击/右键菜单改由 `WndProc` 的 `TrayIconHost.CallbackMessage`（`WM_APP+0x51`）回调：左键/双击恢复窗口；右键 `SetForegroundWindow` + `ContextMenuStrip.Show`；菜单项「打开 LanClip / 同步当前剪贴板 / 查看日志 / 退出」保留。气球提示改为 `NIM_MODIFY + NIF_INFO`。
- 退出/句柄销毁调用 `NIM_DELETE`；`OnHandleDestroyed` 记录 `tray icon removed on handle destroy`。

### Explorer 重建（TaskbarCreated）策略

- 收到 `TaskbarCreated` 后把重建投递到消息循环（`BeginInvoke`）执行。
- 若之前已注册：先对旧 `(hWnd, uID)` 调 `GetRect`：
  - 仍 `S_OK` → 图标仍在（例如本次测试是模拟消息、Explorer 并未真重启），直接确认，不重复 `NIM_ADD`；
  - 失败（真实 Explorer 重启）→ 尝试 `NIM_ADD`；`NIM_ADD` true 后再用 `GetRect` 确认。
- 若重建后 `NIM_ADD` 失败、`GetRect` 未确认或抛异常：
  - 若窗口已隐藏（`!Visible || !ShowInTaskbar`）→ `ShowFromTray()` 恢复主窗口与任务栏按钮，日志记录 `taskbar was recreated and tray registration failed while the window was hidden; restoring the main window and taskbar entry`；
  - 状态栏显示 `windows.status.tray_recovered`；关闭框不再提供托盘选项；
  - 若窗口本来可见/在任务栏，则保留任务栏入口并显示提示。
- 测试专用故障注入（正常使用绝不设置）：`LANCLIP_TEST_FAIL_TRAY_ADD=1`（初始 NIM_ADD 失败）、`LANCLIP_TEST_FAIL_TRAY_READD=1`（已注册后的重建失败）、`LANCLIP_TEST_FAIL_TRAY_CONFIRM=1`（初始 NIM_ADD 成功但确认失败）、`LANCLIP_TEST_FAIL_TRAY_CONFIRM_READD=1`（重建的旧注册确认失败）。

### 验证（`tests/windows/test-tray-registration.ps1`，隔离副本/数据/端口）**40/40**

- **T1** 正常注册：日志 `Nim_ADD=true; Shell_NotifyIconGetRect=0x00000000 ... systemRegistration=confirmed`；UIA 溢出区有 `LanClip · 局域网剪贴板`；关闭框含最小化到托盘；隐藏到托盘 → 再次启动恢复 → 退出。
- **T2** Explorer 重建（隐藏时）`NIM_ADD` 失败（注入）：日志 `state=Failed ... forced by test hook` → 隐藏窗口自动恢复可见；关闭框不再有最小化到托盘（仍有任务栏/退出）；正常退出。
- **T2b** 重建时确认失败（`GetRect` 注入失败）：`state=Unconfirmed`、`getRectHr=0x80070490`、`no duplicate NIM_ADD attempted` → 隐藏窗口恢复；关闭框无托盘选项。
- **T2c** 模拟重建但图标仍存在 → `GetRect` 确认旧注册，`state=Confirmed`；窗口保持隐藏；再次启动恢复。
- **T3** 初始 `NIM_ADD` 失败：窗口/任务栏保留；关闭框只有任务栏/退出；正常退出。
- **T4** `--minimized` + 已确认 → 隐藏到托盘；二次启动恢复；退出。
- **T5** `--minimized` + Unconfirmed（`NIM_ADD=true`、`GetRect=0x80070490`）→ 保留可见任务栏窗口，不隐藏；关闭框无托盘选项。
- **T6** 原生气泡回调路径：隐藏后投递左键回调 → 窗口恢复；右键回调 → UIA 读到菜单项（打开 LanClip / 同步当前剪贴板 / 查看日志 / 退出），点击「退出」→ 进程退出。

**仍待验证 / 未做**：
- 真实鼠标点击托盘图标与右键菜单的**物理**交互；本轮通过 UIA 确认溢出区图标存在，并用 `PostMessage` 验证应用侧回调/菜单逻辑，未用真实鼠标点系统托盘。
- **真实 Explorer 重启**（需用户同意；本轮只模拟 `TaskbarCreated`）。真实重启后「旧 GetRect 失败 → NIM_ADD」分支未被真机走通；`NIM_ADD` 失败/确认失败分支已用故障注入覆盖。
- 安装版 0.1.4 未部署；以上为隔离副本验证。
- Android 真机未验证（无手机/摄像头）。

## 5. P3-01：测试断言与反向测试

- `tests/windows/test-install-migration.ps1` 第 71 行（原`(Test-Path ...) -and (...)`未整体加括号）改为 `((Test-Path ...) -and (...))`；扫描全部测试脚本，所有含 `-and`/`-or` 的 `Assert` 条件均整体加括号；`Assert([bool]$Condition)` 仍做布尔强制。
- 新增 **T0 负向控制**：
  - 两棵相同树 `Test-ManifestMatches` 为真；故意篡改 `history.json` 一个字节后为假（证明 SHA-256 比较能抓出哈希错误）；
  - 故意调用 `Assert '...' $false`，确认它使失败计数 +1 并被检测（输出中那行 `FAIL T0 negative control...` 是**预期失败**，计数已恢复，不计入最终失败数）。
- 新增 **T9** 故障注入：安装器在数据移入目标后失败 → 迁移数据被隔离保存为 `data.failed-*`、旧程序恢复、新程序副本 `LanClip.failed-install-*` 保留、旧数据与已验证备份不变；输出报告保留路径。
- 新增 B5 作为 build 回滚的反向故障注入；空脚本/负向控制确保测试不是恒真。

## 6. 附加审计

1. **安装器回滚的数据删除风险**：
   - 数据提交失败时不再 `Remove-Item $dataFull`/`$dataStage`；改为把已迁移数据改名保存为 `data.failed-*`、暂存副本保存为 `.data.staging-failed-*`（或原地保留并报告），旧安装树与备份不动；新程序树改为改名保存为 `LanClip.failed-install-*`，不再递归删除安装目录。
   - 异常发生在应用提交阶段（数据暂存已存在）时，外层 catch 标记保留并警告，`finally` 跳过数据暂存清理。
   - 仍保留的递归删除仅：`Remove-VerifiedTemp` 删除本轮 app staging；数据 staging 仅在**没有失败且未被保留**时清理（成功路径它已被 move 走）；`$dataFull` 仅在确认 0 个文件时删除空目录；`Invoke-Rollback` 从不删除，只改名到 `.failed-*`。T9 验证数据保留与旧程序恢复。
   - build 脚本对应见 §1 B5。
2. **自定义目录的父子重叠**：安装器在创建任何目录前检查以下两两不得相同/父/子（`Test-IsSameOrInside`）：`SourceDir↔InstallDir`、`SourceDir↔DataDir`、`InstallDir↔DataDir`、`InstallDir↔LegacyDataDir`、`DataDir↔LegacyDataDir`、`BackupRoot↔{SourceDir,InstallDir,DataDir,LegacyDataDir}`。唯一允许的嵌套是便携布局的 `SourceDir\data` 恰为 `LegacyDataDir`（且仅此精确关系）；其他 `SourceDir↔LegacyDataDir` 重叠拒绝。T7a–T7e 分别测试 InstallDir⊂DataDir、DataDir⊂InstallDir、InstallDir⊂SourceDir、DataDir⊂LegacyDataDir、BackupRoot⊂DataDir；均被拒且没有创建目录/改动哨兵。安装时 `DataDir` 不再允许位于 `InstallDir` 内。
3. **用户级长期记忆**：`C:\Users\zpw\.dsh\AGENTS.md` 已实际保存 §8「通用排障与验证习惯（跨项目，2026-12-17 增补）」（8 条，76–87 行；文件 10,676 B，2026-12-17 21:39:44 写入），本轮已再次回读确认；原有 §1–§7 未覆盖、未重复。作用域：本机本用户 DSH 的所有会话/项目；不同步到远程 Agent 或其他机器。项目级约定在 `lanclip/AGENTS.md`，仅本项目。

## 7. 版本 / 构建 / 验证汇总（0.1.4）

- Windows 源码 **0.1.4**（`0.1.4.0`）；Android **0.1.4 / versionCode 5**；协议 v1。
- Android：`assembleDebug + testDebugUnitTest`，**38/38**；APK **7,217,628 字节**、SHA-256 `2FA693C8B03E2E065AE0487C190D1FFB2471532B571530C9A51F975581F4FCAC`；assets `zh.json`/`en.json` 各 **286 key**；**未真机验证**。
- 本轮隔离验证计数（复跑后为准）：
  | 套件 | 命令 | 结果 |
  |---|---|---|
  | RID + marker 单测 | `dotnet run --project tests\windows\IntegrityRidTests.csproj -c Release` | 27/27 |
  | build 安全/故障注入 | `powershell -File tests\windows\test-build-safety.ps1`（构建隔离目录） | 23/23 (B0–B5) |
  | 安装/迁移/路径/回滚 | `powershell -File tests\windows\test-install-migration.ps1 -SourceDir <隔离 artifact>` | 50/50（T0–T9；另有 1 条预期 FAIL 负向控制行，不计入失败） |
  | 原生托盘注册/恢复 | `pwsh -File tests\windows\test-tray-registration.ps1 -SourceDir <隔离 artifact>` | 40/40 (T1–T6) |
- 隔离验证构建：`C:\Users\zpw\AppData\Local\LanClipTrayAB\phase05\artifact\LanClip.exe`（0.1.4.0，SHA-256 `A0EE0F741464B3D066A77EEE78BC817B8E191B6589B0604D28F1061AE2408D6E`）；**未安装、未替换生产 exe/数据**。所有测试工作目录在该隔离根下；真实 `%LOCALAPPDATA%\LanClip\data`、`Programs\LanClip`、`dist\LanClip-win-x64\data` 未被操作。
- **复审后部署步骤（待授权/待做）**：`deploy.ps1` 重建 Windows/复制 APK（会保留 `dist\...\data`，但本轮未运行）→ `scripts\install-windows.ps1`（已有 data，**不要**加 `-MigrateData`；marker 会更新为 `data-dir=<当前 DataDir>`；数据不动）→ 复验真实托盘；回滚用 `-Rollback` 或旧备份。**本轮不执行**。
- 测试故障钩子均为环境变量、仅测试脚本设置，不影响正常启动；生产代码不读取除这些环境变量以外的测试开关。
