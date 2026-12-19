# Phase 05-R2：第二轮复审修复（安装器与回滚；0.1.4 源码，未部署）

> 后续修订：Phase 05-R3（2026-12-19）把安装目录归属预检改为**直接子项检查**（无 `-File`/`-Recurse`，含空目录与隐藏项），并新增 T16 负向测试；见 [`windows-tray-phase05r3.md`](windows-tray-phase05r3.md)。本文件保留 05-R2 原始记录。

> 对应远程复审（对 `f289ca0` 的复审）。**范围控制**：只改安装器与测试，不改变已通过审查的托盘实现（`windows/UI/TrayIconHost.cs`、`TrayMessageWindow` 未动），不改应用源码、不改版本号（仍 0.1.4）、不生成/发布安装包、不安装/部署、不碰真实数据；正式生产仍是 0.1.3 旧界面。06-R2 仅设计修订，为另一个独立提交。
>
> 基线：`f289ca0`（Phase 06-R）→ 本提交（05-R2）。隔离验证构建沿用阶段 05-R 的 `%LOCALAPPDATA%\LanClipTrayAB\phase05r\artifact\LanClip.exe`（0.1.4 + 05-R；旧界面，仅测试用，不是交付 EXE）。

## 1. 空目录删除：`Directory.Delete(path, false)` + 非交互/并发写入测试

### 1.1 修改

`scripts/install-windows.ps1` 提交数据前的空目标目录删除：

- 原：`Remove-Item -LiteralPath $dataFull -Force -ErrorAction Stop`（不带 `-Recurse` 仍可能触发删除子项确认/交互，在非交互主机上不可靠）。
- 现：`[System.IO.Directory]::Delete($dataFull, $false)`，放在 try/catch 中。`false` = 非递归：目录内出现任何文件/子目录（包括检查之后并发写入的）时**立即抛 IOException**，无提示、无递归删除；catch 保留现场并抛错，进入原隔离回滚（数据/暂存/安装树保留并报告）。
- 预检仍用 `Get-ChildItem -Force -ErrorAction Stop` 检查全部条目（文件/目录/隐藏）；纯空目录才进入提交删除。

### 1.2 新增测试（`tests/windows/test-install-migration.ps1`）

- **T11d**（已有，保留）：并发写入注入 `LANCLIP_TEST_RACE_DATA_WRITE=1`（空目录检查后、删除前写入 `concurrent-write.txt`）→ 拒绝；sentinel 保留；无安装残留；输出 `preserving it at`。
- **T11e（新，非交互 + 并发写入）**：新 helper `Run-InstallerNonInteractive` 用 `powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File ...`，**stdin 立即关闭**、stdout/stderr 异步读取、**45 秒上限**（超时仅终止本测试子进程并记 `TimedOut`）。同一并发写入钩子下：
  - `TimedOut=False`、退出码非 0、耗时 < 45s（**没有删除确认提示、没有挂起**）；
  - `concurrent-write.txt` 与目标目录保留；
  - 未创建安装目录/未递归删除。
- T11a 真空中目录成功；T11b 仅空子目录拒绝并保留；T11c 枚举失败拒绝并保留（仍通过）。

## 2. 安装目录归属检查：移除 `SilentlyContinue`

`scripts/install-windows.ps1` 预检（原第 198 行）：

- 原：`Get-ChildItem -LiteralPath $installFull -Recurse -File -Force -ErrorAction SilentlyContinue` → 读失败会被当成 0 文件，从而把非 LanClip 目录误判为空/可替换目录。
- 现：`-ErrorAction Stop`；并且测试钩子 `LANCLIP_TEST_FAIL_INSTALL_ENUM=1` 在枚举前抛出 `injected failure enumerating install directory (test hook)`，确定性地模拟读失败。失败直接抛出，预检不通过，不进入 staging/移动/备份。
- **T13（新，非交互）**：`case13\Programs\ForeignFolder` 中放哨兵 `keep.txt`（无 marker）；非交互 + 关闭 stdin 运行，注入枚举失败 → 退出非 0 且输出含注入错误、**未超时**；`keep.txt` SHA-256 不变、目录内无 `LanClip.exe`、父目录无 `ForeignFolder.*` staging/failed 产物。

## 3. 回滚数据目录：同时核对当前 marker 与备份 marker，回滚后重新解析

### 3.1 原问题

上一版回滚在移动前只解析**当前**安装的 marker；备份版本（回滚后真正启动的版本）的 marker 未核对。若 V1 记录目录 A、V2 显式 `-DataDir B`，不带 `-DataDir` 回滚后实际启动 V1 会使用 A，但旧报告会写 B。也不应未经说明地把活动数据目录从 B 换成 A。

### 3.2 新逻辑（`scripts/install-windows.ps1`）

1. **回滚前**（任何移动之前）：
   - 先解析当前安装 marker（`Read-InstalledMarker`，坏 marker 直接抛错，T12 回归通过）。
   - `Get-RollbackBackup` 定位最新 `LanClip.rollback-*` 备份（枚举用 `-ErrorAction Stop`；备份缺失报错）。
   - **解析备份版本的 marker**；备份 marker 损坏/不可读 → 抛错、不移动任何文件。**备份 marker 缺失或当前安装存在但当前 marker 缺失时拒绝回滚**（无法验证回滚后/回滚前的实际数据目录，不能猜默认目录）。
   - 计算 `BeforeDataDir`（当前版本实际目录；当前安装不存在时为 none）和 `AfterDataDir`（**备份版本**实际目录：marker `Ok` 用 `data-dir`；`Legacy` 用默认 `%LOCALAPPDATA%\LanClip\data`）。
   - 输出 `Rollback preflight: current version data directory = <before>; backup version data directory = <after>`。
   - 若 `before != after`：在移动**前**明确打印（`Data directory CHANGED by rollback ...`）：`Active before rollback` / `Active after rollback`，并声明只回滚程序文件，**不移动/复制/删除/覆盖任何数据**；若恢复版本的数据目录当前不存在，另行 warning（回滚后的 app 可能新建该目录；原目录数据不动）。不是静默切换。
   - 显式 `-DataDir` 仍不用于回滚；若与 `AfterDataDir` 不同给出 warning（按回滚后实际目录比较，而非当前目录）。
2. **移动**：只将当前安装目录移到 `LanClip.failed-*`、将备份程序目录移回安装目录（原逻辑；不改数据目录）。
3. **回滚后**：重新 `Read-InstalledMarker -InstallDirectory $InstallDir`；按恢复的 marker 重新求实际目录，并**断言等于回滚前用备份 marker 计算的 AfterDataDir**。不一致或恢复后缺少 marker → 抛 `Rollback verification failed`（不谎报成功；数据目录未动）。输出：
   - 若目录未变：`Data directory was not changed: <dir>`（保留旧口径，T10 同目录场景仍断言该行）；
   - 若目录变化：`Data directory CHANGED by rollback (explicit disclosure; no data moved/copied/deleted/overwritten):` + before/after；
   - `Data directory after rollback (verified by re-reading restored marker): <actual>`；
   - `Data directory source: restored backup marker ...`、`Pre-rollback marker: ...`；
   - `Data directories were not modified or overwritten: current-version data stays at <before>; restored-version data stays at <after>.`
4. **禁止覆盖数据**：回滚函数只移动程序目录；不触碰任何数据目录（测试 T14 比较 A/B 全文件清单与哈希）。

### 3.3 新增测试

- **T14（V1 用 A、V2 显式用 B、不传 `-DataDir` 回滚）**：
  - 预置 A（synthetic data + `v1-sentinel.txt`）与 B（synthetic data + `v2-sentinel.txt`）；V1 安装 `-DataDir A`；V2 安装 `-DataDir B`（显式切换）；确认 V1/V2 安装过程均不改动 A/B。
  - 回滚不传 `-DataDir`：退出 0；输出同时含 preflight `current ... B`、`backup ... A`；明确披露 `Data directory CHANGED by rollback`、`Active before rollback: B`、`Active after rollback: A`；回滚后重读 marker 的报告为 A，**且不出现** `Data directory was not changed`；恢复的 V1 marker 指向 A、V2 标记文件消失。
  - A、B 两目录的完整文件清单/哈希在回滚前后**逐字节一致**（无移动/覆盖/删除）。
  - 实际启动回滚后的安装 exe（**不带 `--data-dir`**；启动前先断言 marker 指向隔离 A，防误写真实默认目录）：日志 `main window loaded` 的 `dataDir` 为 **A**；安装目录旁未创建 `data`。
- **T15（备份 marker 损坏）**：V1/V2 安装后把回滚备份中的 marker 改成 malformed；回滚被拒绝（`Malformed installed marker`），**未移动任何东西**：当前安装/当前 marker 哈希不变、备份仍含 exe 且坏 marker 哈希不变、无 `LanClip.failed-*`。
- **T12（当前 marker 损坏）**仍拒绝；**T10（V1/V2 同目录 A）**仍通过，输出 `Data directory was not changed: A` + restored marker 验证；**T6**（带 `-DataDir` 回滚）仍通过。

## 4. 托盘 HWND 测试：每一次隐藏/恢复都确认状态

`tests/windows/test-tray-hwnd.ps1`：

- 原第 92 行 `[void](Wait-Until { ...恢复... })` 丢弃结果；现 `$restored = Wait-Until ...` 并逐次断言。
- **每个 hide 周期（i=1..10）**单独断言：`hidden=True`、主窗口 HWND 非 0 且 `IsWindowVisible=False`；tray HWND 与初始相同且 `IsWindow=True`；外部 `Shell_NotifyIconGetRect(tray,uID=1)=S_OK`；日志仍为 `systemRegistration=confirmed` 且无 `tray registration failed`/`tray icon is not confirmed`/`restoring the main window`。
- **每个 restore 周期（i=1..10）**单独断言：`restored=True`、主窗口非 0 且 `IsWindowVisible=True`；tray HWND 相同且存活；外部 `GetRect=S_OK`；日志无失败/恢复状态。
- 汇总断言：`10/10 hide cycles fully verified`、`10/10 restore cycles fully verified`；tray HWND 未变（0/10 变化）；`bad=0`。
- 结果：**33/33 通过**（原 11 项中的每周期汇总改为逐次断言 + 2 项 10/10 汇总；其余 hidden TaskbarCreated、`--minimized` 场景保持）。托盘实现代码未改。

## 5. 验证结果（05-R2，隔离）

| 套件 | 结果 |
|---|---|
| `tests/windows/test-install-migration.ps1 -SourceDir <phase05r artifact>`（PS5.1） | **91/91**（T0–T15） |
| `tests/windows/test-tray-hwnd.ps1 -SourceDir <phase05r artifact>`（pwsh7） | **33/33** |
| `tests/windows/IntegrityRidTests`（回归，未改） | 38/38 |
| `tests/windows/test-marker-parser.ps1`（PS5.1/PS7 回归，未改） | 17/17 |
| `tests/windows/test-build-safety.ps1`（回归，未改） | 23/23 |
| `tests/windows/test-tray-registration.ps1`（回归，未改；托盘代码未动） | 41/41 |

测试覆盖：非交互（`-NonInteractive` + stdin 关闭 + 45s 上限）与并发写入；真空中目录成功、空子目录/枚举失败/并发写入/安装目录枚举失败保留；V1 A → V2 B → 回滚不传 DataDir 的显式切换、报告=实际启动、A/B 数据不动；malformed 当前/备份 marker 均在移动前拒绝；原有安装/迁移/回滚/构建安全用例回归。

**范围/未验证**：未改变托盘实现/模块架构/应用源码；未升版本（仍 0.1.4），未生成任何安装包或新 EXE/APK，未安装/部署，未读写正式数据（生产仍 0.1.3 旧界面，真实 history 未动）。真实 Explorer 重启仍未验证（同 05-R）。安装目录读失败/空目录删除由确定性的测试钩子模拟；未修改 ACL/权限。备份 marker 缺失/当前安装 marker 缺失时选择拒绝回滚（不猜默认）；legacy 备份 marker（无 data-dir）按默认目录处理并明确披露（未单独加 fixture；同一解析器已有 PS5.1/7 测试）。
