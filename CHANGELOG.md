# LanClip 更新记录

## 0.1.2（扫码竖屏去红线 / 托盘与关闭提示 / UI 卡顿 / 语言去重收尾）

### Android：扫码界面

- 新增 `PortraitCaptureActivity extends CaptureActivity`：`initializeContent()` 里对 `getViewFinder().setLaserVisibility(false)`，去掉 viewfinder 中间的红色激光横线（默认 `#ffcc0000`）。
- 清单把该 Activity 固定为 `screenOrientation="portrait"`；`PairActivity` 通过 `ScanOptions.setCaptureActivity(PortraitCaptureActivity.class)` 使用它（仍 `setOrientationLocked(true)`、只扫 QR、保留提示/取景框/遮罩）。
- 版本 Android 0.1.2 / versionCode 3；38/38 JVM 单测通过；APK 7,225,039 B，SHA-256 `A5ECD84BB627F0994F715A03EAD036618CBB3BF85B81EABEF316743348CCCB88`；assets 仅 `zh.json`/`en.json`（各 293 key，与根 `locale/` 逐字节一致）；合并清单确认 portrait；**未真机验证取景/扫码**。

### Windows：托盘、关闭与卡顿

- **卡顿根因**：`RefreshConnectionUi()` 每 2 秒在 UI 线程同步 `NetworkInterface.GetAllNetworkInterfaces()`；本机 61 个网络接口，单次 200–400ms，Wi-Fi Direct/热点切换触发 `NetworkAddressChanged` 时还可能连发 → UI 线程周期性假死（点不动、X 点不动）。
  - 修复：网络枚举移到 `Task.Run`，完成后 `BeginInvoke` 回 UI；≥1 秒节流；地址下拉选择不再同步枚举；状态/二维码/提示条避免重复赋值；网络 tooltip 缓存；新增 `UI timer stalled for Nms`、`network address enumeration took Nms off the UI thread`、`form closing requested`、`close prompt` 日志。
  - 实测（独立实例）：8 秒 74 次 `WM_NULL` 探测 **max 1ms / 0 次 >200ms / 0 次 timeout**；真实 `SC_CLOSE` 测试关闭提示：取消 → 窗口恢复；退出 → 干净退出；最小化到任务栏 → 进程保持、服务继续。
- **托盘图标仍然没有的根本原因**：这台机器的任务栏 Explorer 是管理员/高完整性，LanClip 以普通权限启动，Windows 直接拒绝普通权限程序的托盘图标（`NotifyIconSettings` 无 LanClip 条目）。普通权限下无法绕过；需要管理员权限。
  - 启动时若检测到权限不匹配，弹「让托盘图标显示出来」：**以管理员身份重启**（UAC → 是；与任务栏同级后托盘图标可用，通常在 `^` 隐藏区）/ **暂不（继续使用）**。
  - 点 X 不再静默：托盘可用时「最小化到托盘 / 退出程序 / 取消」；不可用时「以管理员身份重启 / 最小化到任务栏 / 退出程序 / 取消」。取消/Esc 返回窗口；大按钮纵向排列、支持 Enter/Esc。
  - 若 UAC 被取消/失败：弹提示「没有获得管理员权限，LanClip 已退出」，不会无声消失。
- 保留 0.1.1 的延迟注册托盘（窗口显示后 350ms）、`TaskbarCreated` 重建、单实例事件唤起、停服最多等 1 秒并强制退出。
- 版本 Windows 0.1.2（`0.1.2.0`）；`dist\LanClip-win-x64\data` 保留（12 条历史、1 台已配对设备、settings/seq）；**提权后的真实托盘显示与 UAC 交互仍需你在桌面点一次确认**（自动化无法点 UAC）。

## 0.1.1（Windows 托盘/单实例 + Android 语言列表去重）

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
- 修复关闭窗口时可能卡死/留下僵尸进程：Kestrel 停服等待改为最多 1 秒，随后显式结束消息循环并强制退出进程，释放单实例锁。实测 `WM_CLOSE → main window closed → LanClip exit → process exit`，进程约 0.3 秒内退出（旧行为曾卡在停服等待并占着互斥体，导致再次双击无反应）。
- 版本号 Windows 0.1.1；协议 v1 不变。

### 验证

- 探针：`NotifyIcon` 在窗口显示前创建不出现在托盘；`Show()` 后创建正常（同一环境）。
- 0.1.1：`--minimized` 隐藏启动 → 第二次启动成功把窗口显示出来；第二次启动退出码 0。
- `TaskbarCreated` 模拟消息 → 日志出现 `taskbar recreated (Explorer restarted); re-registering tray icon` 与 `tray icon re-registered after taskbar recreation`，进程保持正常。
- 管理员任务栏 + 普通权限应用：`--no-elevate`/降级场景下 `--minimized` 启动显示主窗口（不产生隐藏进程）；普通关闭走退出。
- 关闭退出回归：同权限助手发送 `WM_CLOSE` 后，日志依次出现 `main window closed`、`LanClip exit`、`process exit`，进程约 0.3 秒内退出，不再占用 `Local\LanClip_…` 互斥体。
- 更新发布后数据保留：12 条历史、`nextSeq=13`、设置与 `seq.txt` 完好。
- 未在本次自动化环境验证：点击「以管理员身份重启」后的 UAC 交互与提权实例的实际托盘显示（自动化启动被 UAC/SmartScreen 阻止）；需要你在桌面点一次 UAC 或手动「以管理员身份运行」确认。

### Android 0.1.1：语言选择器出现多个「简体中文」

- **根因**：`LocaleCatalog.languageName()` 对没有 `_language_name` 的词典回退使用 zh 的「简体中文」；语言选择器又列出 assets 中发现的每个 `*.json`。只要安装包里有额外 JSON（旧构建残留/依赖文件/测试词典），每个都会显示成一条「简体中文」。当前仓库 `locale/` 与 APK `assets/` 均只有 `zh.json`、`en.json`，所以你手机上装的很可能是之前某次构建的旧包。
- **修复**：语言选择器只列显式声明 `_language_name` 的词典，缺失名称的 JSON 隐藏并在日志记明原因；显示名相同（trim/忽略大小写）只保留一个；未知 code 直接显示 code，不再借用 zh 名称。打开语言选择器时记 `language picker opened; languages=[...]`，启动日志改为 `languages=[zh=简体中文, en=English]` 方便「看日志」核对。
- **版本/构建**：Android `versionName 0.1.1` / `versionCode 2`，debug 签名同前，可直接覆盖安装；新 APK 7,216,752 B，SHA-256 `5DCC3F7788A7D460F3F8EC25F57EFEE5FF122A3B05E3884A6071EE4A60A3EBF7`；JVM 单测 **38/38** 通过（8 类，新增 2 处断言/用例）；APK `assets/` 仅 `zh.json`、`en.json`（各 279 key，与根 `locale/` 逐字节一致）。
- **验证边界**：无真机，覆盖安装后的界面仍需你实际点开确认；若仍重复请发截图与 `app.log` 中的 `languages=` / `language picker opened` 行。

## 0.1.0（首个版本）

- Windows 桌面端（WinForms + Kestrel，剪贴板文字/图片双向、扫码/配对码、历史、设置、托盘、日志、zh/en）+ Android 客户端（扫码/手动配对、长轮询、文字/图片发送与复制、敏感标记、日志、zh/en）。
- 独立 QA 报告见 `tests/qa_report.md`：P0/P1=0，8 项 P2 全部关闭。
