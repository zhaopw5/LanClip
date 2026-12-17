# LanClip 更新记录

## 0.1.1（Windows 托盘/单实例修复）

针对反馈「双击 exe 提示 LanClip 已经在运行，但系统托盘找不到图标」：

### 根因

- 托盘图标在窗口 `Show()` 之前创建，Windows 11 不注册（同环境 `Show()` 后创建才出现）。
- 当前 Windows 任务栏（`Shell_TrayWnd` 所属 `explorer.exe`）以管理员/高完整性权限运行，而普通权限的 .NET 程序被系统以中完整性启动；Windows 不显示低权限程序的托盘图标。
- 旧实例已经 `Hide()` 且 `ShowInTaskbar=false`，同时没有托盘图标；再次启动只显示死路提示，不唤起已有窗口。

### 修复

- 窗口显示后延迟 350ms 注册 `NotifyIcon`；监听 `TaskbarCreated`，Explorer 重启后自动重建托盘图标并重新绑定菜单。
- 单实例改为「首个实例提前检查 + 命名事件唤醒」：再次启动不弹提示，直接唤起已有主窗口并尝试置于前台；第二个进程退出。
- 托盘不可用（检测到任务栏权限更高，或创建失败）时：
  - 关闭窗口直接退出，不再留下没有图标的隐藏进程；
  - `--minimized`（含开机自启）启动时显示主窗口，不隐藏；
  - 状态栏提示，并在「连接设置」提供「以管理员身份重启」按钮（UAC），提权后托盘图标可用；
  - 设置页新增「退出 LanClip」。
- `scripts\build-windows.ps1` 更新时保留 `dist\LanClip-win-x64\data` 用户数据；只替换程序文件。
- 版本号 Windows 0.1.1（Android 仍 0.1.0，协议 v1 不变）。

### 验证

- 探针：`NotifyIcon` 在窗口显示前创建不出现在托盘；`Show()` 后创建正常（同一环境）。
- 0.1.1：`--minimized` 隐藏启动 → 第二次启动成功把窗口显示出来；第二次启动退出码 0。
- `TaskbarCreated` 模拟消息 → 日志出现 `taskbar recreated (Explorer restarted); re-registering tray icon` 与 `tray icon re-registered after taskbar recreation`，进程保持正常。
- 管理员任务栏 + 普通权限应用：`--no-elevate`/降级场景下 `--minimized` 启动显示主窗口（不产生隐藏进程）；普通关闭走退出。
- 更新发布后数据保留：12 条历史、`nextSeq=13`、设置与 `seq.txt` 完好。
- 未在本次自动化环境验证：点击「以管理员身份重启」后的 UAC 交互与提权实例的实际托盘显示（自动化启动被 UAC/SmartScreen 阻止）；需要你在桌面点一次 UAC 或手动「以管理员身份运行」确认。

## 0.1.0（首个版本）

- Windows 桌面端（WinForms + Kestrel，剪贴板文字/图片双向、扫码/配对码、历史、设置、托盘、日志、zh/en）+ Android 客户端（扫码/手动配对、长轮询、文字/图片发送与复制、敏感标记、日志、zh/en）。
- 独立 QA 报告见 `tests/qa_report.md`：P0/P1=0，8 项 P2 全部关闭。
