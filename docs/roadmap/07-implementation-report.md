# Phase 07 实现与交付报告（05-R4 + 07-A..07-H 预览版）

> 依据：`docs/LanClip-05-R4-07-Agent.md`。开发分支：**`feature/phase07-app-shell`**（基于 `d1887e4086545ecdaa3d973183925aa1d0b15833`）。**只开发分支预览；未合并 main、未安装/替换正式版、未部署、未进入阶段 08。** 正式生产仍是 0.1.3 旧界面；旧 0.1.4 隔离 EXE/APK 仍是旧界面，不是本轮交付。
>
> 本文件、回归/视觉证据与预览包为本轮最终交付；完整提交 SHA/比较链接见交付回复与 HANDOFF（07 分组提交包含：07-A 基线、Android、Windows、07-F/H 文档与证据；05-R4 已先行提交 `af46d65`/`6f67bb0`/`b90fea0`）。

> **Phase 07-R1 返工（2026-12-19，preview.2，构建代码 SHA `0f33a5a`）**：本报告是 preview.1 的 07 交付记录（其中 Windows 响应 `UI timer stalled for 6890ms`、剪贴板测试事故、旧真实基线等作为历史证据保留）。复审返工见 [`07-r1-rework-report.md`](07-r1-rework-report.md)：默认测试不再触系统剪贴板（真实 E2E/旧真实运行 SKIP）；Android 旧分享跨电脑误发修复（JVM 113 例）；Windows 安全 seam 合并刷新/增量列表（100 条×3 轮 max gap 500ms、无 `UI timer stalled`；原 6890ms 未精确复现，OS 写回显排除）；安装器 marker 内容核对/夹具注入/回滚报告（T0–T22 155 passed）；真实导航 100 往返=200/200 切换、断连 10/10、托盘 30/30、启停 10/10；新×旧协议级 9/9（模拟角色）；真机互通/真实剪贴板 E2E/旧真实运行仍未测/SKIP。**最终交付预览为 preview.2**（Windows ZIP SHA `63FC1CC1…` / EXE `7E4B0867…`；Android APK `F2D3D123…`，versionCode 7/7,280,189 B）；preview.1 包/哈希均为历史，不当作本轮最终包。

## 1. 交付一览

| 项 | 结果 |
|---|---|
| Windows 预览 | **0.2.0-preview.1**（FileVersion `0.2.0.1`）；Signal Paper 新界面（W1/W2/W8 + 设置/日志/托盘）；模块化 AppHost/ShellForm/HostSupervisor/LegacyClipboardHost/SharedServices/Clipboard/Transfer 占位；保留 TrayIconHost；**只监听现有 v1 剪贴板端口（默认 8765），无 8766/文件凭据/路由/任务/存储**。 |
| Android 预览 | **0.2.0-preview.1 / versionCode 6**；单 MainActivity shell + 固定底栏（剪贴板/文件/设备）+ `ForegroundSession` 唯一前台同步 + Clipboard/Device/Files 占位；Signal Paper 重绘 A1/A2/A8/设备/设置/日志/配对；保留旧协议/配对/分享/Provider/权限（无新增权限）。 |
| 旧协议/数据兼容 | 协议仍 v1；旧 `lanclip_prefs`/`lanclip-installed.flag`/`history.json`/`media`/`settings.json`/`devices.json`/配对 URI/包名/签名体系/安装数据路径未改；旧配对升级无需为剪贴板重扫；截图/测试用合成数据。 |
| Windows 真实截图 | **21 张**，真实新版程序抓取（非原型/旧图/模拟渲染）：[evidence/phase07/windows/](evidence/phase07/windows/)；W2 的 QR/配对码/真实 IP 已像素化遮挡，settings/logs 本地用户名已遮挡；来源/限制见 [evidence/phase07/README.md](evidence/phase07/README.md)。对照：[07-visual-comparison.md](07-visual-comparison.md)。 |
| Android 真实截图 | **无（未验证）**：无真机、无模拟器/AVD（`adb devices` 为空，SDK 无 emulator 包）；不用原型/旧图/模拟渲染替代；全部 Android 真机 UI/相机/SAF/旋转/互通项在矩阵中标未测。 |
| 基线/回归 | [07-regression-matrix.md](07-regression-matrix.md)：07-A 旧基线（旧 Windows 72 PASS、旧 Android JVM 38、旧/旧协议 10/10、压力子集）；07-F 新构建结果与实际命令/证据/未测项（以 QA 更新后的矩阵为准；本报告 §6 为摘要）。 |
| 隐私/安全 | 仓库/证据/日志无真实令牌/密钥/配对码/用户历史/IP（W2 已遮挡；原始未脱敏截图与合成 token 仅本地、不入库）；真实数据/自启/防火墙/ACL/正式安装未触碰。 |
| 部署 | **未部署、未安装正式版、未合并 main**；旧 `dist`/已安装 0.1.3/真实数据未动；预览产物仅在本地隔离交付目录/仓库未提交。 |

## 2. 05-R4 结果（先于 07 提交；详见 `docs/windows-tray-phase05r4.md`）

- R4-01 回滚命令（字面量备份匹配 + 最终绝对脚本/目录 + 有效备份校验 + T17 特殊字符/相近目录/受控子进程/无效备份/首次/空接管）；R4-02 安全便携探测（随机名+CreateNew、不覆盖 `.write-test`、分类错误、单测 52、运行时 9/9）；R4-03 最终 marker 路径/摘要真实性（T18）；R4-04 并发目标保护（T19a–i 普通/隐藏/空子目录/空目录/空目录新增/marker 替换/重校验读失败/备份后重建/app move 前重建/数据空目录后重建/外部数据目标等，非交互/无超时/无嵌套/无假成功/备份暂存可定位）；R4-05 文档勘误（单独提交：Android 字段名、角标/A4/阶段 07 零角标口径；UI verify/negative 复跑全绿）。
- 解释器：安装/迁移/构建/托盘测试用 Windows PowerShell 5.1.26100（`Run-Installer`/非交互助手为 `powershell.exe`）；托盘 UIA/HWND 与构建入口用 pwsh 7.6.11；未用 pwsh 跑安装器（未声称 PS7 安装兼容已测）。.NET SDK 10.0.404；JDK 21.0.13.1。

## 3. Windows 实现（07-B/07-C）

**组件树（实际代码）**
- `windows/App/AppHost.cs`：组合根（SharedServices → 独立剪贴板消息窗口 + ClipboardController → ClipServer → LegacyClipboardHost/HostSupervisor → SettingsController → TransferModule → ShellForm）；`Shutdown()` 幂等（移除剪贴板监听 → 停止旧宿主 ≤1s → 保存设备 → `LanClip exit`）；`Program` finally 也调用；保留 `AppPaths.InstalledDataDirError`/`PortableDataDirProbeError` 启动 WARN。
- `windows/App/HostSupervisor.cs` + `LegacyClipboardHost.cs`：只管理唯一 v1 HTTP 剪贴板宿主（Kestrel，现有端口设置/启动/停止/健康/端口变更回滚/失败提示）；**不创建 SecureTransferHost、不监听 8766**。
- `windows/App/SharedServices.cs` / `SettingsController.cs`：paths/settings/devices/pairing/history/真实在线视图；设置保存/端口变更/自启命令生成/语言。
- `windows/Modules/Clipboard/ClipboardController.cs` + `ClipboardMessageWindow.cs`：剪贴板监听/历史/同步/发送当前/复制/清空/媒体；监听与消息窗口独立于 Shell HWND 与页面可见性；订阅仅一次；保持 `history.json/media/seq.txt`/敏感与回显规则。
- `windows/Modules/Transfer/TransferModule.cs`：`Enabled=false`、`PendingInvitationCount=0`、`FilePort=null`；无文件路由/凭据/任务/存储/端口。
- `windows/UI/ShellForm.cs` + `Controls/` + `Pages/` + `Icons.cs` + `UiFormat.cs` + `Theme.cs`：单窗口 + 全高深色侧栏（F 标/剪贴板/文件传输/设备/设置/日志/真实设备卡/预览版本）+ 顶栏（真实日期/时钟、连接胶囊、语言菜单）+ 3 页（创建一次、仅切换可见性）+ 500ms 计时器；托盘注册/恢复门控、关闭框、`--minimized`、二启恢复、托盘菜单、toast；`Navigate` 不重建服务/监听/订阅。
- 保留 `TrayIconHost.cs`（独立 `TrayMessageWindow`、稳定 HWND、注册确认/恢复/关闭门控）未改；`ClipServer` 仅 `AppVersion` 改预览标识；`DeviceStore.Remove`（解除配对删 token hash，保留历史/设置）；csproj 版本预览标识；正式 `app.ico`/icon 资源未替换。
- 页面：W1 真实历史（单自绘滚动列表，中文/emoji/长文本/图片比例/复制/发送剪贴板/刷新/空/离线、键盘操作；无假文件邀请/最近文件/角标）；W2 真实 QR/6 位码/网络地址/手动信息/真实设备/解除配对/文件未启用（无假设备/无占位码；PC 不强制重连）；W8 关闭占位 + 返回剪贴板/查看设备配对；设置/日志保留模态对话框与旧能力，仅 Signal Paper 重绘。
- 与设计稿差异：保留原生标题栏/应用图标；无 07 阶段无数据的文件邀请/最近文件/当前剪贴板条；历史为单 List（非逐卡 UIA 按钮）；W2 无“重试连接”；设置/日志为模态；详见 [07-visual-comparison.md](07-visual-comparison.md)。

## 4. Android 实现（07-D/07-E）

- `MainActivity` 重写为单 shell（`activity_shell.xml`：暖纸顶栏 F 标/状态/设置 + `pageContainer` + 固定底栏）；三 Fragment 只 add 一次，切 tab 仅 hide/show；返回层级 `AppTab`/`ShellNavigation`/`ShellHost`；保留 ACTION_SEND/分享暂存/401/协议不符/未配对流程。
- `ForegroundSession`（进程唯一、懒创建）：唯一 `SyncController` + 内存 `ClipboardHistory` + 状态/游标/监听；`MainActivity.onStart/onStop/onDestroy` → shell 生命周期；`hold`（SAF 选图 ≤120s）；`reconnect`/`reportUnauthorized`/`disconnectAndForget`；`ForegroundPolicy` 纯逻辑；语言 recreate 不销毁会话；切 tab 不重启轮询/连接。
- `ClipboardFragment`（A1/A2）：原 MainActivity 剪贴板业务迁入（历史/复制文字与图片 URI/发送当前/相册/Intent/敏感拦截/反馈/离线/空态/新内容 pill/重试/401）；`DeviceFragment`（当前唯一电脑/重连/断开换电脑/扫码手填/语言/日志/设置）；`FilesFragment` + `FilesPlaceholderState`（关闭占位、`PENDING_INVITE_COUNT=0`、无角标/无文件操作）；`PairActivity`/`SettingsActivity`/`LogsActivity`/`PortraitCaptureActivity` 重绘并保留字段/流程/权限；`MediaStore.clearAll()` 用于 401/显式断开清图片缓存（唯一清理行为变化，符合架构）。
- 新资源：Signal Paper colors/themes/drawables/4 新布局（`activity_shell`, `fragment_clipboard/device/files`）；`ic_signal_brand` 为 F 方向内置品牌标；**未改 launcher/mipmap 正式图标**；未改 Manifest/权限/gradle 除版本外；无新增权限/服务/通知/存储/8766。
- 旧数据/协议/分享/Provider/包名/签名/debug 体系保留；旧配对与历史路径兼容（**真实旧→新/新→旧/新↔新运行未测，无设备**）。
- JVM 单测：原 8 类 38 例 + 新 4 类 28 例（ClipboardHistory 9、ForegroundPolicy 9、ShellNavigation 6、FilesPlaceholderState 4）= **12 类 66 例全过**；`assembleDebug` 成功；`lintDebug` 0 error / 62 warning（旧资源/过绘/小字/运行时设置 contentDescription/方向锁定等已记录）。
- 构建：Gradle 8.13 / AGP 8.13.2；JDK Temurin 21.0.13.1；compileSdk 37.1 / target 36 / min 26；APK 8,603,620 B（16:27 重建以冻结 locale）；versionCode 6 / 0.2.0-preview.1；debug 签名 CN=Android Debug（证书 SHA-256 `9699026f…`，与旧版同）；权限仅 INTERNET/CAMERA（+签名级动态接收器内部权限）。**APK 会覆盖旧 debug 正式版 → 只能装隔离测试设备；本环境无设备，未安装。**

## 5. 预览产物（本地隔离交付，未提交到公开仓库；未部署）

| 产物 | 路径 | 大小 | 版本/身份 | SHA-256 |
|---|---|---|---|---|
| **Windows ZIP** | `C:\Users\zpw\AppData\Local\LanClipTrayAB\phase07\delivery\windows\LanClip-0.2.0-preview.1-win-x64.zip` | 61,863,606 B | 解压含 `LanClip-0.2.0-preview.1-win-x64\`（361 文件，142,349,052 B） | `04003A5822457B4E7158A77C1C513293DA4EFE433FA3AFC1A73E5368E5B88778` |
| Windows EXE（ZIP 内/解压目录） | `...\delivery\windows\LanClip-0.2.0-preview.1-win-x64\LanClip.exe` | 230,400 B | FileVersion `0.2.0.1`；ProductVersion `0.2.0-preview.1+b90fea0f3effdc8d633ae44ac72fcc8ac7742b31` | `3E558186F41D7F20A9045612B5B1A1C16E3362A727DC4209E030CB002C103DC1` |
| Windows DLL | 同目录 `LanClip.dll` | 493,568 B | 与 EXE 同源 | `87D94FFDA1FA958B42A5439CECCBC3DD5450CA91151635558BBF50692C230C70` |
| Android APK | `C:\Users\zpw\AppData\Local\LanClipTrayAB\phase07\android\LanClip-android-0.2.0-preview.1.apk`（= `android\build\outputs\LanClip-android.apk`） | 8,603,620 B | versionCode 6 / 0.2.0-preview.1；package `com.lanclip.app`；debug 签名 | `505E237A839E4CFCC9053EFE17F49F31993184F9B2B96230BA9443C5D71546D7` |

- **ZIP 解压验证**：解压到新目录 `...\delivery\windows\extracted-check\`，exe 哈希与 ZIP 内一致；从解压目录实际启动（隔离 `--data-dir` + 空闲端口 53211，不带旧实例），日志 `LanClip 0.2.0-preview.1 starting`、`main window loaded`、`clipboard message window created`，确认为新预览构建（已停止自建 PID）。**解压目录未安装、未写正式数据。**
- 截图与构建关系：截图来自 win-dev 隔离构建（exe `BDFE4567…`，DLL `AA95A616…`；ProductVersion 源修订 d1887e4）；随后只有 `IsInputKey` 键盘处理变化（DLL `F3E47622…`），最终本地交付重建成 DLL `87D94FFD…`/EXE `3E558186…`（ProductVersion 源修订 b90fea0，含 05-R4 跟进/文档；代码同 07）。**界面像素未变；未在最终交付 exe 上重拍截图**（如实限制；最终 exe 已实际启动、并重跑托盘 HWND 33/33、托盘注册 41/41）。设计/证据说明见 [evidence/phase07/README.md](evidence/phase07/README.md)。

## 6. 验证摘要（实际运行；命令/日志/未测项详见 07-regression-matrix）

**Windows（最终预览构建/隔离）**
- `dotnet build windows\LanClip.Windows.csproj -c Release`：**0 warnings / 0 errors**。
- `IntegrityRidTests`：**52/52**；`test-marker-parser.ps1`：**17/17**；`test-build-safety.ps1`：**23/23**（B0–B5 故障注入）；`test-install-migration.ps1`（新 07 预览 artifact）：**142 passed（T0–T19）+ 预期 T0 负向 FAIL 1 行**；`test-portable-probe.ps1`（新 07 artifact）：**9/9**；`test-tray-hwnd.ps1`：**33/33**；`test-tray-registration.ps1`：**41/41**（最终预览 artifact，真实托盘 UIA 左键/真实鼠标右键菜单退出、重建失败/未确认/成功、`--minimized`、关闭框/隐藏恢复）。
- 新界面实际运行：win-dev 手动/UIA/键盘：三页导航、发送当前剪贴板、历史复制（鼠标/键盘）、清空历史确认、解除配对、复制地址、刷新配对码、设置改 PC 名/端口回滚/语言 zh↔en/关闭框选项/二启恢复/托盘退出；页面切换日志 `navigate:` ×4+ 且 `LAN service listening`×1、`clipboard message window created`×1、`tray message window created`×1、`clipboard format listener registered`×1 → 不重建服务/监听；仅 1 个剪贴板端口，无 8766/transfers/security/文件凭据（详见矩阵/win-dev 本地日志）。
- 截图实际检查：21 张逐张/关键图 `read_image` 复核；侧栏到底、无裁切/悬空底栏、F 标一致；W2 敏感区域/用户名已脱敏；原图不入库。

**Android**
- `android\scripts\build-android.ps1`：BUILD SUCCESSFUL；APK SHA 如上；**JVM 12 类 66 例全过**；Lint 0 error/62 warning；aapt/资产/权限核对：`INTERNET`、`CAMERA`（+签名级内部权限），locale zh/en 417/417；`ForegroundSession`/占位/导航等类与资源在 APK 中；`adb devices` 空、无 emulator/AVD → **真机/模拟器运行、截图、相机、SAF、剪贴板、前后台、旋转/重建、真实互通均未验证**。

**07-F 基线/互通/稳定性（实际完成与未测，详见 07-regression-matrix）**
- 旧 0.1.4 Windows 基线（隔离、合成数据）：**72 PASS**（配对/QR/轮换/旧码失效/tokenHash、文字含中文/emoji、真实剪贴板、幂等、图片/媒体 ETag、PC 捕获/去重/回环、历史/清空历史、设置改名、语言、重复启动、关闭→托盘/恢复、`--minimized`、退出、单剪贴板端口无 8766）；旧 Android JVM（干净 d1887e4 导出）8 类 38 例；07-F 旧/旧协议矩阵 **10/10**；压力子集：页面往返协议 **100/100**、连续文字 **100/100**（顺序/无重/无 PC 回显）、断连重连 **10/10**；内存/线程仅一次短期采样（不做泄漏结论）。
- 新构建 07-F（QA 独立验证，run `run-07f-new-20261219-161334`，证据在 `.tmp/phase07/logs/`；矩阵 §8）：**旧→新升级通过**（旧 0.1.4 配对 + 1 条历史 → 同 dataDir 启新 0.2.0-preview.1：旧 token 直接 200、同 deviceId/名、无需重扫；旧文本/SHA 读回；devices tokenHash、seq 高水位保留；旧 UI 文案消失、Signal Paper 侧栏存在；`/api/info` 无 capabilities/securePort、`/api/pair` 错码 400）；**new Windows × 旧 Android 协议级 10/10**（模拟旧角色，非真实 Android）；**压力：pages 100/100、texts 100/100（seq 6..105 连续/有序/无重/无回显）、reconnect 10/10**（内存 WS 112.9→126.7MB、线程 35→36，16s 单次，不作泄漏结论）；**端口/文件：仅 1 个剪贴板端口、无 8766；3 条文件/传输路由 404；数据目录无 transfers/security/transfer.log/.part；单 service/单 listener/各消息窗口各 1**。
- **新构建未完成/已知问题（不冒充通过）**：① 100 次导航循环独立验证未完成——UIA 侧栏项在 fresh 数据为 Button（PostClick 导航成功），但带 1/115 条历史时变 Pane，QA 选 Button 的循环全部超时（`navigate:` 0 条；期间 10 条文本各处理一次；非已证明 UI 卡死）；win-dev 的 4+ 次实际导航日志证明 `navigate: services untouched`，后续需按名+任意类型/hwnd 重跑 100 次；② **`UI timer stalled for 6890ms`** 在 100 条连续文字（6.78s，每次写剪贴板）期间出现 1 次；界面响应性未完全达标/待优化（建议 UI 刷新合并/节流），本轮仅记录未修复；③ P6（关闭→托盘→恢复 10 次启停）未由 QA 独立重跑（避免托盘图标冲突；替代：新构建 tray-hwnd 33/33、tray-registration 41/41、关闭框 UIA 可访问、P1.16 托盘确认）；④ 旧 Windows↔新 Android、新↔新真机互通未测（无 Android 设备/模拟器）；⑤ 新 UI 设备行/历史卡片自绘内容 UIA 自动化名有限（历史单 List、侧栏角色变化）；⑥ Android 新发现 `assets/en.json` 旧 APK 落后于根 locale → **root 16:27 冻结 locale 后重建 APK（SHA 505E237A…），zh/en 与根 locale 逐字节一致；重建后 build+JVM 通过**；矩阵 §8.4 已更新。
- **四组合结论**：旧/旧 = 旧 Windows 真实基线 + 旧协议模拟（旧 Android 无设备仅 JVM/构建）；新/旧 = 新 Windows 启动 + 旧 v1 客户端协议级（见矩阵）；旧/新、新/新 = **真实 Android 运行时未测（无设备/模拟器）**，仅新 Android 构建/JVM/静态与新 Windows 模拟客户端协议级，不冒充真机互通结论。
- **剪贴板事故（如实记录）**：QA 15:31 旧基线运行结束恢复剪贴板文本时遇瞬态 PowerShell 异常（`StandardOutputEncoding ... redirected`），原系统剪贴板 657 字符文本丢失（Chromium 复制来源；内容未写日志/仓库，Win 剪贴板历史未启用，无法找回）；之后脚本快照+STA/WinForms/Set-Clipboard 回退+回读校验加固，15:33 与 07-F 后续恢复成功。详见本地 `.tmp/phase07/baseline/clipboard-incident.md`（不入库敏感内容；无真实文本入库）。

## 7. 未做/未验证/风险

- **Android**：无真机/模拟器 → 全部 UI 真机渲染/交互/相机扫码/SAF/系统剪贴板/图片分享/旋转/字体缩放/insets/前后台/进程回收/旧→新/新→旧/新↔新运行未测；仅构建/JVM/Lint/静态与资源核对。`android:configChanges`+竖屏锁定沿用旧行为，大屏/横屏未适配；≥200% 字体固定触控高度可能限制文字；APK 同包名同 debug 签名会覆盖旧 debug 正式版 → 仅隔离测试设备。
- **Windows**：真实 Explorer 重启未测（只模拟 TaskbarCreated）；真实鼠标左键托盘未做（UIA left + real right-click 已验证）；真实跨显示器 DPI 移动、系统级 100/125/150%（用应用内测试接缝）未完全矩阵；新构建完整 100 页面往返/30 托盘/10 启停未全做（协议级旧基线与页面切换日志证据见矩阵）；历史卡片单 UIA List（非逐卡自动化名）；W2 截图 QR/码/IP 已脱敏，非原图证明。
- **07-F 已知问题（本轮记录/不掩盖）**：100 次页面往返的独立 UIA 验证受侧栏 UIA 角色差异（历史数据时 Button→Pane）阻塞，未完成；`UI timer stalled for 6890ms` 在 100 条连续手机文字突发期间出现 1 次（数据 100/100 正确，但 UI 响应性待优化）；P6 托盘恢复/10 次启停未由 QA 在最终新构建上独立循环；新 UI 自绘卡片/设备行 UIA 名称有限；Android 无设备/模拟器，全部真机 UI/互通未测；旧 Windows↔新 Android、新↔新未测。详见 `07-regression-matrix.md` §8。
- **范围**：无文件传输真实功能（仅占位；无 8766/TLS/凭据/传输任务/文件存储）；正式图标/launcher/ico 未替换（阶段 11）；未合并 main、未部署/安装正式版、未触碰真实数据/自启/防火墙/ACL/证书；未进入 08。
- 07 版本/构建：预览版本可能含已知缺陷；预览 exe 与截图构建有非像素差异（仅键盘处理）；以最终分支复查为准。
