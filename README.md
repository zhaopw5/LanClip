# LanClip · 局域网剪贴板

**手机上复制，电脑上粘贴；电脑上复制，手机上粘贴。**  
文字和图片只在你的 Windows 电脑与 Android 手机之间通过局域网直连传输——没有账号、没有云端、没有埋点，也不经过任何第三方服务器。

LanClip 是一个 Windows 桌面端 + Android 客户端的个人局域网协同工具，第一版聚焦「共享剪贴板」：文字和图片双向同步、配对码/二维码、历史记录、语言切换与可排查的本地日志。

![LanClip Windows 主界面](docs/screenshots/windows-main.png)

> 说明：Android 端已构建出可安装的 APK 并通过 JVM 单测/静态审计，但本次开发环境没有连接手机或模拟器，**真机上的界面、相机扫码与系统剪贴板交互尚未实测**；Windows 端已做界面、API、真实剪贴板往返和发布版冒烟测试。详见文末「验证范围与已知限制」。

> 交接文档（2026-12-17）：[`HANDOFF.md`](HANDOFF.md) — 记录尚未解决的 Windows 托盘问题、已做的完整性实验、当前状态与下一步建议。

## 0. 0.1.2 更新：扫码竖屏去红线 / 托盘与关闭提示 / 界面卡顿

> 详细更新记录见 [`CHANGELOG.md`](CHANGELOG.md)。0.1.1 的托盘注册、单实例唤起、语言列表修复保留；本节是最新修复。

### 1) 扫描框：竖屏 + 去掉中间红色横线

- zxing 默认 `CaptureActivity` 在清单里被声明为 `sensorLandscape`，且 `ViewfinderView` 默认会画一条滚动的**红色激光线**（颜色 `#ffcc0000`）。
- 新增 [`PortraitCaptureActivity`](android/app/src/main/java/com/lanclip/app/PortraitCaptureActivity.java)：继承 `CaptureActivity`，在 `initializeContent()` 里调用 `getViewFinder().setLaserVisibility(false)` 关闭红线；清单里该 Activity 固定 `screenOrientation="portrait"`，配对页 `ScanOptions.setCaptureActivity(PortraitCaptureActivity.class)` 使用它。扫码框、遮罩和提示仍保留，仍只扫 QR。
- **未真机验证**：本机没有手机/摄像头，只能确认编译、合并清单 portrait、`setLaserVisibility` 与自定义 Activity 进入 APK；实际竖屏取景与扫码请你安装后确认。

### 2) 托盘与关闭：不再「没有图标 + 点 X 静默消失」

- **为什么还没有托盘图标**：你这台机器的任务栏（`Shell_TrayWnd` 所属 `explorer.exe`）以管理员权限运行；Windows 会拒绝普通权限程序的托盘图标（`HKCU\Control Panel\NotifyIconSettings` 里也查不到 LanClip 条目）。这不是 `NotifyIcon` 没创建，普通权限下无法绕过。
- 现在启动时若检测到权限不匹配，会弹出**「让托盘图标显示出来」**：点「**以管理员身份重启**」→ 在 UAC 窗口点「是」；重启后 LanClip 与任务栏同级，托盘图标才会真正出现（通常在 `^` 隐藏区，可拖出来固定）。点「暂不（继续使用）」则继续普通权限运行。也可以在任意时刻用「连接设置」→「以管理员身份重启」或右键 exe「以管理员身份运行」。
- 点窗口右上角 X **不再静默**：会先弹出「关闭 LanClip」选择框：
  - 托盘可用时：**最小化到托盘**（默认，继续同步并显示托盘气泡）/ **退出程序** / **取消**；
  - 托盘不可用时（管理员任务栏 + 未提权）：**以管理员身份重启**（默认，UAC）/ **最小化到任务栏**（程序继续同步，任务栏按钮可恢复）/ **退出程序** / **取消**；
  - 点「取消」或 Esc 会回到窗口；关闭对话框不会再像以前那样直接消失。右键托盘「退出」和设置页「退出 LanClip」仍是显式退出，不打扰。
- 如果 UAC 被取消或提权失败：会明确提示「没有获得管理员权限，LanClip 已退出；再次双击可普通权限使用」，不会无声无息。

### 3) 「特别卡、按钮没反应、X 也点不动」的根因与修复

- **根因**：`RefreshConnectionUi()` 每 2 秒在 UI 线程同步调用 `NetworkAddresses.GetCandidates()` → `NetworkInterface.GetAllNetworkInterfaces()`。这台机器有 **61 个网络接口**（含 Wi-Fi Direct、Hyper-V、运营商过滤驱动等），一次枚举 200–400ms，Wi-Fi/热点切换触发 `NetworkAddressChanged` 时还会连发多次 → UI 线程周期性地被占住，点击/重绘/关闭都要排队，体感就是「特别卡、点不动」。
- **修复**：网络枚举移到后台线程（`Task.Run`），完成后 `BeginInvoke` 回 UI 线程应用结果；至少间隔 1 秒节流；`AddressCombo_SelectedIndexChanged` 不再同步枚举；状态栏/二维码/提示条重复赋值做了变更判断；退出时对 Kestrel 停服最多等 1 秒后强制退出（0.1.1 已加）。
- **实测**：同权限 `WM_NULL` 响应探测 8 秒内 **74 次、最大 1ms、0 次超过 200ms、0 次超时**；同时用真实 `SC_CLOSE` 验证了关闭提示：取消 → 窗口恢复可操作；退出程序 → 日志 `close prompt: user chose exit → main window closed → LanClip exit → process exit`；`最小化到任务栏` 与启动提权提示也逐项点过。
- 新增诊断日志：`UI timer stalled for Nms`（UI 线程卡顿超过 1.5s 才写）、`network address enumeration took Nms off the UI thread`（>150ms 才写）、`form closing requested: reason=…`、`close prompt: …`。

### 版本与产物（0.1.2）

- Windows **0.1.2**（`0.1.2.0`）；Android **0.1.2 / versionCode 3**；协议 v1 不变。
- Android APK：7,225,039 字节，SHA-256 `A5ECD84BB627F0994F715A03EAD036618CBB3BF85B81EABEF316743348CCCB88`；JVM 单测 **38/38**；`assets/` 仅 `zh.json`/`en.json`（各 **293 key**，与根 `locale/` 逐字节一致）；合并清单确认 `PortraitCaptureActivity` 的 `screenOrientation=portrait`。
- **你现在该怎么做**：覆盖安装新 APK（横屏+红线问题）；Windows 端已经在运行并弹出了「让托盘图标显示出来」——直接点「**以管理员身份重启**」，在 UAC 里点「是」，托盘图标就会出现；如果暂时不想提权，点「暂不」，之后点 X 会弹出关闭选项，不再静默消失。

## 0.1 0.1.1 更新：托盘图标与「已在运行」卡死修复

**现象**：双击 exe 只弹出「LanClip 已经在运行」，任务栏/托盘里找不到图标；旧实例其实是一个隐藏窗口，没有出口。

**根因（已通过日志与探针确认）**：

> 详细更新记录见 [`CHANGELOG.md`](CHANGELOG.md)。

1. 旧版在构造函数里、窗口还没显示时就创建 `NotifyIcon`；Windows 11 没有注册这个托盘图标（同一进程里，`Show()` 之后创建的图标能正常出现，显示之前创建的不出现）。
2. Windows 11 的「隐藏的图标」溢出区默认会收起新托盘图标；而你这台机器的 `explorer.exe` / 任务栏本身以**管理员（高完整性）权限**运行，普通权限的 .NET 程序又会被系统以中完整性启动，Windows 会直接忽略低权限程序的托盘图标。当前正常显示托盘的现有应用（PowerToys、Snipaste 等）都是管理员权限运行。
3. 旧实例收起到托盘后，托盘没有图标，再次双击又不会唤起已有窗口，于是彻底失联。

**0.1.1 的修复**：

- 窗口显示后延迟 350ms 再注册托盘图标；处理 `TaskbarCreated`（Explorer 重启后自动重新注册）。
- 再次双击 exe **不再弹死路提示**，而是给已运行实例发激活信号，把它隐藏/最小化的主窗口重新显示到前台（并尝试抢占前台），第二个进程自身安静退出。
- **「连接设置」左下角新增「退出 LanClip」**，不必依赖托盘也能退出。
- 如果检测到「任务栏权限高于本程序」，设置里会显示提示和**「以管理员身份重启」**按钮（会弹 UAC）：重启后 LanClip 与任务栏同级，托盘图标即可出现。直接右键 `LanClip.exe` →「以管理员身份运行」效果相同。
- 若当前没有可用托盘图标（未提权 / 托盘创建失败），**关闭窗口会直接退出而不是躲进后台**；以 `--minimized` 启动且托盘不可用时也会把窗口显示出来，绝不留下看不见的进程。
- 更新/重新发布不再删除 `dist\LanClip-win-x64\data`（历史、图片、设备、设置、日志都会保留）。`scripts\build-windows.ps1` 已改为只替换程序文件。
- **修复关闭窗口可能卡住/留下僵尸进程**：关闭时 Kestrel 停服等待可能被手机旧长连接拖住；现在最多等 1 秒就继续清理，清理后显式结束消息循环并退出进程，不会再出现「窗口已关闭、进程还占着单实例锁，导致再双击没反应」的情况。已用同权限 `WM_CLOSE` 实测：日志 `main window closed → LanClip exit → process exit`，进程在约 0.3 秒内退出。

**你现在该怎么做**：

1. 当前交付版已被我用普通权限启动，窗口应可见；关闭再双击 exe，窗口会直接出来（不会再显示「已经在运行」卡住）。
2. 想让托盘图标出现：打开「连接设置」→ 点左下角「以管理员身份重启」→ 在 UAC 提示里点「是」；或在关闭 LanClip 后右键 `LanClip.exe` →「以管理员身份运行」。以后再次双击 exe 会唤起这个已运行窗口，不会重复弹 UAC。
3. 如果你在普通（非管理员）任务栏的 Windows 上运行，托盘图标会直接出现；关闭窗口仍会正常收起到托盘。

### Android 0.1.1：语言列表出现多个「简体中文」修复

**现象**：手机 App 右上角语言按钮 → 语言选择对话框里出现好几个「简体中文」。

**根因**：Android 的 `languageName()` 对没有 `_language_name` 的词典会回退显示 zh 的「简体中文」；而语言选择器把 assets 里发现的每个 `*.json` 都列出来。只要安装包里混入任何额外 JSON（旧构建残留/测试词典等），它们就会全部显示成「简体中文」。仓库当前 `assets/` 里只有 `zh.json`、`en.json` 两份词典，所以你手机上装的很可能是之前某次构建的旧包。

**修复（0.1.1，versionCode 2）**：

- 语言选择器只列出**显式声明了 `_language_name`** 的词典；`_language_name` 缺失/为空的 JSON 被隐藏，并在 `app.log` 记录原因，不再冒充「简体中文」。
- 显示名相同（去空白、忽略大小写）的语言只列一次；`languageName()` 对未知 code 直接返回 code，不再借用「简体中文」。
- 打开语言选择器时记录可用语言列表；启动日志改为 `languages=[zh=简体中文, en=English]`，出问题说「看日志」即可核对。
- 顺带对齐 Windows 0.1.1 的全部词典（279 key），Android 版本升到 **0.1.1 / versionCode 2**，可直接覆盖安装旧版（同包名、同 debug 签名，数据保留）。

**你现在该怎么做**：安装新版 [`dist\LanClip-android.apk`](dist/LanClip-android.apk)（覆盖安装即可），打开语言选择器应只剩「简体中文」「English」两项。若还有重复，请发一张对话框截图，并到 App「日志」里看 `language picker opened; languages=[...]` / `locale=...; languages=[...]` 那一行。

## 1. 项目与产物

| 内容 | 路径 |
|---|---|
| 项目目录（唯一源码真相） | `C:\Users\zpw\Desktop\myApps\lanclip` |
| Windows 直接运行 | [`dist\LanClip-win-x64\LanClip.exe`](dist/LanClip-win-x64/LanClip.exe)（整个 `LanClip-win-x64` 文件夹一起拷走，自包含 .NET 运行时） |
| Android 安装包 | [`dist\LanClip-android.apk`](dist/LanClip-android.apk)（debug 签名，0.1.2 / versionCode 3，约 7.2 MB） |
| Windows 默认数据与日志 | `dist\LanClip-win-x64\data\logs\`（数据放在 exe 同目录；若该目录不可写，会退到 `%LOCALAPPDATA%\LanClip\data`，设置页会显示实际路径） |
| 源码 | `windows/`（C# WinForms + 内嵌 Kestrel）、`android/`（Java 17 + Material 3）、`locale/`、`docs/`、`tests/`、`scripts/` |
| 部署 / 重新构建 | [`deploy.ps1`](deploy.ps1)、[`scripts\build-windows.ps1`](scripts/build-windows.ps1)、[`android\scripts\build-android.ps1`](android/scripts/build-android.ps1) |

Android APK SHA-256：`A5ECD84BB627F0994F715A03EAD036618CBB3BF85B81EABEF316743348CCCB88`（以 `Get-FileHash dist\LanClip-android.apk -Algorithm SHA256` 复核为准；0.1.2 / versionCode 3 版；APK 内 `zh.json`/`en.json` 与根 `locale/` 逐字节一致，各 293 key）。`F089994A…`（0.1.0）、`5DCC3F77…`（0.1.1）均为历史哈希，已被本次构建替换。

## 2. 五分钟上手

### 2.1 先把网络和防火墙弄通

1. 让手机和电脑连上**同一个** Wi-Fi，或同一热点：
   - 电脑开热点、手机连电脑热点；或
   - 手机开热点、电脑连手机热点。
2. 在电脑上运行 `dist\LanClip-win-x64\LanClip.exe`。
3. **推荐**：右键以管理员身份运行 [`scripts\allow-firewall.ps1`](scripts/allow-firewall.ps1)（或直接运行 exe 同目录下的 `allow-firewall.ps1`）。  
   它会给当前端口（默认 `8765`）添加一条入站规则，同时放行「专用」和「公用」网络配置——Windows 常把手机热点识别为「公用网络」，只允许「专用网络」时手机可能连不上。  
   如果 Windows 在首次启动时弹防火墙提示，也请勾选允许（尤其是「公用网络」那一项）。如果你在设置里改过端口，重新运行脚本并加 `-Port 新端口`。
4. 若使用的是校园网/公司 Wi-Fi/酒店 Wi-Fi，可能开启了「AP 隔离 / 客户端隔离」，设备之间互相不可见——此时请改用手机或电脑热点。

> 防火墙脚本只放行这一个 TCP 端口；LanClip 服务端自身还会拒绝公网来源 IP（见「隐私与安全」）。如果你不想放行公用网络，也可以手动只放行专用网络，然后让电脑连接手机热点后把该 Wi-Fi 的网络配置文件设为「专用网络」。

### 2.2 配对你的 Android 手机

1. 把 [`dist\LanClip-android.apk`](dist/LanClip-android.apk) 发到 Android 手机并安装（Android 8.0 及以上；安装时需允许浏览器/文件管理器「安装未知应用」）。
2. 打开电脑端 LanClip。左侧「连接手机」卡片会显示：
   - 电脑地址（自动挑出来的局域网 IP，通常电脑热点是 `192.168.137.1`；下拉框会同时显示网卡名，如 `WLAN`、`以太网`、`本地连接*`。如有多块网卡或热点没开，选手机所在网络能到达的那个地址，二维码和复制地址会同步更新）；
   - 配对二维码；
   - 6 位配对码（10 分钟内有效，配对成功后自动更换）。
3. 打开手机上的 **LanClip**：
   - 点「扫描电脑二维码」并授权相机，扫电脑屏幕上的二维码；或
   - 在「或者手动连接」里输入电脑地址（`IP:端口`，例如 `192.168.137.1:8765`）和 6 位配对码，点「连接电脑」。
4. 手机显示「已连接」后即可开始使用。电脑端会显示「已连接 1 台设备」与已配对设备。

> 扫不出来或相机权限被拒？直接用手机端的手动地址 + 6 位码。  
> 地址选哪个？在电脑端下拉框切换，选手机所在网络能到达的那个 IP；二维码会同步更新。

### 2.3 手机上复制 → 电脑上直接粘贴

1. 在手机任意应用里复制一段文字，或复制一张图片。
2. 切到 **LanClip**，点「**发送手机剪贴板**」。
3. 电脑端 LanClip 收到后**立即把内容写入 Windows 剪贴板**，此时到任意电脑应用里按 `Ctrl+V` 即可。
   - 如果手机当前剪贴板是图片，但系统没有把它作为图片交给应用（部分 App/ROM 只给缩略图或私有 URI），请用主界面的「**发送图片**」从相册选图；或使用系统分享面板把文字/图片「分享到 LanClip」。
   - 电脑端历史里会多出一条「来自 xxx」的内容；历史卡片可以点击重新写回电脑剪贴板。
4. 发送失败、剪贴板为空、内容过大等情况，手机端会在按钮下方和 Toast 里用中文/英文说明原因，不会静默失败。

### 2.4 电脑上复制 → 手机上直接粘贴

1. 在电脑任意应用里复制文字或图片。Windows 端监听剪贴板，会自动把它加入历史并推给已连接手机。
2. 在手机上打开 **LanClip**（保持在前台），最新内容会出现在「共享剪贴板」列表顶部。
3. 点这条内容的「**复制**」（或点整张卡片），内容就进入手机剪贴板；切到微信、备忘录等目标应用粘贴即可。图片复制使用只读的 `content://` URI，其他 App 粘贴时会读取该图片。
4. 手机端目前**不做后台常驻轮询**：如果切走或锁屏，回来时会自动拉取最新历史；要保持实时接收，请让 LanClip 留在前台。

> 为什么手机端不能像微信输入法那样「后台自动同步」？Android 10+ 限制普通应用在后台读取剪贴板，只有当前获得焦点的应用或默认输入法可以读。LanClip 第一版不做输入法，因此手机→电脑需要点一下「发送手机剪贴板」或走系统分享；电脑→手机需要打开 App 后点「复制」。这是 Android 系统限制，不是漏做；后续可考虑做可选的自定义输入法或前台服务通知。

### 2.5 电脑端小功能

- **同步当前剪贴板**：电脑启动时不会自动上传启动前已有的剪贴板（避免把你原本复制的东西误发出去）。如果你想主动把当前内容发给手机，点右上角「同步当前剪贴板」，或右键托盘图标选同名菜单。
- **点历史卡片**：把这条文字/图片重新写入电脑剪贴板；写回不会产生重复历史、不会回环。按 `Tab` 聚焦卡片后按 `Enter`/`Space` 也可以复制。
- **清空历史**：删除电脑端历史与缓存图片（会让已配对设备在下次同步时看到空列表）；不会解除配对。
- **换一个**：立即更换配对码；旧码作废。10 分钟自动过期。
- **连接设置**：修改电脑名称、服务端口、界面语言、开机自启；显示数据目录与实际路径。修改端口后，手机端需要重新填写新地址/端口（旧令牌仍有效，但手机会先连旧端口而显示离线/重试）。
- **日志**：打开日志对话框查看 `app.log` / `server.log` / `clipboard.log`，并可打开日志文件夹。
- **托盘**：当托盘图标可用时，点窗口右上角关闭按钮**收起到系统托盘**，共享继续工作；退出可右键托盘图标 →「退出」，或到「连接设置」→「退出 LanClip」。如果任务栏权限高于 LanClip，托盘图标不可用，此时关闭窗口会直接退出（不会留下看不见的进程）；按上面「0.1.1 更新」里的方法以管理员身份重启即可显示托盘图标。无论是否在托盘，双击 `LanClip.exe` 都会唤起已运行的主窗口。
- **开机自启**：在「连接设置」勾选「开机时自动启动」，会写入当前用户的 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`，带 `--minimized` 启动：托盘可用时静默到托盘；若任务栏权限高于程序，会显示主窗口而不是隐藏。若系统策略禁止写注册表，设置页会显示错误并写日志，不会假装成功。

## 3. 它如何工作

```
 Android 手机                                     Windows 电脑
 ┌──────────────────────┐  HTTP（局域网，明文）   ┌────────────────────────────┐
 │ 配对页（扫码/手输）    │ ─── POST /api/pair ───▶ │ Kestrel HTTP 服务 :8765     │
 │ MainActivity / 历史   │ ◀─ 长轮询 /api/clips ── │ 6 位码·令牌·限流·私网校验    │
 │ 剪贴板读写 + 图片压缩  │ ─── POST /api/clips ──▶ │ 历史/图片落盘 + WM_CLIPBOARDUPDATE │
 │ ClipImageProvider     │ ◀─ GET /api/media ──── │ 写回 Windows 剪贴板          │
 └──────────────────────┘                         └────────────────────────────┘
```

- 电脑端是唯一服务端；手机端只连电脑，不需要手机开服务。
- 手机→电脑：`POST /api/clips`（文字，或压缩后的图片 Base64），服务端保存历史并写入 Windows 剪贴板，然后返回；无需手机等轮询。
- 电脑→手机：电脑监听 `WM_CLIPBOARDUPDATE`，新文字/图片生成 Clip；手机在前台用长轮询 `GET /api/clips?after=<cursor>&wait=20` 实时取回。图片列表只给元数据，手机再带令牌下载 `/api/media/{id}`。
- 协议细节、错误码与字段定义见 [`docs/PROTOCOL.md`](docs/PROTOCOL.md)。
- 图片规范化：
  - 手机发出的图片统一压成 JPEG（质量约 88、最长边 ≤2560；有透明通道用 PNG），确保电脑能解码；
  - 电脑复制的图片在本地转成 PNG（透明优先）或大图 JPEG，并限制在 10 MiB 内；
  - 仅支持 `image/png`、`image/jpeg`（协议层校验魔数与真实解码）；其他格式请先转换。
- 限制：文字 ≤100,000 个 UTF-16 代码单元；单张图片 ≤10 MiB；历史保留最近 200 条；不支持文件/文件夹、富文本样式、HTML 或视频。

### 回环与隐私保护

- 电脑端写入自己的剪贴板时会记录「程序写入」时间窗与内容指纹，忽略系统触发的剪贴板事件，避免「手机发来 → 写回电脑 → 又被当成电脑复制 → 再发回手机」的回环。
- 连续收到按钮触发的系统剪贴板重复事件时，`dedupeLatest` 只保留一条；按卡片重新复制不会新增历史。
- 若剪贴板带有 `ExcludeClipboardContentFromMonitorProcessing` 或 `CanIncludeInClipboardHistory = 0` 等敏感标记（密码管理器常用），LanClip **跳过同步**，并在状态栏说明「检测到敏感剪贴板标记，已跳过同步」；日志只记决策，不记内容。
- Android 端读取手机剪贴板时同样检查 `ClipDescription` / Intent 的 `EXTRA_IS_SENSITIVE`（`android.content.extra.IS_SENSITIVE`）；命中则本地提示「剪贴板内容带敏感标记，已取消发送」，不读取正文、不解码图片、不上传、不暂存。系统分享内容若带该标记也跳过。
- 电脑复制图片/文字时优先取文字（Excel/Word 同时提供文字与位图时同步文字）；仅当剪贴板没有非空文字时才取图片。

## 4. 隐私与安全

### 4.1 我们做什么

- **没有云**：运行时不请求任何第三方服务器、不联网校验、无账号、无统计/埋点；手机只访问你输入的电脑局域网地址。Android 的第三方库（AndroidX、Material、zxing）只在构建期下载，运行时用于本地 UI/扫码。
- **只收局域网来源**：服务端拒绝非私网来源（回环、`10/8`、`172.16/12`、`192.168/16`、`169.254/16`、`100.64/10` 即 Tailscale/CGNAT，以及 IPv6 回环/链路本地/ULA）；公网来源返回 `403 forbidden_network`。因此即使误做端口映射，公网也打不进来。
- **配对码**：6 位十进制，600 秒有效；配对成功、手动更换或过期即轮换。同一来源 IP 连续失败 5 次后封禁 60 秒（内存限流；重启清零）。配对码不写日志。
- **令牌**：配对成功后发 256 位随机 Bearer Token；电脑端 `devices.json` 只保存其 SHA-256 哈希，不存明文；手机端保存在应用私有 `SharedPreferences`。所有剪辑、媒体下载、信息接口都要令牌。Token 不写日志。
- **无 CORS / 无网页端**：没有浏览器可访问的 UI 或 CORS 头，减少跨站读取面。
- **敏感剪贴板**：见上一节；密码管理器标记的内容不转发。
- **日志脱敏**：三个日志文件都不写剪贴板正文、图片数据、令牌、配对码；只写类型、长度、哈希前缀、设备名等元数据。
- **Android 备份关闭**：`allowBackup=false`，配对令牌与共享历史不进入系统备份。
- **数据只在本地**：电脑端历史在数据目录；手机端历史只在内存（重进重新拉取最新 50 条），媒体缓存在应用私有目录。

### 4.2 你需要知道的边界

- **当前版本在局域网内使用明文 HTTP**（无 TLS / 无端到端加密）。它能保证「不经过外网/云」，但同一 Wi-Fi/热点下能抓包的人仍可能看到剪贴板内容。**请只在你自己控制的家庭网络、个人热点下使用，不要在公共 Wi-Fi、酒店/咖啡馆网络或你信任不了的局域网使用。**
- 配对码只有 6 位，虽然有 10 分钟轮换与 5 次失败限流，但局域网内攻击者在有效窗口内仍可能暴力尝试；配对完成后请确认电脑端「已配对设备」里出现的是你的手机。发现不对，换配对码/重启并检查数据目录。
- 电脑端 `history.json` 与 `media/` 里的历史是**未加密**保存的；能访问你 Windows 账户的人可以读到。敏感内容请及时点「清空历史」。Windows 端不保存到云。
- Android 端为了让其它 App 粘贴图片，`ClipImageProvider` 被导出且 `grantUriPermissions=true`；图片 URI 位于应用私有目录，文件名随机、只读，但同设备上知道完整 URI 的 App 可能读到该缓存图片。共享历史缓存会在应用数据清理时删除。详见 [`android/README.md`](android/README.md) 的安全取舍说明。
- 手机端没有后台服务/通知；剪贴板只在应用前台读/写，锁屏或切走后不会自动发送/接收。
- Windows 端默认以当前用户身份运行；若任务栏以管理员权限运行且你需要托盘图标，可在设置里点「以管理员身份重启」（或右键 exe「以管理员身份运行」），会弹 UAC。防火墙规则需要你手动用脚本添加（也会弹 UAC）。开机自启写入用户级 Run 键。
- 当前 APK 为 **debug 签名**，没有 release 签名与 R8 压缩；适合自用安装，不适合上架应用商店。Windows exe 没有商业代码签名，SmartScreen 可能提示「未知发布者」。

## 5. 语言开关

界面所有文案（含按钮、提示、错误、对话框、无障碍名称、Toast）统一来自项目根目录的词典：

- [`locale/zh.json`](locale/zh.json)（简体中文）
- [`locale/en.json`](locale/en.json)（English）

取词规则：`t(key)` / `t(key, args...)`，回退链为 **当前语言 → zh → key 原文**；缺 key 不崩、不空白。占位符是具名花括号，如 `{name}`、`{count}`、`{width}`、`{height}`、`{message}`，按名字替换（Windows 和 Android 各自实现了具名替换，不用 `string.Format` 的位置参数）。日期/时间/数字使用系统本地化格式（Windows `CultureInfo.CurrentCulture`；Android `DateFormat` 系统 Locale/12-24 小时制）。

**在哪里切换：**

- Windows 主界面右上角的语言按钮（显示当前语言，如「简体中文 ▾」，点击循环切换）；或「连接设置」→ 界面语言 → 保存并应用。选择写入 `settings.json`，重启保持。
- Android 配对页/主界面右上角的语言 chip；或「连接与设置」→ 界面语言。选择写入 `SharedPreferences` 并重建界面，重启保持。

**以后加英文/其它语言：**

1. 在 `locale/` 新增 `<code>.json`（可复制 `zh.json`），填入 `"_language_name": "…"`、`"_language_code": "<code>"`，并保持与 `zh.json` 相同的 key 和占位符集合（Android 有 `LocaleFilesTest` 会校验）。
2. 重新构建两端（Windows 的 `.csproj` 用通配符嵌入 `locale/*.json`；Android 的 assets 直接指向根 `locale/`）。无需改业务代码——语言下拉列表从词典文件动态发现。
3. 若只有部分翻译，缺失 key 会自动回退中文；建议补全后再上线。

## 6. 日志与排障（出问题后说「看日志」即可）

### Windows

默认位置：`dist\LanClip-win-x64\data\logs\`（即 exe 同目录的 `data\logs`）。如果 exe 所在目录不可写，会自动改用 `%LOCALAPPDATA%\LanClip\data\logs\`；实际路径在「连接设置 → 数据与日志目录」和「日志」对话框顶部都会显示，可直接复制/打开文件夹。

| 文件 | 记录什么 |
|---|---|
| `app.log` | 启动/退出、版本、数据目录、窗口位置、设置应用、端口切换、语言切换、托盘隐藏、开机自启失败、UI 未处理异常 |
| `server.log` | Kestrel 启停、端口、每个请求的方法/路径/状态码/耗时/来源 IP/设备名、配对码轮换（不记码）、配对尝试/成功/失败/限流、收到手机 Clip 元数据、写入剪贴板结果 |
| `clipboard.log` | 剪贴板监听注册、收到剪贴板更新、程序写入保护窗口、回环/指纹忽略、敏感标记跳过、去重、编码失败/过大、写入剪贴板结果 |

- 格式：`2026-12-17 12:34:56.789 [INFO] 消息`（`WARN`/`ERROR` 同级），UTF-8；单文件 2 MB，滚动保留 1 份 `.log.1`。写日志失败不影响主流程。
- 不记录：剪贴板正文、图片二进制/Base64、Authorization 头、Token、完整配对码。异常会写入 `ERROR` 行与堆栈；界面状态栏/弹窗会显示失败摘要。
- 打开方式：主界面右上角「日志」按钮 → 可看三个文件、刷新、打开日志文件夹；或设置页 → 数据与日志目录 → 打开目录。

### Android

路径：应用私有目录下的 `files/logs/app.log`、`net.log`（绝对路径在 App 的「日志」页会显示并可复制；不同 ROM 的实际路径由系统决定，通常类似 `/data/user/0/com.lanclip.app/files/logs/`）。

- `app.log`：启动/语言/配对（不含码与 token）/连接状态变化/发送与接收元数据/复制决策/异常。
- `net.log`：每个 HTTP 请求的方法、路径、状态码、耗时、字节数、重试序号与退避、IO/超时。
- 格式同上、UTF-8、2 MiB 滚动保留 1 份；不记正文、图片字节、token、请求/响应体。
- 查看：主界面右上角日志图标或「设置 → 运行日志」；可复制路径、刷新、把 `.log`/`.log.1` 尾部分享导出。出问题时把分享出来的日志给开发者/自己核对。

常见问题：

- **手机连不上**：确认在同一网络；用电脑端显示的地址与端口；运行防火墙脚本；确认不是访客 Wi-Fi/AP 隔离；手机与电脑不在不同热点/不同网段；Android 端重新扫码或手动输入（改端口后必须重填）。
- **扫码扫不出**：二维码包含 `lanclip://pair?...`；用 LanClip 内置扫码，不是微信/系统相机。相机权限被拒后可用手动输入。
- **点了发送没反应/提示剪贴板为空**：Android 部分 App 不把文字/图片写入系统剪贴板，或使用私有格式。改用「发送图片」选相册，或系统分享 → LanClip。
- **电脑复制了但手机没出现**：手机端需在前台，且已连接（状态不是「连接中断」）；看手机端离线横幅，或点刷新/立即重试；确认电脑端 `clipboard.log` 捕捉到了这次复制（密码管理器等敏感标记内容会被故意跳过）。
- **手机复制的图片在电脑粘贴不了**：确认发送时手机端有成功提示；电脑端历史出现「图片」条目后，服务端已写入剪贴板；某些远程桌面/虚拟机剪贴板会拦截图片，请在本机测试。电脑端只接受 PNG/JPEG。
- **端口被占用**：设置页改成其它端口并保存；手机端地址同步更新；防火墙脚本用 `-Port` 重跑。
- **关闭窗口后不见了 / 双击提示已经在运行**：0.1.1 起，再次双击 `LanClip.exe` 会直接唤起已运行窗口。托盘图标可用时关闭收起到托盘；托盘不可用（或创建失败）时关闭会直接退出，不会留下没有图标的隐藏进程。若托盘图标看不到：先点任务栏 `^` 查看隐藏图标区，可把 LanClip 拖出来固定；若你的任务栏本身以管理员权限运行，请在「连接设置」里点「以管理员身份重启」或右键 exe 以管理员身份运行。

## 7. 验证范围与已知限制

### 已验证（本次）

- Windows：最终发布版（自包含文件夹）实际启动；界面截图与交互（语言切换、设置保存/改名/换端口重启、日志窗口、清空历史确认、点击历史卡片复制、同步当前剪贴板）；真实 Windows 剪贴板文字/图片与 API 的双向往返；回环抑制、幂等、长轮询唤醒、错误码、ETag/304、限流等自动化测试；`tests/e2e_smoke.py` **31/31** 通过，独立 QA 的修复复测脚本 **17/17** 通过（含原生 Win32 剪贴板连续 6/6 捕获）。详见 `tests/e2e_smoke.py`、`tests/qa_reverify_fixes.py`、`tests/qa_report.md`。
- 0.1.2 Windows 界面卡顿：61 个网络接口的同步枚举已移到后台并节流；独立实例上 8 秒内 74 次 `WM_NULL` 探测，最大响应 **1ms**、0 次 >200ms、0 次超时（修复前每 2 秒同步枚举 200–400ms）。启动时权限不匹配提示（「以管理员身份重启」/「暂不」）、关闭提示（以管理员身份重启/最小化到任务栏/退出/取消）均逐项点测通过；同权限 `SC_CLOSE` 实测：取消 → 窗口恢复，退出 → `close prompt: user chose exit → main window closed → LanClip exit → process exit`；`最小化到任务栏` 保持进程运行。关闭提示不阻塞 UI。
- Android（0.1.2）：`assembleDebug` + `testDebugUnitTest` 成功；**38 个 JVM 单测**（8 个测试类）通过；`aapt2 dump badging` 确认 versionName=0.1.2 / versionCode=3；APK 内 `zh.json`/`en.json` 与根 `locale/` 逐字节一致（293 key，且 assets 内仅这两个 JSON）；合并清单确认 `PortraitCaptureActivity` 的 `screenOrientation=portrait`（=1）、theme 存在；dex 含 `PortraitCaptureActivity`、`setLaserVisibility`。扫码竖屏/去红线未能真机取景验证，见下。
- 协议：`docs/PROTOCOL.md` 与 Windows 服务端实测、Android 源码/单测逐项对照（QA 审计）。
- QA 发现并已修复/复测的问题：程序化写剪贴板后 2 秒内用户真实复制被忽略（改为内容指纹判回显）；原生 Win32 剪贴板瞬态空读导致漏捕获（120ms×4 重试）；`history.json` 损坏时 seq 回退（`seq.txt` 高水位持久化）；截断/损坏 PNG/JPEG 被接受（分块/CRC/zlib/EOI + 全像素解码校验）；重启后 clientId 幂等丢失（随 Clip 持久化）；中文响应 `\uXXXX` 膨胀与 Android 24 MiB 上限（服务端 UTF-8 + 客户端 40 MiB）；Android 未检查 `EXTRA_IS_SENSITIVE`（已加）。

### 尚未验证 / 已知限制

- **没有真机/模拟器**：Android 的所有屏幕真实渲染、点击、滚动、相机扫码、输入法/权限弹窗、系统分享、第三方 App 粘贴图片（微信/备忘录等）均未在真机跑过；只做了构建、单测与静态走查。第一次真机使用若遇到 UI/相机/粘贴兼容问题，请按「日志」章节收集 `app.log`/`net.log`。
- Android 自动读剪贴板只能在前台显式触发；没有后台服务、通知、自动复制（`auto_copy` 词条保留未用）。
- Android 端敏感标记检查依赖系统/应用按 Android 约定写入 `EXTRA_IS_SENSITIVE`；不遵守约定的密码管理器/ROM 无法被识别。未在各类密码管理器真机实测。
- 手机端历史不落盘；退出 App 后重新进入会重新拉取最新 50 条，旧历史仍可从电脑端拉取（最多 200 条）。不支持在手机上删除历史或已读状态。
- 不支持 iOS、macOS、Linux、Windows 以外的桌面端；不支持多台电脑同时作为服务端；一台电脑可配对多台手机，但多手机同时在线只保证各自同步，不做设备间去重/冲突合并（按 seq 追加）。
- 当前只支持文字和 PNG/JPEG 图片；文件传输、富文本、链接预览、消息回复等尚未实现。
- 局域网明文 HTTP，无 TLS/E2E；仅在可信网络使用。iOS/跨公网需另做安全传输（如 WireGuard/Tailscale 或后续 TLS + 密钥指纹校验）。
- 开机自启：在本次受限的自动化环境中，子进程写 `HKCU\...\Run` 被环境策略拒绝，已验证错误会显示在设置页并写日志，但**未能在本环境验证成功写入并随 Windows 登录启动**；在正常桌面会话下以当前用户运行应可写入。
- 端口修改后已配对手机不会自动发现新端口；需要在手机端重新配对/重填地址。配对令牌不因改端口失效。
- Windows 端没有安装包/自动更新；删除文件夹（退出后）并删除 `data` 即可卸载；Android 卸载会清应用数据。
- Android APK 为 debug 签名；正式长期使用建议后续做 release 签名与 R8，并补真机 CI/冒烟。
- 开机自启只验证了「权限失败 → 设置页报错并写日志」，未能在本受限环境验证成功写入注册表并随登录启动；托盘的打开/同步/退出/双击与关闭窗口收起到托盘未逐项走查（代码已实现）；中文/英文以外的语言未实测。
- 0.1.1/0.1.2 的「以管理员身份重启」与 UAC 授权后的托盘图标未能在本次自动化环境里端到端点测（自动化启动被 UAC/SmartScreen 阻止）；已验证托盘图标在管理员权限进程里可正常注册（通过系统托盘溢出区探针），以及非管理员权限 + 管理员任务栏时的提示、关闭选择与最小化降级路径。若点击后没有出现 UAC，请改为：关闭 LanClip → 右键 `LanClip.exe` →「以管理员身份运行」。
- 0.1.2 扫码的竖屏取景、去掉红线后的实际画面与相机方向/对焦需真机确认（本机无手机/摄像头）；代码只做了编译、清单与 dex 静态核对。原本的扫码识别逻辑未改。
- Android 0.1.1 的语言列表修复：已用 JVM 单测覆盖「额外 JSON 被隐藏 / 同名只列一次 / 未知 code 不再返回简体中文」，并确认新 APK 内只有 `zh.json`、`en.json` 两份 assets、与根 `locale/` 逐字节一致；**没有真机**，所以「覆盖安装后对话框只剩两项」需要你实际点开确认。若仍重复，请按上面说明发截图与 `language picker opened` 日志行。

## 8. 开发、构建与测试

### 环境

- Windows 10/11 x64；开发需 .NET 10 SDK（`C:\Users\zpw\.dotnet` 已安装）。
- Android 构建需 JDK 17+（本机 `C:\Android\jdk`）与 Android SDK（`C:\Android\Sdk`，平台 android-37.1 / build-tools 36 或 37）；仓库带 Gradle 8.13 wrapper。
- 直接运行 `dist\` 产物不需要装 .NET 或 Android SDK。

### 构建 / 部署

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip

# 一键重建并整理产物到 dist\：Windows 自包含发布 + 复制 Android APK + README
powershell -ExecutionPolicy Bypass -File .\deploy.ps1

# 只重建 Windows（默认自包含；加 -FrameworkDependent 可发布依赖已装 .NET 10 的小体积版本）
powershell -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1

# 只重建 Android（assembleDebug + 38 个 JVM 单测）
cd .\android
powershell -ExecutionPolicy Bypass -File .\scripts\build-android.ps1
# 等价手动命令：$env:JAVA_HOME='C:\Android\jdk'; $env:ANDROID_HOME='C:\Android\Sdk'; .\gradlew.bat assembleDebug testDebugUnitTest

# 防火墙放行（需要管理员；脚本会自己请求 UAC）
powershell -ExecutionPolicy Bypass -File .\scripts\allow-firewall.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\allow-firewall.ps1 -Port 8765
```

`deploy.ps1` 参数：`-SkipWindowsBuild`（用现有发布版）、`-RebuildAndroid`（同时重建 APK）。默认若 APK 不存在会报错提示先构建；本次交付的产物已就绪。

> 更新 Windows 时 `scripts\build-windows.ps1` 只替换程序文件，**保留同目录的 `data`**（历史/图片/设备/设置/日志）；不要手工删除该目录，除非你想清空本机数据。

### 测试

- `tests/e2e_smoke.py`：对运行中的 Windows 端做真实 HTTP + 剪贴板往返测试（**31 项**：鉴权、配对、文字/图片、回显抑制、2 秒内真实复制、幂等、长轮询、媒体 ETag、10 万 CJK 响应大小、截断图片拒绝、错误码等）。运行前需在数据目录放/写入当前配对码到 `.tmp\paircode.txt`（界面上的 6 位数字；服务端每次配对成功会换码）。该测试会**修改 Windows 剪贴板**，只在测试桌面/已备份剪贴板时运行：
  ```powershell
  # 启动一个测试实例（独立数据目录/端口，不污染日常数据）
  .\dist\LanClip-win-x64\LanClip.exe --data-dir .\.tmp\data-test --port 18765
  # 把界面显示的配对码写入 .tmp\paircode.txt（6 位数字，不带空格）
  python .\tests\e2e_smoke.py --base-url http://127.0.0.1:18765 --pair-code-file .\.tmp\paircode.txt
  ```
- Android 单测：`cd android; .\gradlew.bat testDebugUnitTest`（38 个测试；可用 `android\scripts\build-android.ps1` 一并运行）。
- 独立 QA 报告见 [`tests/qa_report.md`](tests/qa_report.md)。
- 源码审计提示：Windows 端 `windows/` 可 `dotnet build`；测试数据使用 `--data-dir` 隔离；默认数据目录在 exe 旁 `data\`，不会写到项目工作区之外（除非 exe 目录不可写回退到 LocalAppData）。

### 目录结构

```
lanclip/
├─ deploy.ps1                    # 一键发布：Windows + APK + 文档到 dist/
├─ README.md
├─ locale/                       # 唯一共享词典：zh.json / en.json（加语言只加文件）
├─ docs/
│  ├─ PROTOCOL.md               # LAN API v1 唯一协议约定
│  └─ screenshots/              # Windows 界面截图
├─ scripts/
│  ├─ build-windows.ps1
│  ├─ allow-firewall.ps1
│  └─ make_icon.py              # 生成应用图标（Pillow，仅开发用）
├─ windows/
│  ├─ LanClip.Windows.csproj
│  ├─ Program.cs
│  ├─ Core/                     # 设置、日志、L10n、历史/设备/配对、Kestrel 服务
│  ├─ Services/                 # 剪贴板、图片编码、开机自启
│  ├─ UI/                       # 主窗体、卡片、设置/日志/确认对话框、主题
│  └─ Resources/app.ico
├─ android/
│  ├─ README.md                 # Android 详细说明（配对、图片、日志、安全取舍、构建）
│  ├─ app/src/main/java/com/lanclip/app/...
│  ├─ app/src/main/res/...
│  ├─ app/src/test/java/...     # 38 个 JVM 单测
│  ├─ scripts/build-android.ps1
│  ├─ gradlew / gradlew.bat / gradle/wrapper/
│  └─ build/outputs/LanClip-android.apk
├─ tests/
│  ├─ e2e_smoke.py              # Windows 端真实 HTTP+剪贴板冒烟
│  ├─ qa_*.py                   # 独立 QA 脚本
│  └─ qa_report.md              # 独立 QA/安全审计结论
└─ dist/                        # 最终可运行产物（deploy.ps1 生成，已被 .gitignore）
   ├─ LanClip-win-x64/          # 自包含 Windows 文件夹（LanClip.exe + 运行库 + data/）
   ├─ LanClip-android.apk
   ├─ README.md / allow-firewall.ps1
```

## 9. 后续可以加什么

按优先级/用户价值：

1. 真机走查并修复各 ROM 的相机/剪贴板 URI/相册兼容；补 release 签名。
2. 可选 Android 自定义输入法（IME）或快捷方式来实现「手机复制后自动到达电脑」；前台服务 + 通知来做电脑→手机的后台提醒（但仍不能在后台直接写剪贴板）。
3. TLS + 证书指纹/配对密钥校验，替代局域网明文 HTTP；支持 Tailscale/WireGuard 远程使用。
4. 文件传输、同步历史分页/删除、多电脑互连、设备管理（重命名/撤销令牌）。
5. 更细的设置（自启验证、端口自动发现/mDNS、二维码局域网发现）。

## 10. 第三方组件

- Windows：.NET 10 / WinForms / ASP.NET Core Kestrel（MIT，微软）；[QRCoder](https://github.com/codebude/QRCoder)（MIT）生成二维码。
- Android：AndroidX AppCompat / Material Components / RecyclerView / ExifInterface（Apache-2.0）；[ZXing Android Embedded](https://github.com/journeyapps/zxing-android-embedded)（Apache-2.0）用于扫码；`org.json` 为 Android 平台自带。
- 图标由 `scripts/make_icon.py` 使用 Pillow 生成（仅构建期工具）。

---

*LanClip 0.1.2（Windows）/ 0.1.2（Android） · 协议 v1 · 只走局域网，数据在你自己手里。*
