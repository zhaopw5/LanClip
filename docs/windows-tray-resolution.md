# Windows 托盘问题：最终结果与交付（0.1.3，2026-12-17 22:00）

> 阶段 4 验收/交付记录。阶段 1 的 A/B 原始结果见 [`windows-tray-ab-results.md`](windows-tray-ab-results.md)；旧解释的勘误见 [`HANDOFF.md`](../HANDOFF.md) 开头。**托盘根因已确认并通过普通权限安装解决，不再需要管理员/UAC，也没有修改 myApps 的 ACL。**
>
> **Phase 05（2026-12-18，0.1.4 源码/隔离构建，未部署）**：远程复审的回滚安全、OutputDir 归属、自定义 DataDir 一致、原生托盘注册确认/恢复与测试修复见 [`windows-tray-phase05.md`](windows-tray-phase05.md)。本页 §2 的已安装 0.1.3 状态仍是生产现状；0.1.4 未安装。

## 1. 根因（已由 A/B 验证）

- Windows 完整性 RID：**4096 = Low，8192 = Medium，12288 = High**（此前 HANDOFF 把 4096/8192 各高估一档，错误归因于管理员，已撤回）。
- `C:\Users\zpw\Desktop\myApps` 带显式 **Low** 强制标签（`S:AI(ML;OICI;NW;;;LW)`，icacls 也确认）；`lanclip`、`dist`、`LanClip-win-x64`、`LanClip.exe` 继承 Low。
- Low 可执行文件启动后进程是 **Low (4096)**；任务栏 `Shell_TrayWnd` 的 owner（explorer 10636）是 **Medium (8192)**。Low 进程向 Medium 任务栏 `Shell_NotifyIcon(NIM_ADD)` 被系统拒绝（原始 Win32 探针返回 False）。
- `standUp` 之所以有托盘：它的 exe 在 `standUp` 目录继承 **Medium** 标签，进程 Medium；不是因为它获得了管理员权限。Explorer/当前普通终端也都是 Medium。
- A/B（同一构建、同 SHA-256、同一 Medium 启动者，仅位置/标签不同）：**A（Low 树）无图标、失败；B（LocalAppData 无 Low 标签）进程 Medium、UIA 溢出区出现 `LanClip · 局域网剪贴板`，最小化/恢复/退出成功**。详见阶段 1 文档。

## 2. 最终安装与实际路径

- **安装后的程序（日常使用这个）**：`C:\Users\zpw\AppData\Local\Programs\LanClip\LanClip.exe`
  - Windows **0.1.3**（`FileVersion 0.1.3.0`），Medium (8192) 普通进程，无 UAC。
  - 安装目录由 `scripts\install-windows.ps1` 创建；含 `lanclip-installed.flag` 标记；与 `dist\LanClip-win-x64\LanClip.exe` 同一 SHA-256：`6B9D2073259AE6B23D8BF329AA43A592EDDF5976151B13E1AEF1706F2FC20226`。
  - 安装器校验了 362 个文件（含 marker）；`icacls` **无** Mandatory Label 行（无 Low 标签 → Medium）。
- **实际数据（已从旧便携数据迁移，普通用户目录）**：`C:\Users\zpw\AppData\Local\LanClip\data`
  - 迁移时：20 条历史、`nextSeq=21`、4 个媒体文件、2 台已配对设备、`settings.json`（language=zh, port=8765, serverName=ZPW, autoStart=false, selectedHost=192.168.137.1 在运行后写入）、`seq.txt=21`、11 个文件（含 logs）。
  - 安装后启动日志：`history: loaded 20 clips, nextSeq=21`；`version=0.1.3`；`LAN service listening on port 8765`；`tray integrity at startup: status=Ok; self=Medium (0x2000, 8192); taskbar=Medium (0x2000, 8192); taskbarPid=10636; belowTaskbar=false`；`tray icon object created ... system registration unconfirmed; user visibility unverified`。
  - 运行后的差异只有 `logs\app.log`、`logs\clipboard.log`、`logs\server.log` 和 `settings.json`（新增 selectedHost）；`history.json`、`media\*`、`devices.json`、`seq.txt` 与旧数据一致。
- **旧便携数据（原样保留，未删除/未修改）**：`C:\Users\zpw\Desktop\myApps\lanclip\dist\LanClip-win-x64\data`
  - 迁移后仍是 20 条历史、2 台设备、11 个文件；**不要删除**，作为数据回滚；在迁移时点与已迁移数据除 logs/settings 外一致。
- **数据备份（迁移前校验副本）**：`C:\Users\zpw\AppData\Local\LanClip\backups\data-20261217-215745-c6c185`（11 个文件，与旧便携数据逐文件 SHA-256 相同）。
- **旧 0.1.2 便携程序归档（回滚用）**：`C:\Users\zpw\AppData\Local\LanClip\backups\portable-app-0.1.2-20261217-215531`（361 个文件，FileVersion 0.1.2.0，不含 data）。
- **`dist` 里现在的 0.1.3 便携构建**：仍位于 `dist\LanClip-win-x64`，处于 Low 树 → **便携/旧路径运行时仍是 Low、没有托盘**，仅作为构建产物/回滚对照；日常请用 §2 的安装路径。`dist\LanClip-android.apk` 也已更新为 0.1.3。
- **当前运行实例**：安装版 `C:\Users\zpw\AppData\Local\Programs\LanClip\LanClip.exe`，2026-12-17 21:59 启动（PID 14032，Medium，服务 8765）；数据在 `%LOCALAPPDATA%\LanClip\data`。若进程被关闭，重新双击安装路径的 exe 即可。
- **未改**：myApps 及子目录的 ACL/完整性标签、旧自动启动项（Run 键本无 LanClip；安装器也未新增）、真实 Explorer 进程。测试实例/临时目录（`LanClipTrayAB`、`LanClipTrayTestB`、项目 `.tmp`、`migtest`）已清理。

## 3. 行为变化（阶段 2）

- 移除了 `0.1.2` 的「以管理员身份重启」启动提示、关闭框里的管理员入口、设置页提权按钮和全部误导文案；`Program.TryRelaunchElevated` / `RestartElevatedRequested` 已删除。**默认普通权限运行**。
- 关闭 X（UserClosing）现在弹选择框：
  - 权限足够（`PermissionSufficient`）：**最小化到任务栏（默认）** / 最小化到托盘 / 退出程序 / 取消；
  - 权限不足或未知：最小化到任务栏（默认）/ 退出程序 / 取消；
  - 不再静默关闭或静默躲托盘；`--minimized`（含自启）启动时保留任务栏按钮（最小化到任务栏），不隐藏到未确认的托盘。
- 日志分层：`tray icon object created ... system registration unconfirmed; user visibility unverified`；不再写「registered」；启动/重建记录 `tray integrity ... self/taskbar RID`；`tray initialization finished ...`。Toggle/最小化/退出均有 `close prompt:` 记录。`UI timer stalled` 诊断保留。
- `--minimized`、重复启动唤醒、关闭提示、TaskbarCreated 重建、退出释放端口、0.1.3 的 `UI timer`/异步网络枚举修复均保留。

## 4. 验证记录

| 项目 | 结果 |
|---|---|
| 完整性解码单测 `tests/windows/IntegrityRidTests` | **22/22** 通过（4096 Low、8192 Medium、8448 按区间 Medium、12288 High、未知/查询失败、双方相等） |
| 安装/迁移模拟测试 `tests/windows/test-install-migration.ps1` | **26/26** 通过（T1 干净安装+迁移；T2 重复迁移拒绝且不改目标；T3 非空目标保留哨兵；T4 锁定文件拒绝且不半安装；T5 写入失败路径；T6 程序回滚） |
| A/B 对照 | `A` Low 树：进程 4096，UIA 溢出区无 LanClip；`B` LocalAppData：进程 8192，UIA 溢出区有 `LanClip · 局域网剪贴板`；同构建/哈希（Phase 1） |
| 安装版 0.1.3 启动 | 普通 `Process.Start`，无 UAC、无启动弹窗；进程 Medium 8192；端口 8765；`api/ping` 0.1.3；加载 20 clips；UIA 溢出区确认托盘图标 |
| 托盘重建（模拟 Explorer 重启） | 向安装版主窗口发送 `RegisterWindowMessage("TaskbarCreated")` → 日志 `taskbar recreated ...` → `tray icon object created ... unconfirmed`；进程保持，随后关闭/最小化/恢复仍正常。**真实 Explorer 重启未执行**（需用户同意） |
| 关闭/隐藏恢复/退出（安装版） | SC_CLOSE → 关闭框（最小化到任务栏/最小化到托盘/退出/取消）；UIA 点击最小化到托盘 → 窗口隐藏、进程存活；再次启动安装 exe → `activation request received`/`showing main window`，窗口恢复；再 SC_CLOSE → 退出程序 → `process exit`、8765 停止监听 |
| Low 降级路径（阶段 2 的 A 副本） | 无启动弹窗；状态栏提示完整性不足；关闭框只有最小化到任务栏/退出/取消；`--minimized` 保留任务栏按钮；均正常退出 |
| 迁移数据核对 | 旧数据/备份/目标逐文件 SHA-256：备份与旧数据一致；目标除 logs/settings 外与旧数据一致；历史 20、媒体 4、设备 2、seq 21 |
| 常规构建 | Windows Release `dotnet build` 0 errors；`deploy.ps1` 成功；Android `assembleDebug + testDebugUnitTest` 通过 **38/38**；Windows `0.1.3.0`；Android `0.1.3 / versionCode 4` |
| Android APK | 7,217,544 字节；SHA-256 `A2D4F5919D3EF65AB7F5CA0F0C295BB28752A79AF54319A5D78891C19F066FA0`；assets `zh.json` 20,041 B / `en.json` 19,948 B，各 **285 key**，与根 `locale/` 逐字节一致 |

**待验证 / 未做**：
- 托盘图标像素级外观、右键菜单项点击：UIA 已确认图标存在（溢出区按钮名 `LanClip · 局域网剪贴板`），但未自动点开右键菜单；需要用户目视/点一次确认。
- 真实 Explorer 重启：仅模拟 `TaskbarCreated`；真实重启需先征得用户同意。
- Android 扫码竖屏/去红线、语言选择器去重的真机效果：本机无手机/摄像头，仍未验证。
- 开机自启：未新增/修改 Run 键；安装版 `default data` 由 marker 决定为 `%LOCALAPPDATA%\LanClip\data`；自启尚未实测。旧 0.1.2 Run 键不存在（检查时为空）。
- 安装版的 `--minimized` 菜单行为、非默认 `--data-dir` 高优先级：逻辑保留，安装版未逐一实测（便携副本已测）。
- 无 UAC/管理员验证需求；不要把管理员重启作为解决方案。

## 5. 复验 / 更新 / 回滚

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip
# 构建产物（先 staging、成功后才替换 dist；保留 dist 的便携 data）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
# 或部署产物（Windows + 复制 APK/README；不安装到 LocalAppData）
powershell -NoProfile -ExecutionPolicy Bypass -File .\deploy.ps1

# 安装到 LocalAppData；首次带数据迁移（目标 data 非空会拒绝）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-windows.ps1 -MigrateData
# 覆盖升级已安装程序（不迁移、不动数据）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-windows.ps1

# 回滚程序文件（取最近 LanClip.rollback-*；数据不动）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-windows.ps1 -Rollback

# 单测
dotnet run --project .\tests\windows\IntegrityRidTests.csproj -c Release
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\windows\test-install-migration.ps1 -SourceDir .\dist\LanClip-win-x64
```

- **数据回滚**：旧 `dist\LanClip-win-x64\data` 未动，备份 `backups\data-20261217-215745-c6c185` 已验证；停止安装版后，可用旧 0.1.2 归档 exe（`backups\portable-app-0.1.2-...`）配旧数据启动，或以 `--data-dir` 指向备份/旧数据。不要直接覆盖非空目标；恢复前先备份现有 data。
- **程序回滚局限**：`-Rollback` 只回退程序文件，最近一次安装的备份是 `LanClip.rollback-*`；数据目录保持 `%LOCALAPPDATA%\LanClip\data`。首次安装无 previous backup，回滚到 0.1.2 请用上述归档 + 旧便携数据。
- **不要**修改 myApps 的 Low 标签/ACL，不要用管理员权限作为默认方案，不要删除旧数据/备份；每次更新请把完整 exe/APK 路径与 `present` 文件卡给用户。

## 6. 提交轨迹

- `8dd1a2f` 阶段 1：A/B 对照、诊断脚本修复、HANDOFF 勘误
- `75a5415` 阶段 2：原始 RID/查询状态、单测、移除管理员入口、关闭框/日志/`--minimized` 调整
- `0be2ab8` 阶段 3：build staging、install/migrate/rollback 脚本、AppPaths 安装目录数据规则、版本 0.1.3（并重建 Android 0.1.3）
- 本文件与 README/CHANGELOG/HANDOFF/Android README/QA 更新为阶段 4 提交（见最终交付消息）。
