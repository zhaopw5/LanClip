# Phase 07 回归矩阵与双端兼容性验证（07-A 基线 / 07-F 验证设计）

> 维护：qa-reviewer（独立 QA；本文件只做基线/验证记录，不改实现）。
> 状态：**07-A 基线已交付（15:40）；07-F old/old 协议级与 0.2.0-preview.1 首轮独立验证见 §5.3/§8（历史证据；其中导航/托盘/启停未完成的项已由 §10 在 after 构建补测）。R1-1 剪贴板测试隔离已完成（16:50，§9）：默认 14 个入口全部 SKIP、runner 30/30、0 OS 剪贴板调用、0 快照，旧程序真实运行/独立会话 E2E 仍 SKIP。R1-5 在 `artifact-after`（0.2.0-preview.1+e12309e…，dll `F8E23D86…`，非最终 preview.2）安全 seam 模式下实测通过（17:13–17:25，§10）：空/1/115 定位 3/3、**100 往返=200 切换全过**、同步 20 条 seq 连续/无回显、断连 10/10、托盘恢复 30/30、启停 10/10、协议级新×旧 9/9、stress 100/100/100/10；旧→新升级复验与真机仍 SKIP/未测。**最终 preview.2 已构建并冒烟通过（§11）**：Windows ZIP `63FC1CC1…` / exe `7E4B0867…` / dll `98A2F02C…`（FileVersion 0.2.0.2 / preview.2+0f33a5a）、APK `F2D3D123…`（7,280,189 B，versionCode 7，assets zh/en 与根 locale 逐字节一致，JVM 16 类/113 例）；最终包 `r1-5-final-1730` **18 PASS/0 FAIL**（S1 0/1/115、S2 100 往返=200 切换、S4 10、S5 30、S6 10、S7；0 OS 剪贴板/0 快照）；W1/W8 最终包截图见 `evidence\phase07-r1\windows\`。旧程序真实运行/升级、真机等仍 SKIP/未测（§11.4）。
> 基线：分支 `feature/phase07-app-shell`，提交 `d1887e4`（`docs: sync phase 06-R3 architecture status line`）。本轮工作区有 android-dev/root 的未提交并行修改（`android/`、`locale/`、`windows/`、`scripts/` 等），本 QA 不修改、不提交这些文件。
> “新实现位置(待填)” 列在 07-B～07-E 落地后由实现者填写；设计目标名称见 `docs/roadmap/06-architecture.md` §2–§4（如 `App/ShellForm`、`Modules/Clipboard/ClipboardPage`、`shell/ForegroundSession`、`clipboard/ClipboardFragment`）。本轮均为“待填（未实现）”。

## 0. 基线资产（详见 `.tmp/phase07/baseline/README.md` 与 `manifest.json`）

| 角色 | 隔离副本（未提交，`.tmp` 忽略） | 大小 | SHA-256 | 版本 / 来源 |
|---|---|---:|---|---|
| 旧 Windows（旧界面，05-R 构建） | `.tmp\phase07\baseline\windows\phase05r-artifact\LanClip.exe` | 230,400 B | `C150C14E9BB6DE580CF97274348B46FF62DDCADB0D3E307D41ACA5AB922336AE` | FileVersion `0.1.4.0`；ProductVersion `0.1.4+d1bb61e6e552d3b394f993cd62a06386d82b97e5`；复制自 `%LOCALAPPDATA%\LanClipTrayAB\phase05r\artifact`（2026-12-18 20:58:33，361 文件 / 135.64 MB）；旧 UI（无 Signal Paper / 无侧栏）；`docs/windows-tray-phase05r3.md` 第 5 行称其为“0.1.4 + 05-R；旧界面，仅测试用，不是交付 EXE”。 |
| 旧 Windows `LanClip.dll` | 同上 | 402,944 B | `A0505DABEEC845C4ED7B7F3521DB7FA5DC1814F22F2166AC6B8DDBC2FEED4F58` | 同一次构建 |
| 旧 Android APK（0.1.4 / code 5） | `.tmp\phase07\baseline\android\LanClip-android-0.1.4-code5.apk` | 7,217,628 B | `2FA693C8B03E2E065AE0487C190D1FFB2471532B571530C9A51F975581F4FCAC` | `com.lanclip.app` versionCode 5 / 0.1.4；minSdk 26 / targetSdk 36；debug 签名（V2，`CN=Android Debug`，证书 SHA-256 `9699026f…`）；**复制于 15:18 左右、android-dev 15:31:02 重新构建覆盖 `android\build\outputs\LanClip-android.apk` 之前**（新 APK `6A8936C1…`，8,603,620 B 不是基线）；与 `docs/windows-tray-phase05.md` §7 记录一致。 |
| 旧 Android 构建/单测来源 | `.tmp\phase07\baseline\src-d1887e4\`（`git archive d1887e4 android locale`） | — | — | 干净导出的基线源码；`gradlew.bat testDebugUnitTest --offline` → **8 类 38 例全过**（0 failures/errors/skipped；摘要见 `logs\android-baseline-tests-summary.txt`）。 |

- 旧 APK 的 `assets/zh.json` SHA-256 `4c23458c…`（20,153 B）、`assets/en.json` `ac772334…`（20,083 B）与 `git cat-file blob d1887e4:locale/{zh,en}.json` **原始字节哈希完全一致**（286 key × 2，逐 key 无语义差异）。
- 未选为基线：`%LOCALAPPDATA%\LanClipTrayAB\phase05\artifact`（更早的 0.1.4 构建，无 05-R 托盘修复）；`dist\LanClip-win-x64`（0.1.3 旧生产构建，不是隔离副本）。
- **未复制任何真实用户数据**；基线运行只用合成文本/图片、合成设备名 `QA-Baseline-Phone`、合成 PC 名 `QA-BASE-PC`、隔离 dataDir 与空闲端口。

## 1. 环境事实（07-G 限制说明用；`.tmp\phase07\baseline\environment.txt`）

- Windows：`Microsoft Windows NT 10.0.26300.0`（Win10/11 x64）；PowerShell 7.6.11 Core（本轮 UIA / 脚本解释器）、Windows PowerShell 5.1.26100.10248（仅 STA 剪贴板子进程）；.NET SDK 10.0.404。
- Android：JDK 21.0.13.1（`C:\Android\jdk`）；SDK `C:\Android\Sdk`（build-tools 37.0.0、platform-tools、platforms；**无 `emulator` 目录**）；`adb devices` 为空 → **无真机、无模拟器、无 AVD**。
- 审计开始时无 LanClip 进程、8765/8766 无监听；本轮仅启动隔离旧副本 + 临时空闲端口（如 64474、56110），结束即退出并释放。
- 当前工作区：`feature/phase07-app-shell` @ `d1887e4`（基线）+ 并行未提交修改；07-B～07-E 尚未实现，无新构建/新 APK 可用（截至今日本文件成稿）。

## 2. 基线实测方式与证据索引

- 脚本：`tests\phase07\baseline-windows.ps1`（PowerShell 7；唯一 runRoot `%LOCALAPPDATA%\LanClipTrayAB\phase07\qa-<runId>`；只清理自建 PID 与自建目录；不改正式安装/真实数据/自启/防火墙/ACL；不按名杀进程）。
- **最终通过运行**：`runId=baseline-windows-20261219-153353`，**72 PASS / 0 FAIL**，持续 48.6 s，`completed=true`，`clipboardRestored=true`（回读一致）。
  - 证据目录：`.tmp\phase07\baseline\logs\baseline-windows-20261219-153353\`：`transcript.log`（逐条 R1.1–R10.5）、`result.json`、`uia-snapshots.txt`（仅主窗，配对码已掩码）、`win32-children.txt`（设置/清空对话框子控件）、`applogs-data-main/`、`applogs-data-min/`、`settings-*.json`、`devices-data-main.masked.json`。
- 探针（一次性，已留存日志）：`probe-uia.log`（旧 UIA 树）、`probe-dialog.log`（Win32 子控件/设置对话框）、`probe-link2.log`（种子 history → 清空历史真实确认框 → `history.json` 清空）、`probe-settings.log`（UIA ValuePattern 改 PC 名 → 保存生效）。
- 旧 Android：`.tmp\phase07\baseline\logs\android-baseline-tests-summary.txt`；`aapt2`/`apksigner` 输出见 `.tmp\phase07\baseline\README.md` §2。
- **事故记录**：15:31 的一次运行在恢复系统剪贴板时遇到瞬态异常，**原 657 字符剪贴板文本丢失**（未入任何日志；剪贴板历史未启用，无法找回）。详见 `.tmp\phase07\baseline\clipboard-incident.md`。之后脚本加入快照落盘 + 三种恢复机制 + 回读校验 + 失败保留快照，15:33 最终运行恢复成功。**这是本轮唯一影响测试桌面用户状态的事故，已如实上报 lead。**

### 2.1 旧基线实测通过项（摘要，逐条见 transcript）

- **R1 隔离启动/身份**：exe 哈希等于基线；FileVersion 0.1.4.0；`/api/ping` → 0.1.4 / protocol 1 / 合成 serverName；进程是 runRoot 隔离副本且为 Medium 完整性；只监听 1 个隔离剪贴板端口（无 8766）；旧窗标题 `LanClip · 局域网剪贴板`，旧 UIA 标签（连接手机/手机能访问的地址/配对码/换一个/同步当前剪贴板/剪贴板动态/界面语言/设置/日志）齐全，页脚 `LanClip 0.1.4`，无 Signal Paper/文件传输/设备 tab；专用托盘窗口 `LanClip Tray Host` + `Shell_NotifyIconGetRect=S_OK` + 日志 `systemRegistration=Confirmed`。
- **R2 配对**：从 UIA 读 6 位码（只存内存、快照掩码）→ `POST /api/pair` 200（64 hex token、`d_`+16 hex deviceId）→ `/api/info` 设备名回显；旧码失效 `400 invalid_code`；UIA 显示新码（已轮换）；`devices.json` 仅 `sha256(token)` 无明文；状态栏 `已连接 1 台设备`、`devices.json` 有 `QA-Baseline-Phone`。
- **R3 文字/图片/历史/剪贴板**：中文+emoji+换行+Tab 文本 201，`chars` UTF-16、`size` UTF-8、`sha256` 正确；真实 Windows 剪贴板写入一致；2.6 s 无回环 clip；同 clientId 重放 200 同 id/seq；`GET /api/clips?after=0` 升序；UIA 计数 `1 条` + `清空历史` 链接；PC 复制文字自动捕获（source=pc、sourceName 正确）；同一文本连续复制去重；图片 40×28 PNG 201 → 剪贴板 40×28；`/api/media/{id}` 字节一致、ETag=`"<sha256>"`、`If-None-Match`→304、`Cache-Control … immutable`；图片写入后 2.6 s 无回环；合成文本自动捕获；`同步当前剪贴板` 再追加 1 条（**旧行为：手动同步对已捕获内容会重复追加，dedupeLatest=false**，见 §3）。
- **R4 清空历史**：真实 UIA Hyperlink 触发确认框 `清空剪贴板历史？`（Win32 子窗：`清空历史`/`取消`）→ BM_CLICK 确认 → API/history.json 清空、`media` 清空、token/设备保留、清空后新 clip seq=旧 latest+1（不回退）、UIA 计数回到 `1 条`。
- **R5 设置**：Win32 `连接设置` 按钮打开旧设置对话框；子控件含 合成 PC 名 / 端口 / 数据目录 Edit、`开机时自动启动`、`保存并应用`、`取消`；UIA ValuePattern 改名 `QA-BASE-PC-2` → `保存并应用` → `settings.json` 持久化且 `/api/ping.serverName` 即时变为 `QA-BASE-PC-2`；对话框关闭。
- **R6 语言**：点 `界面语言` 按钮 zh→en：`settings.json.language=en`、日志 `language switched to en`、旧 UI 变 `Sync current clipboard / Clipboard feed / Connect your phone`；再点切回 zh 并持久化。
- **R7 重复启动**：同 dataDir 第二次启动自行退出（日志 `another LanClip instance is already running; asked it to show its window and exiting`）；仅原 PID 保留，端口单监听，原实例健康。
- **R8 关闭框→托盘→恢复**：WM_SYSCOMMAND SC_CLOSE → `关闭 LanClip` 选择框（`最小化到任务栏/最小化到托盘/退出程序/取消`）→ `最小化到托盘` → 日志 `window hidden to tray`、主窗不可见、托盘 HWND 不变且存活、GetRect S_OK、进程/监听仍在；第二次启动 → 窗口恢复、托盘 HWND 不变、监听不变。
- **R9 `--minimized`**：隐藏启动 + 托盘已确认 + API 可用；第二次启动恢复窗口；日志含 0.1.4 / settings loaded / 端口 override。
- **R10 退出**：两实例均经关闭框 `退出程序` 退出；进程消失、端口释放、无自建残留、日志 `LanClip exit` / `process exit`。

*未能自动化/未做（不计通过）*：点历史卡片回写（旧 0.1.4 的 ClipCard/DeviceRow 是自绘面板，UIA 无名称/InvokePattern，无法定位 —— 见 `uia-snapshots.txt` 中 `[Pane]` 空项）；设置对话框“开机时自动启动”实际勾选/写注册表（禁止操作真实启动项）；端口修改/回滚；TaskbarCreated 重建；敏感剪贴板标记；安全/来源限制/限流复跑。这些在表中标“未验证”，并给出替代/后续计划。

## 3. 基线行为、旧失败与已知限制（避免错误归因给重构）

| 项 | 旧 0.1.4 实测/代码事实 | 对 07 重构的含义 |
|---|---|---|
| 手动“同步当前剪贴板”重复追加 | 剪贴板监听已捕获同一文本后，再点按钮仍追加 1 条新 clip（`dedupeLatest=false` for manual）。R3.18 实测。 | 属旧行为；07-C 若“顺手修掉”需在回归矩阵注明并单独验证，不能默认为等价。 |
| 自绘卡片/设备行无 UIA 名称 | ClipCard/DeviceRow 不是标准控件子项；UIA 仅见计数/状态文本。 | 新界面若改用可访问控件，可新增自动断言；旧账不记为新回归。 |
| 旧界面没有文件传输/侧栏/设备 tab | 旧版是单页滚动（连接手机 + 剪贴板动态），无 W1/W2/W8 概念。 | 新界面新增导航/占位页属 07-C/E 新增，不可拿旧 UI 结构当回归基准。 |
| 旧版只监听剪贴板端口 | `--port` 单端口；R1.7 实测仅 1 个监听（无 8766）。 | 07 必须保持；07-F 要核对新进程无 8766/传输记录/文件凭据（见 §5）。 |
| `--port` 为临时覆盖 | 启动日志 `using ephemeral --port override N (not written until a setting is saved)`；保存设置后写入 settings.json。R5 实测。 | 07-F 若用 `--port` 跑隔离实例，不要据此判断设置持久化；改端口仍走设置对话框。 |
| 旧数据布局 | 0.1.4：`history.json`（200 上限）、`seq.txt`、`media/`、`devices.json`（仅 tokenHash）、`settings.json`（language/port/serverName/autoStart/selectedHost）、`logs/{app,server,clipboard}.log`；无文件/传输/安全文件。 | 07-B/C 不得改布局或把文件数据写入这些文件；07-F 用合成旧数据 `history.json` 验证旧数据加载（探针 `probe-link2` 已seed 1 条并显示 `1 条`）。 |
| 旧版设置对话框 | PC 名、语言、端口、自启、数据目录、退出；保存后 ping 即时生效；自动启动失败会在 UI 显示并写日志（历史观察）。 | 07-C 需保留对应能力；不自启写注册表。 |
| 托盘/关闭（05-R 语义） | 专用 `TrayMessageWindow`；`Shell_NotifyIconGetRect=S_OK` 才允许“最小化到托盘”；关闭框默认“最小化到任务栏”；`--minimized` 静默入托盘；第二次启动恢复。 | 07-B/C 必须原样通过；07-F 用新构建复跑 R7–R10 同类断言（脚本可复用/扩展）。 |
| 旧版已知限制（历史/文档，未在本轮全复测） | 明文 HTTP；无 TLS；历史明文落盘；无设备撤销/令牌过期；配对限流按 IP 内存态；无 Android 后台剪贴板；`ClipImageProvider` exported 权衡；自动启动在本自动化环境写 Run 键曾被策略拒绝。 | 07 不改变这些边界；08+ 文件传输另设安全宿主；本轮只核对 07 不新增文件监听/凭据。 |

## 4. 功能回归矩阵（07-A 基线；新实现列待 07-B～07-E 填充）

> 结果取值：**通过** / **失败** / **未验证（原因）** / **不适用**。证据 `E1` = `.tmp\phase07\baseline\logs\baseline-windows-20261219-153353\transcript.log`（逐条 R#）；`E2` = 同目录 `uia-snapshots.txt` / `win32-children.txt`；`E3` = `logs\probe-link2.log`、`probe-settings.log`、`probe-uia.log`、`probe-dialog.log`；`E4` = `logs\android-baseline-tests-summary.txt`；`E5` = `.tmp\phase07\baseline\README.md` 静态核对。提交列：基线行为 `d1887e4`（旧实现所在提交）；新实现列填 07 对应提交。

| 编号 | 平台与功能 | 旧入口及行为 | 新实现位置(待填) | 步骤与预期 | 结果和证据 | 提交 |
|---|---|---|---|---|---|---|
| W-01 | Windows 启动/旧界面/版本 | `LanClip.exe --data-dir <iso> --port <free>`；旧单页 UI（无侧栏/无文件页）；窗口标题 `LanClip · 局域网剪贴板`；页脚 `LanClip 0.1.4` | 待填（目标 `App/AppHost`、`App/ShellForm`） | 隔离副本+合成 settings 启动；核对 exe 哈希、FileVersion 0.1.4.0、`/api/ping` 0.1.4/protocol 1、旧 UI 标签与无 Signal Paper | **通过**：R1.1–R1.12；E1/E2；旧界面与版本见 E2 | d1887e4 |
| W-02 | Windows 托盘初始化 | 专用 `LanClip Tray Host` 消息窗 + `Shell_NotifyIconW` + `Shell_NotifyIconGetRect` 确认；日志 `systemRegistration=Confirmed`；Medium 完整性 | 待填（目标 `App/TrayIconHost` 保留） | 启动后枚举 `LanClip Tray Host`，`IsWindow`、GetRect hr=0；日志确认 | **通过**：R1.13–R1.14（trayHwnd 独立于 main，受保护窗口）；E1 | d1887e4 |
| W-03 | Windows 配对（码/轮换/设备） | 旧“连接手机”卡片显示 `NNN NNN`；输入码调用 `POST /api/pair`；成功后旧码失效并轮换；`devices.json` 仅存 tokenHash；状态栏“已连接 N 台设备” | 待填（目标 `IdentityEndpoints`/`PairingService`/设备页 W2） | 从 UIA 取码（不落盘）→ pair 200 → info 设备名；旧码 400 invalid_code；观察码变化；核对哈希；状态栏/设备文件 | **通过**：R2.1–R2.7；E1（码与 token 未写入证据） | d1887e4 |
| W-04 | Windows 文字同步（中文+emoji+换行） | 手机 `POST /api/clips`（text）→ 历史 + 写入系统剪贴板；`chars` UTF-16、`size` UTF-8、sha256；无回环 | 待填（目标 `Modules/Clipboard/*`、`ClipServer`/`ClipboardService` 原逻辑） | POST 含中文/emoji/CRLF/Tab → 201 字段正确 → WinForms 读剪贴板一致 → 2.6 s 无 source=pc 回显 | **通过**：R3.1–R3.3；E1 | d1887e4 |
| W-05 | Windows 幂等 | 同设备同 clientId 10 分钟内重放 → 200 原 clip，不新增历史/不写剪贴板 | 待填（`ClipServer` 幂等 + `history.json` clientId/deviceId） | 同 clientId 重发 → 200 同 id/seq，历史不增 | **通过**：R3.4；E1 | d1887e4 |
| W-06 | Windows 图片同步 | `POST /api/clips`（image, dataBase64, PNG/JPEG）→ 201 + 写剪贴板；`GET /api/media/{id}` 原始字节 + ETag/304；回环抑制 | 待填（`ImageUtil`/`HistoryStore`/`ClipServer` 原逻辑） | 40×28 PNG POST → 201/尺寸/sha；剪贴板 40×28；媒体字节/ETag/304；2.6 s 无回显 | **通过**：R3.9–R3.13；E1 | d1887e4 |
| W-07 | Windows PC 文字捕获 | 监听 `WM_CLIPBOARDUPDATE`；用户复制文字 → source=pc 历史；同一文本连续复制去重；程序写入不产生回显 | 待填（`ClipboardService`→新页面事件） | 设剪贴板合成中文 → 等新 source=pc clip；再设同文本 → 不新增 | **通过**：R3.7–R3.8；E1 | d1887e4 |
| W-08 | Windows PC 图片捕获 | 用户复制图片 → `PrepareClipboardImage`（PNG/JPEG ≤10 MiB）→ source=pc 历史；同一图去重 | 待填（`ClipboardService`/`ImageUtil`） | 用 PowerShell `Clipboard.SetImage` 设合成图 → 等 source=pc 图片；再设同图 → 不新增 | **未验证**（本轮基线未执行；历史上 e2e/QA 在 0.1.x 覆盖过，建议 07-F 用新构建补跑） | d1887e4 |
| W-09 | Windows 历史读取 | 列表最新在前（UIA 只见计数）；`GET /api/clips?after=0&limit=…` 升序；`history.json` 持久化 | 待填（`HistoryStore`→`ClipboardPage` W1） | 通过 API 读回 1 条 phone clip（cursor/seq）；UIA 计数 `1 条` + 清空链接 | **通过**：R3.5–R3.6；E1/E2 | d1887e4 |
| W-10 | Windows 旧数据加载 | 启动读取 `settings.json`/`devices.json`/`history.json`/`seq.txt`；空数据启动；seeded 旧数据可显示 | 待填（`Shared/Configuration` 只增不改） | ① seed settings(serverName/language/port)→R1/R5；② 探针 seed `history.json` 1 条→UI 计数 `1 条`；③ `devices.json` 哈希可鉴权（R2 后） | **通过**：R1.5/R2.3/R5.2；E3（probe-link2、probe-settings） | d1887e4 |
| W-11 | Windows “同步当前剪贴板” | 右上按钮；把当前剪贴板加入历史（manual 捕获 `dedupeLatest=false`）。**旧行为：若监听已自动捕获同文本，再点会重复追加 1 条** | 待填（对应新页面按钮） | 设合成文本（自动捕获）→ 点按钮 → 历史新增 ≥1 条且文本匹配 | **通过**：R3.17–R3.18；E1（含重复追加 NOTE） | d1887e4 |
| W-12 | Windows 点历史卡片回写 | 旧卡片整卡可点：把该 clip 写回 PC 剪贴板且不新建 clip（旧实现 `ApplyClipFromHistory`） | 待填（W1 卡片复用原动作） | 点一张文字卡片 → 剪贴板变该文本；`after=seq` 无新 clip（不循环） | **未验证**：旧 0.1.4 ClipCard 为自绘控件，UIA 无名称/InvokePattern（E2 的 `[Pane]` 空项），本轮无法定位点击；需人工/新 UI 的可访问控件或坐标点击（07-F 新构建补测） | d1887e4 |
| W-13 | Windows 清空历史 | `清空历史` 链接 → `清空剪贴板历史？` 确认（清空历史/取消）→ 清 `history.json`+`media/`；保留配对与 seq 高水位 | 待填（W1 清空 + 确认框） | UIA Hyperlink 触发确认框；Win32 读按钮并点 `清空历史`；验证 API/JSON/media 空、token 仍 200、新 clip seq=旧 latest+1、UIA `1 条` | **通过**：R4.1–R4.5；E1/E2（`win32-children.txt` 有确认框按钮） | d1887e4 |
| W-14 | Windows 设置 | 顶栏 `连接设置`/设置按钮 → 模态对话框：PC 名、语言、端口、开机自启、数据目录、退出；保存写入 settings.json 并即时生效（改端口重启服务，失败回滚） | 待填（设置对话框迁入新外壳，能力保留） | 打开设置 → 子控件读出 seed 值；UIA ValuePattern 改 PC 名 → 保存 → settings.json 与 `/api/ping.serverName` 更新、对话框关闭 | **通过（读/改 PC 名/保存）**：R5.0–R5.6；E1/E2（值读取用 Win32 子控件，改名用 UIA ValuePattern；`probe-settings.log` 另证）；**未验证**：改端口/回滚、自启实际写入（见 W-22/W-23） | d1887e4 |
| W-15 | Windows 语言 | 顶栏语言按钮循环切换（zh→en→zh）；`L10n.SetLanguage` 即时刷新；写 `settings.json.language`；回退链 current→zh→key | 待填（外壳语言按钮 + `Shared` L10n 原逻辑） | 点按钮 → settings=en、日志 `language switched to en`、UIA 出现英文标签；再点 → zh | **通过**：R6.1–R6.3；E1/E2 | d1887e4 |
| W-16 | Windows 重复启动 | 第二进程检测互斥量 → 信号 `_show` 给首个实例并退出；不新增监听；隐藏窗口会被恢复 | 待填（`Program` 单实例 + `ShellForm` 激活） | 同 dataDir/port 再启 → 第二进程自退；仅原 PID、单监听、原实例 200；日志记录 | **通过**：R7.1–R7.4；E1 | d1887e4 |
| W-17 | Windows 关闭框 | 点 X（`CloseReason.UserClosing`）不静默退出，弹 `关闭 LanClip` 选择框；托盘已确认时含 `最小化到任务栏`（默认）/`最小化到托盘`/`退出程序`/`取消` | 待填（`ShellForm` 关闭门控，保留） | `PostMessage WM_SYSCOMMAND SC_CLOSE` → 出现选择框；读按钮文案；走最小化到托盘 | **通过**：R8.1–R8.2；E1 | d1887e4 |
| W-18 | Windows 最小化到托盘/恢复 | `最小化到托盘` → 主窗隐藏、专用托盘 HWND 不变、监听持续；再次启动恢复主窗且托盘 HWND 不变 | 待填（`TrayIconHost`/`ShellForm`） | 选择框点 `最小化到托盘` → 日志/不可见/托盘 GetRect；再启 → 可见+激活日志+托盘不变 | **通过（1 轮）**：R8.3–R8.6；E1。**未在本轮复测**：`最小化到任务栏` 分支、TaskbarCreated 重建、30 轮隐藏恢复（历史 `test-tray-hwnd` 33/33 证据；07-F 新构建做 30 轮） | d1887e4 |
| W-19 | Windows `--minimized` 启动 | 不显示主窗（隐藏到托盘、不弹窗），托盘确认；再次启动恢复窗口；自启动命令即 `"<exe>" --minimized` | 待填（`Program` 参数保留） | 启动 `--minimized` → 无可见主窗、托盘 GetRect、API 200；再启 → 恢复 | **通过**：R9.1–R9.5；E1；命令格式见 `windows/Services/AutoStart.cs`（未写真实 Run 键） | d1887e4 |
| W-20 | Windows 退出与资源释放 | 关闭框 `退出程序` → 停服务、保存、托盘释放、`LanClip exit`/`process exit`、进程结束、端口释放 | 待填（`AppHost`/`ShellForm` 统一退出） | 两实例经关闭框退出；核对进程、监听、日志、无自建残留 | **通过**：R10.1–R10.5；E1 | d1887e4 |
| W-21 | Windows 端口/监听 | 仅 1 个剪贴板监听（`--port`），不监听 8766，无文件路由/传输记录/文件凭据（旧版无文件功能） | 待填（`LegacyClipboardHost` 独立；07 不建 `SecureTransferHost`） | 检查进程监听集合=仅隔离剪贴板端口、无 8766；数据目录无 transfer/security 新文件 | **通过（旧基线）**：R1.7–R1.8；E1；**新构建待 07-F 复测** | d1887e4 |
| W-22 | Windows 设置改端口/回滚 | 设置对话框改端口 → 停旧服务启新端口；失败恢复旧端口并保留旧设置；改端口不改已有 token（手机需重填地址） | 待填（`HostSupervisor`/设置回调） | 隔离实例上改空闲端口 → 新端口 200、旧端口关；占用端口 → 失败提示+旧端口仍 200+设置不变；token 仍有效 | **未验证**（本轮未做端口切换；需交互/新构建回归；旧实现 `MainForm.ApplySettingsAsync` 有回滚逻辑，历史 0.1.x 未专项验证） | d1887e4 |
| W-23 | Windows 开机自启动命令 | 勾选自启写 `HKCU\…\Run\LanClip` = `"<exe>" --minimized`；失败在设置页提示+日志；不自启不写真实 Run 键（隔离要求） | 待填（`TrayIconHost` 保留，自动启动沿用） | 只读核对命令格式 + 已验证 `--minimized` 行为；**不写真实注册表/不改 ACL**；真实登录自启未验证（历史自动化环境被策略拒绝，README 已声明） | **部分通过**：`--minimized` 行为 R9；命令格式源码静态；**未验证**：真实 Run 键写入与登录启动 | d1887e4 |
| W-24 | Windows 日志/数据布局 | `logs/app.log|server.log|clipboard.log`（带时间/级别/毫秒、2 MiB+`.1`）、`history.json`、`seq.txt`、`devices.json`、`settings.json`、`media/`；日志不含 token/配对码/正文 | 待填（`Shared/Logs` 只增 host 标记/transfer.log；剪贴板文件不动） | 运行后检查文件存在、日志格式、无敏感值；history/devices/settings 与旧格式一致 | **通过（旧基线）**：E1 的 applogs/settings/devices.masked；transcript 无 token/码/正文；`seq.txt` 语义见 historical；新构建 07-F 复测 | d1887e4 |
| W-25 | Windows 敏感剪贴板标记 | `CanIncludeInClipboardHistory=0` / `ExcludeClipboardContentFromMonitorProcessing` → 跳过；`=1` 仍捕获 | 待填（`ClipboardService` 原逻辑） | 用 Win32 标记格式写剪贴板 → 1.5 s 无新 clip；标记 1 → 捕获；之后普通复制恢复 | **未验证**（本轮未复测；0.1.0 QA 曾通过，代码未改；07-F 用新构建复跑） | d1887e4 |
| W-26 | Windows 安全回归（鉴权/来源/限流/媒体校验/畸形 JSON） | Bearer 64hex；401/403/404/405/413/429 错误码；`NetworkGuard` 只允许回环/私网/链路本地/100.64/10/ULA；媒体仅历史 image id；请求体 16 MiB；图片结构校验 | 待填（`IdentityEndpoints`/`ClipboardEndpoints` 保持 v1 逐字节兼容） | 重跑 `tests/e2e_smoke.py`/`tests/qa_protocol.py`（隔离实例、新构建）核对状态码/错误体/媒体/ETag | **未验证（本轮基线未复跑）**：历史 QA 0.1.0–0.1.4 覆盖；协议测试见 `tests/qa_protocol.py`、`tests/e2e_smoke.py`；07-F 必须复跑 | d1887e4 |
| W-27 | Windows 文件功能 | 旧 0.1.4 **无文件功能**：无侧栏“文件传输”页、无 8766、无文件凭据/任务/传输记录 | 待填（07-C：W8 占位页“文件传输将在后续版本启用”；07 不创建 SecureTransferHost/路由） | 旧版：核 R1.7 无 8766/无文件入口；新版：打开文件页只能看到占位、无发送/接收/进度/成功；数据目录无 transfers/security 新文件 | **不适用（旧基线）**：旧版无此功能；R1.7 无 8766。**新版未验证**（未实现） | d1887e4 |
| A-01 | Android 旧 APK 身份/静态 | 旧 APK 0.1.4/code5；debug 签名；权限仅 INTERNET/CAMERA(+androidx)；allowBackup=false、cleartext=true、`MainActivity` 带 SEND text/plain + image/*；`ClipImageProvider` exported | 待填（07-D/E：同包名/签名/权限策略保留） | `aapt2 badging/permissions`、`apksigner verify`、zip assets 哈希对比基线 locale | **通过**：E5 / `.tmp\phase07\baseline\README.md` §2（2FA693C8…、com.lanclip.app code5/0.1.4、minSdk26/targetSdk36、Android Debug 证书、286 key × 2 assets 与 d1887e4 原始字节一致） | d1887e4 |
| A-02 | Android 旧源码 JVM 单测 | 配对 URI/地址、locale 回退/一致性、LogStore 滚动、图片算法、敏感标记、有界读取等 | 待填（07-D 重构后仍须 JVM 单测） | 干净导出 d1887e4 → `gradlew testDebugUnitTest --offline` → 统计 XML | **通过**：8 类 38 例全过（0/0/0）；E4 | d1887e4 |
| A-03 | Android 配对（扫码） | 配对页扫码 `lanclip://pair?host&port&code&name`；相机权限；错码/限流/协议不符本地化 | 待填（`device/PairActivity`，新码兼容旧码） | 真机/模拟器：扫码→回填→配对成功；拒绝相机→手动回退；旧码仍可配对 | **未验证**：无真机/模拟器/AVD（`adb devices` 空；SDK 无 emulator）→ 仅 JVM PairLink 6 例 + 静态 | d1887e4 |
| A-04 | Android 手动配对 | 手输 host[:port] + 6 位码；`ServerAddress` 规范化；`POST /api/pair` 保存 token/deviceId/host/port | 待填（`DeviceFragment`/`PairActivity`） | 真机：手动输入→成功→主界面；错误码本地化 | **未验证**（无设备；协议级配对见 W-03 通过） | d1887e4 |
| A-05 | Android 文字同步（发送/复制） | 前台“发送手机剪贴板”读文字 → 压缩/限制 100k → `POST /api/clips`（clientId 幂等）→ 手机剪贴板读取；电脑内容点复制写剪贴板 | 待填（`clipboard/ClipboardFragment` + `ShareRouter`） | 真机：手机→PC 201 + PC 剪贴板；PC→手机长轮询出现并可复制；敏感标记不发送 | **未验证**（无设备；服务端协议级见 W-04/W-05/W-06；旧源码已有 SensitiveContent/ClipboardReader 逻辑） | d1887e4 |
| A-06 | Android 图片同步/复制 | 选图或分享图 → JPEG(q≈88)/PNG 最长边≤2560、≤10 MiB → base64 POST；PC 图 → 鉴权下载缓存 → `ClipData.newUri` + ClipImageProvider | 待填（`clipboard/ImageProcessor`、`MediaStore`、`ClipImageProvider`） | 真机：发图 201/尺寸正确、电脑剪贴板为图；复制电脑图 → 其他应用可粘贴；≥10 MiB 拒绝 | **未验证**（无设备；协议级见 W-06） | d1887e4 |
| A-07 | Android 历史列表/增量/滚动 | 初始 latest 50，incoming 新内容插入顶部；已向下滚动时提示“收到 N 条”；重复 id 去重；12 行截断、复制完整原文 | 待填（`ClipboardFragment`） | 真机：初始加载、长轮询增量、无重复、滚动/提示、复制完整 | **未验证**（无设备） | d1887e4 |
| A-08 | Android 分享入口 | `ACTION_SEND` text/plain + image/*（manifest）；已配对自动发，未配对暂存并引导配对；`onNewIntent` | 待填（`shell/ShareRouter`、`MainActivity` 保留 singleTop/intent-filter） | 真机：从相册/浏览器分享文本/图片到 LanClip → 自动发送；未配对提示 | **未验证**（无设备；静态 manifest 有过滤） | d1887e4 |
| A-09 | Android 语言切换 | 顶部语言 chip / 设置页切换；持久化 `lanclip_prefs.language`；`recreate()` 刷新 | 待填（`shell/MainActivity` 保留） | 真机：zh↔en 全界面切换并持久化；重建后当前 tab 保持 | **未验证**（无设备；JVM LocaleCatalog/LocaleFiles 通过） | d1887e4 |
| A-10 | Android 设置/断开 | `SettingsActivity`：设备名、语言、日志、断开（清配对回配对页）、关于安全；`PairActivity` 可重配 | 待填（`DeviceFragment`/`SettingsActivity`） | 真机：改名、切换语言、断开后回配对页、重新扫码 | **未验证**（无设备） | d1887e4 |
| A-11 | Android 前台会话/长轮询 | `onStart` 启动 SyncController：info→最新50→`after=cursor&wait=20`；`onStop` 停止/断开；退避 1–30 s；401→清配对回配对页 | 待填（`shell/ForegroundSession` + `clipboard/ClipboardSync`） | 真机：进前台同步、退后台停轮询、回前台恢复；单实例轮询；401 行为 | **未验证**（无设备）；服务端协议级 wait 行为历史 QA 覆盖（`tests/qa_protocol.py`），本轮未复跑 | d1887e4 |
| A-12 | Android 旋转/重建 | `configChanges=orientation|screenSize|…`；语言变化 `recreate()`；页面切换不重建连接（07-D 目标） | 待填（`MainActivity`+Fragment/ForegroundSession） | 真机：旋转、切语言重建、切 tab 后无重复任务/无重复轮询 | **未验证**（无设备；07-D 尚未实现） | d1887e4 |
| A-13 | Android 离线/断网恢复 | 断线退避重试、离线横幅、手动重试；`latestSeq<cursor` 重载；冷启动离线无历史 | 待填（`ForegroundSession`/`ClipboardSync`） | 真机：飞行模式/关电脑→离线提示→恢复后重连；无重复连接 | **未验证**（无设备；07-F 只有协议级断连/重连自测） | d1887e4 |
| A-14 | Android 旧数据加载 | `lanclip_prefs` 旧键 token/deviceId/host/port/语言/待分享；旧版升级后仍可读 | 待填（`Prefs` 只增不改，兼容旧键） | 真机：先用旧 APK 配对，覆盖安装新 APK → 免重配仍能同步 | **未验证**（无设备；不能覆盖用户手机） | d1887e4 |
| A-15 | Android 文件功能 | 旧 0.1.4 无文件页/无文件权限/无传输；新 07：底栏“文件”占位、无操作/无角标、不连 8766 | 待填（07-E：`transfer/TransferFragment` 占位；“文件传输将在后续版本启用”） | 真机/布局：点文件 tab 只看到占位、无发送/接收/进度/成功；无新权限/无传输记录 | **不适用（旧版）**；**新版未验证**（07-E 未实现） | d1887e4 |
| A-16 | Android 文本/图片分享与图片压缩 | 旧：`ClipboardReader` 敏感标记、URL/Intent/文本；`ImageProcessor` 压缩；`ClipImageProvider` 只读导出；`allowBackup=false` | 待填（原逻辑保留） | JVM 单测 + 静态：SensitiveContent 2、ImageMath 3、LimitedReader 7 等通过；真机路径未测 | **部分通过**：JVM 38/38；**未验证**：真机读取/粘贴/压缩 | d1887e4 |
| F-01 | 文件功能关闭（阶段 07 专项） | 旧版无文件服务；新 07 必须仍无 8766、无文件路由/凭据/任务/传输记录，文件页只占位 | 待填（`TransferModule` 关闭、`SecureTransferHost` 不创建） | 新构建：监听集合仅剪贴板端口；`/api/info` 无 capabilities/securePort（07 不启用）；`data\` 下无 `security\`、`transfers\`；切到文件页前后监听/连接数不变 | **未验证**（新构建未提供；旧基线 R1.7 已证无 8766） | d1887e4 |

## 5. 07-F 验证设计（等待新构建；脚本框架见 `tests/phase07/README.md`）

### 5.1 新旧互通四组合（真实二进制 / 模拟角色 / 未测边界）

| Windows | Android | 可执行方式（无 Android 设备） | 验收重点 | 当前状态 |
|---|---|---|---|---|
| 旧 | 旧 | **协议级已做**：旧 Windows 隔离实例 + 本 QA 的合成 Android 协议客户端（等价旧 Android v1 调用）；旧 APK 仅静态/JVM（无法运行） | 原始配对、文字/中文/emoji/图片、历史、幂等、回环、seq、重启后状态 | **协议级通过**：`run-07f-baseline.ps1` 15:47 运行 → `interop-matrix.py` **10/10**、`stress-protocol.py` 页面 100/100、文字 100/100（seq 1..100 连续、读回 100、有序、无重复、无 PC 回显）、断连重连 10/10，errors=0，剪贴板回读恢复；证据 `.tmp\phase07\logs\run-07f-old-baseline-20261219-154730\`。**真实旧 Android 客户端未测**（无设备/模拟器）；W-03～W-10、W-13、W-16～W-20 见 §2.1 |
| 新 | 旧 | 新 Windows 隔离构建（0.2.0-preview.1，16:13 跑）+ 旧 Android 协议行为（v1 请求形状；旧 APK 只带 v1 字段）→ 合成客户端驱动 | 旧 APK 已配对 token 升级后免重配；`/api/info` 仍兼容旧客户端；文字/图片/历史操作；旧客户端不因新字段/新协议升级失败 | **协议级通过**（§8：旧 0.1.4 配对 token+历史迁入新构建、旧 token 免重扫、`interop-matrix new-old` 10/10）；**真实旧 Android 客户端未测**（无设备/模拟器） |
| 旧 | 新 | 旧 Windows 基线实例（已有）+ 新 Android 协议行为（`protocol==1`、`/api/info` 无新字段时降级）→ 合成客户端；新 APK 静态（旧服务兼容） | 新 Android 连原服务；前台同步/长轮询；旧服务无 capabilities 时无文件能力提示；无需重扫 | **未测**（本轮未跑；无 Android 设备/模拟器；脚本 `interop-matrix.py --windows old --android-role new` 待跑；旧 Windows 只到 0.1.4 协议，新 APK 源码走查待补） |
| 新 | 新 | 两端真实二进制：Windows 新隔离实例 + 新 APK；**无 Android 设备/模拟器 → 无法真机跑**；只能新 Windows + 合成旧角色（协议级）+ 新 APK 静态/JVM | 双向剪贴板、导航切换持续同步（仅处理一次）、断开恢复、重复启动、重启保留、设置/语言、文件页关闭、无 8766/传输记录 | **未测（真机/导航/前后台）**；本轮仅新 Windows 侧（§8）+ 新 APK 静态/JVM/资产核对；不冒充通过 |

> 规则：**模拟客户端只证明对应协议行为，不替代真实双端互通结论**。无设备时“Android 真机 UI/导航/旋转/分享/前后台/复制 URI”一律标“未验证（无设备）”，不得合并写成通过。Android JVM 单测与协议级只能作为替代证据。

### 5.2 07-F 专项回归清单（新构建后执行）

| 项 | 方法 | 通过标准 | 当前状态 |
|---|---|---|---|
| 导航切换持续同步/不重复处理 | 新 Windows：在剪贴板/设备/文件页间往返 100 次同时持续发/收文字（合成）；观察监听/订阅/服务实例数量、seq 无重复、无回环；新 Android（有设备时）：3 tab 往返 | 服务/监听/订阅数不随切页增长；每条内容只产生 1 条 clip；无循环回传 | **待新构建**；脚本 `stress-protocol.py` 覆盖服务端侧（页面往返对协议层无影响）；UI 侧需新构建 + `tray-hide-restore`/nav 脚本 |
| 断网/恢复/重新进前台 | 协议级：中止在途长轮询/关闭本地连接后重连 10 次，断言无重复、cursor 正确；真实 Android 有设备时飞行模式/切后台；Windows 重启服务/网络变化用隔离实例 | 恢复后只建 1 条同步链路、无重复任务/重复历史；退后台停轮询 | **协议级脚本已备**（`stress-protocol.py --scenario reconnect`）；真机未测 |
| 重复启动 | 新 Windows 两次启动同 dataDir/port；窗口隐藏后恢复；监听不变 | 第二进程退出；单监听/单实例；恢复原窗口 | **待新构建**（复用 `baseline-windows.ps1` 的 R7–R9 逻辑或 `phase07-ui-stress.ps1` TBD） |
| 端口/文件变更 | 新构建运行前后：监听集合、`data\` 新文件、无 8766、无 `transfers`/`security`、无文件凭据；切文件页前后监听/连接数不变；设置改端口（新构建） | 仅剪贴板端口；文件相关零新增；改端口只影响剪贴板宿主 | **待新构建** |
| 压力：页面往返 100 | `stress-protocol.py --pages 100`（GET ping/info/clips 等） | 100/100 成功、无错误、无新增监听/线程异常 | 脚本已备；**可先在旧基线跑基线值**（见 §5.3） |
| 压力：连续文字 100 | `stress-protocol.py --texts 100`（含中文/emoji；POST→after 核对顺序/无重复） | 100 条全部 201、seq 连续、无丢失/重复、无回环；UI 不假死（新构建时另看 UIA 响应） | 脚本已备；旧基线值见 §5.3 |
| 压力：托盘隐藏/恢复 30 | 新构建：close→tray→启动恢复 ×30；每轮检查主窗可见性、托盘 HWND、GetRect、日志、监听 | 30/30 全通过、托盘 HWND 不变、无残留 | **待新构建**（参考 `tests\windows\test-tray-hwnd.ps1` 的 10 轮/T4 逻辑；新构建脚本待写/复用改造，避免其固定 `trayhwnd` 清理目录） |
| 压力：断网恢复 10 | `stress-protocol.py --reconnect 10`（协议级）；真机未测 | 10/10 恢复；无重复处理 | 脚本已备 |
| 压力：启停 10 | 新构建：隔离实例启动→ping→退出×10；核对残留 PID/端口/日志 | 10/10 退出干净、无残留、端口释放 | **待新构建**（参考 `baseline-windows.ps1` R1/R10；需新 exe 参数） |
| 压力：Android 前后台 20 | 真机/模拟器（当前无） | 20/20 暂停/恢复、无重复轮询 | **不可做：无设备/模拟器/AVD**；替代：源码走查 + JVM 单测 + 协议级 reconnect 10；标未测 |
| TaskbarCreated | 新构建：PostMessage `TaskbarCreated` 给托盘消息窗（不重启 Explorer）；真实 Explorer 重启**不做**（未经授权不重启用户桌面） | 托盘重新注册 confirmed、窗口保持隐藏、HWND 稳定 | **待新构建**（历史 `test-tray-hwnd` 有 1 次证据；本轮基线未复测） |
| 真实鼠标托盘菜单/关闭框 | 需真实鼠标（或经授权 UIA/坐标）；本环境 CUA systemInput=false | 托盘右键菜单项、关闭框可点；不以 PostMessage 代替真实鼠标结论 | **未测**（仅 PostMessage SC_CLOSE + UIA/Win32 按钮；历史 05-R 有真实鼠标证据；本轮不声称） |

### 5.3 旧基线压力基线值（在旧 0.1.4 隔离实例上实测；新构建后对比）

> 运行：`pwsh -NoProfile -File tests\phase07\run-07f-baseline.ps1`（旧 0.1.4 隔离实例，seed 合成 token hash，`--minimized`，空闲端口 65402，2 个空闲端口/runRoot 用完即清）。
> 证据：`.tmp\phase07\logs\run-07f-old-baseline-20261219-154730\`（`stress-old-baseline.json/.log`、`interop-old-old.json/.log`、`applogs\`）。记录项：实际次数、开始/结束状态、错误、Windows 进程内存（WorkingSet/PrivateMemory）与线程数、历史条数/最新 seq、耗时。短期内存波动不代表泄漏。

| 场景 | 建议次数 | 旧基线实测 | 新构建（待填） |
|---|---:|---|---|
| 页面往返 | 100 | **100/100**，2.67 s，0 失败（每次 ping+info+clips；请求 `after` 检查等） | **100/100**，2.35 s（§8） |
| 连续文字 | 100 | **100/100**，3.64 s；seq=1..100 连续、读回 100、升序、无重复、无 PC 回显；历史 100 条、latestSeq=100；2.6 s 后无回显 | **100/100**，6.78 s；seq=6..105 连续、读回 100、有序、无重、无回显；另见 UI timer stall 6.89 s（§8.3） |
| 断网恢复（协议级） | 10 | **10/10**，6.15 s（每轮发起 wait=15 长轮询→0.35 s 后关闭 socket→随后普通 GET 200 且空）；服务端日志无异常 | **10/10**，6.27 s（§8） |
| 托盘隐藏与恢复 | 30 | 仅 1 轮通过（R8）；30 轮待新构建/脚本 | **未独立执行**（为让 root 重跑 T6 释放自建 PID；win-dev 最终 artifact `test-tray-hwnd` 33/33、`test-tray-registration` 41/41；本轮 P1.16 独立验证启动托盘确认/GetRect） |
| 启动与退出 | 10 | 仅 2 实例各 1 次（R10）；10 轮待新构建 | **未独立执行**（同上；P1 旧→新升级仅 1 次旧退出；win-dev 41/41 含关闭框/--minimized；建议后续补 10 轮脚本） |
| Android 前后台 | 20 | **不可做（无设备/模拟器/AVD）**；替代：协议级 reconnect 10/10 + JVM 38/38 + 源码走查 | **未测（无设备）**；新 APK JVM 12 类 66 例通过 + 静态核对（§8.4） |

进程采样（旧 0.1.4 实例，贯穿 stress 16.14 s）：WorkingSet 103.7 MB → 128.8 MB；Private 31.7 MB → 47.6 MB；线程 35 → 36；句柄 649 → 678。**仅为单次短期观察，不作泄漏结论**；新构建用同脚本对比（含内存/线程趋势，不要求完全持平）。
`interop-matrix.py`（old/old 协议级 Android 角色）**10/10**：ping protocol 1、info `capabilities=None securePort=None`（07 预期无文件能力）、中文+emoji 文本字段与剪贴板回读、同 clientId 重放 200、图片 48×32 与 media 字节一致、长轮询唤醒、2.6 s 无回显、history 升序含本次 clip。`interop-old-old.json` 的 `protocolLevelOnly=true`：**模拟客户端不等于真实 Android**。

### 5.4 需要 root / win-dev / android-dev 提供（07-F 开跑前）

1. **新 Windows 隔离构建**：完整目录/ZIP 路径、exe SHA-256、大小、FileVersion/ProductVersion、构建源码 SHA、是否含 07-B/C 新界面；确认 07 仍只监听剪贴板端口、无 8766/无文件凭据；给出可用于隔离启动的 `--data-dir/--port/--minimized` 参数行为是否不变。
2. **新 Android APK**：路径、SHA-256、大小、versionName/versionCode、签名（是否仍 debug/同签名兼容覆盖）、JVM 测试数、`android/README.md` 声明（真机/模拟器覆盖范围）。若提供可用模拟器/设备，说明如何连接（当前无 emulator/AVD，adb 空）。
3. **新构建的数据兼容说明**：旧 0.1.4 数据（本基线只含合成数据）可否直接启动加载；`history.json/seq.txt/devices.json/settings.json/media` 是否零 schema 变化；新增目录（若有）是否只增。
4. **UI 交互口径**：新界面的卡片/按钮是否暴露可访问名称（供 UIA 自动验证）；关闭框/设置/清空/文件占位页的按钮文案（中英）与初始默认；是否需要为 07-F 写新的 UIA 脚本（本 QA 可做）。
5. **窗口/测试安排**：新构建隔离实例可占用的空闲端口、是否允许在测试时段独占系统剪贴板（会改写，需快照+恢复；建议先确认剪贴板不是重要内容！本轮已发生一次恢复事故）；不要批准重启 Explorer/写 Run 键/改 ACL。
6. 共享 `locale` 是否最终冻结（07-C/E 可能仍需增 key）；Android-dev 重建 APK 后 `assets` 须与根 `locale` 原始字节一致（本轮旧 APK 已核对一致）。

## 6. 未验证 / 不适用 / 限制（汇总）

- **无 Android 真机/模拟器/AVD**：Android 全部 UI/交互/相机扫码/分享/粘贴/系统剪贴板/前后台/旋转/升级安装均未验证；仅 JVM 单测 38/38、APK 静态、协议级模拟。
- **旧 Windows 未验证项**：点卡片回写（自绘控件不可 UIA 定位，脚本限制，非产品失败）、PC 图片捕获、敏感剪贴板标记、改端口/回滚、TaskbarCreated、真实鼠标托盘菜单、真实登录自启、安全/限流/来源限制复跑（历史 QA 证据，本轮未复跑）、`最小化到任务栏` 分支、30 轮托盘/10 轮启停、公网源 IP 403（无法从本机公网源发起，仅静态核对）。
- **新实现相关**：07-B/C/D/E 尚未实现，新界面/导航/文件占位/会话重构相关行全部为“待填/未验证”；07-F 四组合仅“旧/旧”协议级已做，其余待新构建/设备。
- **测试环境限制**：UIA 仅 pwsh 7；模态对话框由 UIA Invoke 打开会阻塞 provider（本脚本改用 Win32 子窗 + BM_CLICK + ValuePattern）；自绘控件无 UIA 节点；`systemInput=false` 不做真实鼠标/键盘输入；不重启 Explorer；不改真实 Run/ACL/防火墙。
- **事故**：见 §2 / `clipboard-incident.md`（原 657 字符剪贴板文本丢失）。此后脚本已加固；后续触碰剪贴板的 07-F 也必须先快照并确认。

## 7. 证据/脚本索引

- `tests\phase07\baseline-windows.ps1`：旧 Windows 72 项基线（隔离、自建 PID/目录、剪贴板快照+三重恢复）。
- `tests\phase07\uia-invoke.ps1`：异步 UIA Invoke 子进程（清空历史 Hyperlink 等）。
- `tests\phase07\interop-matrix.py`：07-F 协议级 Android 角色矩阵脚本（`--windows old|new --android-role old|new`；支持 pair-code 或 token；待新构建/新 APK 时用）。
- `tests\phase07\stress-protocol.py`：07-F 协议级压力脚本（页面往返/连续文字/断网重连；记录耗时、状态、Windows 进程内存/线程）。
- `tests\phase07\run-07f-baseline.ps1`：启动旧基线（seed 合成 token、`--minimized`）→ interop + stress → 只杀自建 PID/清自建 runRoot；old/old 已跑（证据 `logs\run-07f-old-baseline-20261219-154730\`）。
- `tests\phase07\README.md`：07-F 运行手册、参数、当前可做/不可做与占位。
- 基线证据：`.tmp\phase07\baseline\logs\baseline-windows-20261219-153353\`、`.tmp\phase07\baseline\logs\probe-*.log`、`.tmp\phase07\baseline\logs\android-baseline-tests-summary.txt`、`.tmp\phase07\baseline\README.md`、`manifest.json`、`environment.txt`、`clipboard-incident.md`。
- 探针脚本（一次性，保留参考）：`tests\phase07\probe-uia.ps1`、`probe-dialog.ps1`、`probe-link.ps1`、`probe-link2.ps1`、`probe-settings.ps1`。
- 旧实现源码位置（只读走查）：`windows\Program.cs`（单实例/`--minimized`）、`windows\UI\MainForm.cs`（组合根/页面/关闭框/语言/设置回调）、`windows\UI\TrayIconHost.cs`+`windows\Core\TraySupport.cs`、`windows\Core\{ClipServer,HistoryStore,PairingService,DeviceStore,AppPaths,AppSettings,Logs,L10n,Models,Network}.cs`、`windows\Services\{ClipboardService,ImageUtil,AutoStart}.cs`、`windows\UI\{SettingsDialog,LogsDialog,ClipCard,DeviceRow,AppDialog,ChoiceDialog,Theme}.cs`；Android `android\app\src\main\java\com\lanclip\app\*` 与 `android\app\src\main\AndroidManifest.xml`。

## 8. 07-F 实测结果 — 新 Windows 0.2.0-preview.1（2026-12-19 16:13–16:25，qa-reviewer 独立验证）

> 对象：`%LOCALAPPDATA%\LanClipTrayAB\phase07\win-dev\artifact`（win-dev 最终隔离构建；我复制到自建 runRoot 的 `app-new` 再启动，未用 win-dev 的合成数据/令牌）。
> 证据：`.tmp\phase07\logs\run-07f-new-20261219-161334\`（`transcript.log` 40 PASS / 1 FAIL、`interop-new-old.json/.log`、`stress-new.json/.log`、`uia-snapshots.txt`、`applogs-final/`、`history.json`（115 条）、`diagnosis.md`）；探针 `probe-new-ui.log`、`probe-new-devices.log`、`probe-new-nav*.log`。
> 脚本：`tests\phase07\verify-07f-new-windows.ps1`（新）；`tests\phase07\interop-matrix.py`、`stress-protocol.py`（复用）。**全部为隔离 runRoot/空闲端口/合成数据；只停自建 PID；剪贴板先快照，中断后已恢复并回读一致（原 58 字符文本，equal=True，无丢失）。**

### 8.1 新构建身份 / 环境

- `LanClip.exe` 230,400 B SHA-256 `BDFE45679566CB43DE5FE54EB9DF56D9259A841DDD12FEC48872F29FB5CDBE08`；`LanClip.dll` 493,568 B `F3E47622D63FA3D603A2D5005EB0AC87FDB63488B9A0B366F51FFCFDE8D541AE` → 与 win-dev RUN-MANIFEST 一致。
- FileVersion `0.2.0.1`；ProductVersion `0.2.0-preview.1+d1887e4086545ecdaa3d973183925aa1d0b15833`；`/api/ping` → `{"ok":true,"app":"LanClip","protocol":1,"version":"0.2.0-preview.1",...}`。
- 无真机/模拟器（沿用 §1 环境事实）。探针 `probe-new-ui.log`：新 Signal Paper 窗口标题仍为 `LanClip · 局域网剪贴板`，侧栏按钮（fresh data 状态）为 `[Button] 剪贴板/文件传输/设备/设置/日志`，含 `发送当前剪贴板`、`界面语言`、`管理设备`、`去配对`。

### 8.2 已通过项（新 Windows，真实进程 + 合成 Android 协议角色）

| 项 | 结果 | 证据摘要 |
|---|---|---|
| 旧 0.1.4 配对 + 1 条旧历史 → 新 0.2.0 同一 dataDir 升级 | **通过** | P1（旧 0.1.4 UIA 读码配对 `QA-07F-OldPhone`、写 `QA-07F-OLD-HISTORY-中文😀` seq=1、旧关闭框退出；新构建同 dataDir 启动）。旧 token 直接 `/api/info` 200、同 deviceId/deviceName；旧 text clip 读回 text/sha256/source 正确；`devices.json` tokenHash 不变；`seq.txt` 保留；`/api/info` 无 capabilities/securePort；`/api/pair` 错码 → 400 invalid_code |
| 新构建 → 旧端协议兼容（协议级模拟旧 Android 角色） | **通过 10/10** | `interop-matrix.py --label new-old --windows new --android-role old --check-clipboard`（16:13:49–54）：ping protocol 1、info 无新字段、中文+emoji 文本/剪贴板、clientId 重放 200、图片 48×32/media 字节、长轮询唤醒、2.6 s 无回显、history 升序；`capabilities=None securePort=None`。**模拟客户端，非真实 Android** |
| 压力：页面往返 100 | **通过 100/100**（2.35 s，0 失败） | `stress-new.json` |
| 压力：连续文字 100 | **通过 100/100**（6.78 s）：seq 6..105 连续、读回 100、升序、无重复、无 PC 回显；`latestSeq=105` | `stress-new.json`/`stress-new.log`、`history.json` |
| 压力：断连重连 10（关闭在途 wait=15 长轮询） | **通过 10/10**（6.27 s），0 errors；之后进程健康 | `stress-new.json` |
| 进程内存/线程（stress 前后） | WS 112.9→126.7 MB；Private 34.4→43.4 MB；线程 35→36；句柄 663→680（16.1 s 单次观察，不作泄漏结论） | `stress-new.json` `processBefore/After` |
| 端口：仅 1 个剪贴板监听，无 8766 | **通过** | `--port 55032`；P1.17/P4.1：`Get-PidListenPorts(pid)` = 55032 仅此一个；pid 未监听 8766 |
| 文件功能关闭：无路由/无凭据/无数据 | **通过** | P4.2：`GET /api/transfer/v1/health`、`GET /api/files`、`POST /api/transfer/v1/sessions` 均 **404**；`/api/info` keys 仅 `ok,serverName,version,protocol,latestSeq,deviceId,deviceName`；P4.5/P7.3：数据目录只有 `history.json, seq.txt, devices.json, settings.json, media/ (1 png), logs/{app,server,clipboard}.log`，无 `transfers/`、`security/`、`transfer.log`、`.part/.key/.pem` |
| 单进程单服务/单监听（压力+交互后） | **通过** | P4.4（新进程日志段）：`LAN service listening`=1、`clipboard message window created`=1、`tray message window created`=1、`clipboard format listener registered`=1；P1.16 托盘 `GetRect=S_OK`、`systemRegistration=Confirmed`、`self=Medium` |
| 新界面无旧单页元素 | **通过** | UIA 快照无 `连接手机`/`手机能访问的地址`；存在侧栏 `剪贴板/文件传输/设备/设置/日志` 名称（角色问题见 §8.3） |

### 8.3 未完成 / 断言失败 / 新发现（必须与“通过”分开看）

1. **P1.14 自动断言 FAIL（UIA 角色，不是功能失败）**：同一最终 artifact——**fresh data（0 clip）** 探针中侧栏为 `[Button]`（且 PostClick 导航成功，app.log `navigate: page=devices; ... services untouched`）；但在**旧数据升级（1 clip）** 的 P1 快照与 **115 clip 副本** 探针中，侧栏同名项变成 **`[Pane]`**（仍带 hwnd），UIA 树只有 14 元素（无 TitleBar/系统按钮）。脚本 `Click-UiaButton` 只按 `ControlType.Button` 查找，因此在带历史数据状态下 100 次导航循环全部超时（约 9 分钟）：`navigate:` 日志 **0** 条（未发生导航），期间只按计划发了 10 条 `QA-07F-NAV-*`（seq 107..115，全部 source=phone、各出现一次、无重复）。**结论：100 次导航持续同步未完成独立验证；不是“导航后服务被重建”的证据，也不是导航功能坏了的定论。** 需 win-dev 复现 UIA 角色差异（fresh vs 带 history 启动）并确认是否与窗口激活/前台或 WinForms 可访问性回退有关；若恒为 Pane，QA 可按名+任意类型+hwnd 再 PostClick。请勿把本项当作通过。
2. **`UI timer stalled for 6890ms`（新构建性能观察，P2 候选，待 win-dev 判断）**：`applogs-final\app.log` 16:14:04.883 `[WARN] UI timer stalled for 6890ms`，恰在 stress 的 100 条连续手机文字（6.78 s，每次还写剪贴板）窗口内（仅 1 次）。是否符合 07-B“网络/磁盘/图片处理不得长时间阻塞界面线程”请 win-dev 评估；建议对 `ClipAdded` 刷新做批量/节流或增量插入，并用 `stress-protocol.py` 复跑对比 app.log。旧基线无此 watchdog 日志，不能直接对照。
3. **`seq 106 source=pc` 是测试脚本的外部剪贴板恢复被捕获**（文本 = 旧 `QA-07F-OLD-HISTORY-中文😀`），不是手机回环：interop 结束时 PowerShell 恢复剪贴板 >15 s 后被新构建视为普通 PC 复制；旧 0.1.4 语义相同。07-F 判“回环”时须排除测试脚本的恢复写；或把外部恢复放到实例停止后。
4. **未独立执行 P6**：关闭框→最小化托盘→再次启动恢复、10 次退出/重启循环。原因：先按 root 协调释放了自建 PID 3112（root 重跑 T6 需托盘图标不被占），随后避免再占托盘图标冲突而收尾；替代证据：`probe-new-devices.log` 看到新关闭框（标题 `关闭 LanClip`）与按钮 `最小化到任务栏/最小化到托盘/退出程序/取消`（UIA 可访问）；P1.16 独立验证启动托盘确认/GetRect/Medium；win-dev 最终 artifact `test-tray-hwnd.ps1` 33/33、`test-tray-registration.ps1` 41/41。**10 次启停/托盘循环仍建议补测**（可复用 `verify-07f-new-windows.ps1` P6，把 UIA 查找改成按名+任意类型，或换 fresh 数据）。另外为避免再次占托盘，本轮未做 `--minimized` 复测。
5. 新 UI 配对码/设备行/历史卡片是自绘内容，UIA 不暴露（`probe-new-devices.log`：设备页只有 `Image 配对二维码`、`换一个`、`复制地址`、`ComboBox 电脑地址`）；“从新 UI 读码再配对”未做端到端（旧 token 升级 + `POST /api/pair` 错码 400 + win-dev 换码/复制地址冒烟为替代）。历史点卡片回写仍同 W-12 无法 UIA 自动验证。
6. 剪贴板事故复核：本轮运行前 58 字符文本快照 → 中断后恢复并回读 `equal=True`，**无丢失**；脚本中断时 finally 未执行，由我手工用 runRoot 快照恢复。加固版脚本仍需“快照落盘+回读”；大规模批量写剪贴板的压力测试最好把外部恢复放到实例退出后，避免产生额外 PC clip。

### 8.4 新 Android APK 0.2.0-preview.1（静态 / JVM；无设备）

| 项 | 结果 |
|---|---|
| 文件 | `android\build\outputs\LanClip-android.apk`（与 `%LOCALAPPDATA%\LanClipTrayAB\phase07\android\LanClip-android-0.2.0-preview.1.apk` 同哈希）8,603,620 B；SHA-256 `505E237A839E4CFCC9053EFE17F49F31993184F9B2B96230BA9443C5D71546D7`；与记录 `SHA256SUMS.txt` 一致 |
| 版本/包名 | `com.lanclip.app` versionCode **6** / versionName **0.2.0-preview.1**；minSdk 26 / targetSdk 36；compileSdk 37.1（build-info） |
| 签名 | V2，`CN=Android Debug`，证书 SHA-256 `9699026f…`（与旧 0.1.4 同签名 → 同包名可覆盖安装；仅隔离测试设备/模拟器才可装，用户主力手机未安装） |
| 权限 | `INTERNET`、`CAMERA` + androidx 自动 `…DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`；无存储/通知/后台新权限 |
| Manifest | `allowBackup=false`、`usesCleartextTraffic=true`；导出的 Activity/Provider 结构与旧版一致（Pair/Main + ClipImageProvider exported=true、FileProvider exported=false；本轮未做完整逐项 audit，沿用旧基线核对） |
| JVM 单测 | `android\app\build\test-results\testDebugUnitTest`：**12 类 / 66 例，0 failures / 0 errors / 0 skipped**（ClipboardHistoryTest 9、ClipTest 4、FilesPlaceholderStateTest 4、ForegroundPolicyTest 9、ImageMathTest 3、LimitedReaderTest 7、LocaleCatalogTest 8、LocaleFilesTest 3、LogStoreTest 5、PairLinkTest 6、SensitiveContentTest 2、ShellNavigationTest 6）；未重跑 Gradle（读现有结果 XML） |
| 共享 locale 资产 | **已解决（16:27 重建）**：冻结共享 locale 后重建 APK（SHA-256 505E237A839E4CFCC9053EFE17F49F31993184F9B2B96230BA9443C5D71546D7，8,603,620 B）；根 locale/zh.json（28,688 B ee7dfed…）与 APK ssets/zh.json 逐字节一致；根 locale/en.json（28,668 B 9b6b86d5…）与 APK ssets/en.json 逐字节一致；417/417 keys。重建后 build+JVM 通过（12 类 66 例）。 |
| 无设备项 | 新 UI/导航/底栏/文件占位/设备/设置/扫码/分享/前后台/旋转/覆盖升级均**未验证**（`adb devices` 空、无 emulator/AVD；不安装 emulator） |

### 8.5 07-G 截图（只读核对，未改 `07-visual-comparison.md`）

- `docs\roadmap\evidence\phase07\windows\` 现有 **21 张**真实程序 PNG（w1-clipboard*.png、w2-devices*.png、w8-files*.png、settings*.png、logs*.png、tray-menu.png；含 100/150 缩放与英文）。按 root 约定由 root 负责截图表与脱敏；**我未打开/恢复原图、未改 `07-visual-comparison.md`**。列在此仅作 07-G 证据存在性记录；具体逐图对照见 root 更新后的 `07-visual-comparison.md`。
- 本轮独立验证未重新截图；新构建新界面行为证据主要为 UIA 快照/日志/协议结果。

### 8.6 待补（后续可做，按优先级）

1. 修 `verify-07f-new-windows.ps1` 的 P5：按名+任意类型找侧栏元素并用其 hwnd PostClick（或修 UIA 角色后重跑）；重跑 100 次导航 + 持续同步（确认 `navigate:` 计数≈100、services untouched、10 条文本各一次、无重复/回环）。建议先用 fresh/小历史实例确认，再在带历史数据实例复现 UIA 角色差异。
2. 补 P6：`--minimized`、关闭框→最小化托盘→恢复、10 次退出/重启循环（fresh 数据、避开与 root T6 同时占托盘；或等 root T6 结束后）。
3. win-dev 评估并修复/解释 `UI timer stalled for 6890ms`（100 条连续文本突发）。
4. ~~重建 Android APK 对齐 en.json~~ → **已解决**：root 于 16:27 冻结 locale 后重建 APK（505E237A…），assets zh/en 与根 locale 逐字节一致（见 §8.4）；%LOCALAPPDATA%\LanClipTrayAB\phase07\android\ 隔离副本与 SHA256SUMS/build-info 已同步为新 APK。
5. 旧 Windows ↔ 新 Android 协议级矩阵（old Windows + 模拟 new Android role）与（若有设备/模拟器）真机新新互通。

## 9. R1-1 剪贴板测试隔离（2026-12-19 16:50；qa-reviewer；P1 先行项，已完成）

> 依据 `docs/LanClip-07-R1-review-plan.md` §1 / `docs/roadmap/07-r1-rework-plan.md` R1-1。**默认模式不访问日常桌面系统剪贴板；不快照；不恢复；不启动旧程序；不落盘真实快照。**
> 验证：`pwsh -NoProfile -File tests\phase07\verify-r1-1-safe-defaults.ps1` → runId `r1-1-safe-defaults-20261219-170017`，**30 PASS / 0 FAIL**；guard `osClipboardCalls=0; snapshots=0`，runner 自身 `osReads=0 osWrites=0 osRestores=0 snapshots=0`。证据 `.tmp\phase07\logs\r1-1-safe-defaults-20261219-170017\`。完整审计表/说明见 `tests\phase07\README.md`「R1-1 剪贴板测试隔离」。
> 本轮只改 `tests/phase07/**`（新增 guard/selftest/runner/fixture/3 个新 probe 等）与本矩阵/README；**未改应用源码、截图、07-visual-comparison、HANDOFF/CHANGELOG/README**；未 commit/push；**未运行任何旧基线/压力/互通真实脚本**（只运行默认 SKIP 入口与不触剪贴板的 selftest）。

### 9.1 入口审计（静态；修复前行号对应 e12309e 工作副本）

| 入口 | 启动真实程序 | 系统剪贴板路径（修复前） | 修复后默认模式 |
|---|---|---|---|
| `baseline-windows.ps1` | 旧 0.1.4 | L333–343 文本快照→`clipboard-snapshot.b64`；L76–93 直接 Clipboard helper（文本/图片 STA）；L345–356 三重回退恢复；L725–738 finally 恢复；R3 POST `/api/clips` 触发旧服务写剪贴板 | **SKIP（启动/复制/建 runRoot 前）**；快照/恢复/raw helper 全部移除→guard 包装；无 sentinel 写入默认路径 |
| `verify-07f-new-windows.ps1` | 旧 0.1.4 + 新 0.2.0 | L198–203 文本快照；L71–95 helper+Restore（L87–95）；L466–472 finally 恢复；P1a 旧程序/旧 POST；P2/P3 调 interop/stress；interop `--check-clipboard` 读剪贴板 | **SKIP**；删除快照/恢复/raw helper；`--pages`→`--protocol-polls`；旧程序步骤仅独立会话 |
| `run-07f-baseline.ps1` | 旧 0.1.4 | 启动旧程序 + interop/stress POST→旧服务写剪贴板 | **SKIP**；`--protocol-polls` |
| `stress-protocol.py` | 否（对运行实例） | `clipboard_get_text`/`set_clipboard_text` 快照/恢复；POST `/api/clips`→服务端写剪贴板；`pages` 命名误导 | **SKIP（不读 token/不发请求）**；删快照/恢复；`pages`→**`protocol_polls`**（`--protocol-polls`；`--pages` 废弃别名+提示） |
| `interop-matrix.py` | 否 | `clipboard_get_text`/`set_clipboard_text` 快照/恢复；`--check-clipboard` 读剪贴板；POST `/api/clips` | **SKIP**；删快照/恢复；`--check-clipboard` 仅独立会话；`--android-role` 明确协议模拟 |
| `probe-uia/dialog/link/link2/settings.ps1` | 旧 0.1.4 | 脚本无直接调用；旧程序 listener 事件可读系统剪贴板 | **SKIP（启动前）** |
| `probe-new-ui/devices/nav.ps1` | 新 0.2.0 | 脚本无直接调用；新程序 listener | **SKIP（启动前；待安全接缝）** |
| `uia-invoke.ps1` | 否（UIA helper） | 无 | 不设 gate；静态扫描含它 0 命中 |
| `clipboard-safety.ps1`（新） | — | 唯一 raw OS 剪贴板 PS 模块；默认 throw `CLIPBOARD_GUARD_DENIED` + 计数、**不调 OS**；仅 isolated-session+VM 可达 backend | 默认 deny |
| `clipboard_gateway.py`（新） | — | 唯一 Python OS backend（lazy，仅 isolated）；默认 deny；`InMemoryClipboard` 替身 + `decide_restore` 永不盲写 | 默认 deny；18 selftest |
| `test_clipboard_safety.py`（新） | — | 无 OS；18 用例 | PASS |
| `verify-r1-1-safe-defaults.ps1`（新） | 否 | 无 OS；tripwire+默认入口+负向对照+白名单 | 30/30 PASS |
| `fixtures/negative-control/rogue-clipboard.ps1`（新） | — | 故意 raw `Get-Clipboard`/`Set-Clipboard`/`[Windows.Forms.Clipboard]`；**永不执行** | 被 tripwire 命中 5 模式（预期） |

### 9.2 修复与负向对照

1. **默认安全 gate**：14 个入口默认在启动/复制/建目录/读 token/联网/剪贴板调用之前输出 `SKIP <entry> : <reason>` + `CLIPBOARD_GUARD: safeMode=True; osClipboardCalls=0; ... snapshots=0; deniedAttempts=0`，exit 0。旧程序只允许独立会话/VM；新程序需安全接缝（本轮静态检查源码尚无 `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD`；win-dev 正在实现 → 未就绪，**新程序真实运行也 SKIP**）；`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` 单独**不授权**测试进程读剪贴板（S3.2）。
2. **取消全部真实快照/恢复**：删除文本快照、`clipboard-snapshot.b64`、`Restore-ClipboardText`、三重回退写回、`--no-clipboard-restore`；脚本无 snapshot writer（S5.4/S5.5），`.tmp/phase07/logs` 与 `tests/phase07` 无 `.b64`/snapshot 文件（S5.1）。
3. **证据白名单**：SKIP 记录仅 entry/status/reason/guard/timestamp；`--out` skip JSON 白名单字段；runner 断言证据目录无 history/devices/tokens/base64/snapshot/image 文件、日志无 Bearer token/快照引用/原始 text 字段（S5.2/S5.3）。
4. **命名**：`stress-protocol.py` `pages`→`protocol_polls` / `--protocol-polls`（`--pages` 仅废弃别名 + 提示“HTTP 轮询非页面导航”）；`verify-07f` 同步 `-ProtocolPolls`。
5. **负向对照 / 替身场景（18+）**：默认 gateway read/write/restore 全 `CLIPBOARD_GUARD_DENIED`、fake backend 调用 0、denied=3、osCalls=0；**未加 guard 的意外调用会抛异常并 FAIL**；seam-only 与 isolation-无-VM 均仍拒绝。内存替身覆盖：无文本 / 仅图片 / 文件列表 / 多格式(text+rich) / 读取异常必须失败 / 测试中用户复制新内容→恢复被拒且保留用户新内容（generation 校验）/ 恢复失败→失败不写 / 子进程退出→不写 / 不支持格式→不盲写 / 无快照→不写 / 仅文本未变化→可恢复；evidence_view 不含 raw/base64；非白名单 key 被拒。
6. **静态 tripwire 负向**：扫描 14 个入口 `Get-Clipboard`/`Set-Clipboard`/`Windows.Forms.Clipboard`/`clipboard_get_text`/`clipboard-snapshot` 等 0 命中；负向 fixture 命中 5 个模式（证明意外 raw 调用可被抓到）。

### 9.3 默认入口实测（安全模式；无真实剪贴板访问）

- 14 个默认入口（`baseline-windows.ps1`、`verify-07f-new-windows.ps1`、`run-07f-baseline.ps1`、8 个 probe、`stress-protocol.py`、`interop-matrix.py`）逐个执行 → **全部 exit 0 + `SKIP` + guard 全 0**；每次前后无新 `LanClip.exe`、无新 `qa-*` 目录（S4/S6.1）；Python selftest 18/18；PS 负向 caught=3/fake=0；无 snapshot 文件；runner 自身 0 OS 调用（S6.2）。
- **SKIP 清单（当前不可用，保持 SKIP，不得故意覆盖日常剪贴板验证）**：
  - 旧 0.1.4 全部真实运行（旧基线 72 项、旧→新升级 P1a、old/old 互通）——旧程序无法注入替身；仅独立测试会话/VM（当前无）。
  - 新 Windows 协议压力/互通/新 UI 真实运行（verify-07f P1b–P7、stress、interop、run-07f-baseline、probe-new-*）——`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD` 安全接缝尚未落地；就绪后仅对新程序启用并须断言接缝生效且无 OS 剪贴板读写、不读回系统剪贴板、无快照恢复。
  - 独立测试会话/VM 真实 E2E——当前仅日常桌面，无法 attest；`clipboard-safety.ps1` isolated backend 路径**未执行未验证**。
  - 真实剪贴板格式保留（图片/文件列表/富文本）——R1-1 起不再承诺快照/恢复；只在内存替身证明“拒绝盲写”。
- 事故记录保留：`.tmp/phase07/baseline/clipboard-incident.md`（2026-12-19 15:31，657 字符原剪贴板文本丢失）。报告/矩阵/证据无真实剪贴板正文/快照/令牌。

### 9.4 交接（R1-5 前置）

- 待 win-dev 落地安全接缝并给 **R1-5 稳定 UIA 选择器**（真实 Button 派生 + 稳定 AutomationId/Name + hwnd；按名+类型+hwnd/窗口归属，且每次点击后断言目标页独有控件/标题变化、0 次切换必须 FAIL）；先验证空历史/1 条/115 条定位，再跑 100 次真实页面往返（明确“往返=两次切换”并记录实际次数）、托盘隐藏恢复 30、启停 10、断网恢复 10（安全模式下，带 `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` + 遥测/日志；不与 win-dev/root 托盘测试同时占用图标）。
- 旧 Windows ↔ 新 Android、新↔新：无设备只能协议级/JVM/静态；真机项保持未测。
- 修复提交建议（由 root 汇总，qa 不 commit）：`test(phase07): R1-1 clipboard-safe defaults, gateway negative controls and SKIP gates`。

## 10. R1-5 导航 / 互通 / 稳定性 — after 构建（`artifact-after`）安全 seam 模式实测（2026-12-19 17:13–17:25；qa-reviewer）

> 构建：`%LOCALAPPDATA%\LanClipTrayAB\phase07\win-r1\artifact-after\` — exe `5E55D7521C2820DE3CD3E8CB5AD1B95CB1CD867F666FAF9DB3BBF497831D8F1C`、dll `F8E23D8666BC60E342E0A5D98E7C6F92B9C9B2DB31DCF6396A8E0D3CB5489876`、ProductVersion `0.2.0-preview.1+e12309e…`（**root 之后 bump preview.2/重建，哈希会变；本表不是最终包身份**）。
> 安全：`verify-r1-5-new-windows.ps1 -SeamMode` 只启新程序并注入 `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` + `LANCLIP_TEST_UI_TELEMETRY=1`；**POST 前先核对 seam 日志，缺则中止不发请求**；测试进程 0 次 OS 剪贴板调用、无快照/恢复；**不启动旧 0.1.4**；与 win-dev 协调了托盘时段（其 after 三轮 + tray suites 完成后 CLEAR，我 17:13–17:25 独占；win-dev tray suites：`test-tray-hwnd` 33/33、`test-tray-registration` 41/41，带 seam env）。完整说明/限制见 `tests\phase07\README.md`「R1-5」。
> 证据：`.tmp\phase07\logs\run-r1-5-after-1714\`、`run-r1-5-after-tray-1723\`、`run-r1-5-after-proto-1725\`（transcript/result/applogs/devices.masked/interop-seam/stress-seam）；runRoot 已清理、无 token/快照/历史副本。

| runId | 覆盖 | 结果 |
|---|---|---|
| `r1-5-after-1714` | S0；S1 0/1/115；**S2 100 往返=200 切换**；S3；S4 断连 10；S5 首试；S6 10；S7 | **17 PASS / 1 FAIL**：仅 S5 脚本日志计数断言失败（非 App 失败，见下）；其余全过 |
| `r1-5-after-tray-1723` | S0；**S5 托盘 30/30**；**S6 10/10**；S7 | **9 PASS / 0 FAIL**；runRoot 清理 |
| `r1-5-after-proto-1725` | S0；**S2.5 interop（seam）**；**S2.6 stress（seam）**；S4 10/10；S7 | **10 PASS / 0 FAIL**；runRoot 清理 |

### 10.1 导航 100 往返（S1/S2）— 通过

- **定义**：1 次往返 = 2 次真实切换（剪贴板→目标页→剪贴板）；前 50 次目标=文件传输，后 50 次=设备；共 **100 往返 = 200 次切换**；始页=剪贴板、末页=剪贴板。
- **选择器修复**：after 的侧栏 5 项为真实 `Button`：`Name`=本地化文本、`AutomationId`=`nav-clipboard`/`nav-files`/`nav-devices`/`nav-settings`/`nav-logs`、hwnd 非 0。脚本改为 **AutomationId 优先 + 本地化 Name + 侧栏几何 + hwnd**（兼容 Pane），从 RootElement 全树枚举（含 dialog）；**不依赖 ControlType.Button**。页面独有可访问标记：剪贴板=`发送当前剪贴板`（auto btn-send-current）；文件=`返回剪贴板`/`查看设备配对`；设备=`配对二维码`(pairing-qr)/`电脑地址`(combo-address)；不使用自绘标题或可滚动列表。**每次点击前页面≠目标页；点击后必须变为目标页，否则 FAIL；before==目标页不算切换**。
- **S1 定位自测**：0 / 1 / 115 条合成历史各 3 次切换（剪贴板→文件传输→设备→剪贴板）**全部 3/3 PASS**，每次 `navigate page=` 计数 +3；115 条 3/3 通过（after 上 115 点击不再 miss；artifact-before 曾有 1 次点击设备未切页，已由脚本 settle/降频+after 验证解决）。115 条 17:14:01→17:14:08（含启动/退出）。
- **S2 实测**：**200/200 次切换通过，0 失败；实际计数=200；telemetry `navigate page=` delta=200**；`failures=[]`。用时 17:14:11→17:18:49 ≈ **278 s**（≈1.39 s/往返，含每步 UIA 断言与 20 次 POST）；进度日志 `20/20 → … → 200/200`。
- **S3 持续同步**：每 5 轮 POST 1 条（共 20 条）；seq **2..21 连续**、20 条全 source=phone、无重、无 PC 回显；`server.log` `phone clip stored; OS clipboard apply suppressed by test seam`=**20/20**；无真实写剪贴板/监听器注册行。独立计数：app.log `LAN service listening on port`=1、`clipboard message window created`=1、`tray message window created`=1；clipboard.log `clipboard format listener skipped`=1；OS 监听该 PID=1 端口==port、PID 22536 不变。telemetry `tick gap_ms` 564 样本、**最大 516 ms**、`history_reload` 119（观察；1500 ms 阈值属 R1-3）；`bytes=112835`。

### 10.2 断连 / 托盘 / 启停（S4/S5/S6）— 通过（含一次脚本误报修正）

- **S4 断连恢复 10/10**（1714 与 1725）：每轮发起 `after=cur&wait=15` 长轮询→0.35 s 关 socket→普通 GET 200 且空；同 PID、1 listener、`LAN service listening` 仍 1。
- **S5 托盘隐藏恢复 30/30**（1723）：关闭框→`最小化到托盘`→主窗隐藏（`window hidden to tray` +1）→同 exe/data/port 二次启动→`activation request received from a second launch` +1 且主窗可见→二次进程退出；**tray HWND 0x14E07F0 不变、IsWindow、GetRect hr=0、同 PID 4864、listener 1**；`hiddenDelta=30, showDelta=30`。观察：handles 664→784（+120/30 轮）、threads 36→32、WS 115 MB。win-dev 用同一脚本在 `artifact-before`（seam+telemetry、无 R1-3 UI/nav 改动）跑 S5 30/30：handles 661→794（+133，~4.4/轮）、threads 36→36 → 同量级，**为既有“关闭框+ShowInTaskbar/HWND 重建”路径，非 R1-3 引入**；未继续归因、不称泄漏（证据 `.tmp\phase07\logs\run-r1-5-before-tray-handle\`、`win-r1-3/SUMMARY.md`）。
- **S5 首试 FAIL 说明（1714）**：脚本只计旧文案 `showing main window on request from a second launch`；after 一次恢复同时打 `activation request…` 与 `showing main window…` 两行（showDelta=2），断言 `showBefore+1` 永不成立→`shown=False` 并 break。日志显示 cycle1 已恢复（activation 行 + 新 mainHwnd）。改为只计 `activation request…` 后 1723 30/30。**非 App 缺陷**。
- **S6 退出/重开 10/10**（1714 与 1723）：`退出程序`→进程退出（`LanClip exit`+`process exit`）→端口释放→重开→ping 200、tray init、1 listener、`latestSeq` 保留、seam 仍生效。
- **S7**：最终退出/端口释放；数据目录仅 settings/devices/history/seq/media/logs（含 ui-telemetry.log），无 transfers/security/.part/.key/.pem/.crt；文件/传输路由 404、无 8766（S0.4）；测试进程 guard `osClipboardCalls=0; snapshots=0`。

### 10.3 协议矩阵（S2.5/S2.6，seam）— 通过（协议级，非真机）

- **新 Windows × 旧 Android 协议角色**：`interop-matrix.py --windows new --android-role old --seam-mode` → **9/9 已执行检查 PASS、0 FAIL**；第 10 项“读系统剪贴板回读”在 seam 下**故意省略**（不得读 OS 剪贴板）。**Android 角色为协议模拟，不是旧 APK 真机**。
- **stress seam**：protocol-polls **100/100**（1.9 s；纯 HTTP 读轮询，**不是页面导航**）；texts **100/100**（seq 5..104 连续、读回 100、有序、无重、无 PC 回显，1.38 s；seq 2..4 来自 interop）；reconnect **10/10**（6.13 s）；errors=0；POST 后 seam 证据仍满足。
- **四组合现状（R1-1 安全模式后）**：旧×旧 = 历史 §5.3/§8 证据，R1-1 起**默认 SKIP**（旧程序只能独立会话/VM，本轮未重跑）；新×旧 = 本次 **协议级 9/9**（旧 Android 角色模拟；真实旧 APK 未运行）；旧×新 = **未测**（旧 Windows 只能独立会话 + 无新 Android 真机；`--windows old --android-role new` 未跑）；新×新 = **未测**（无设备/emulator；Android R1-2 的 JVM/假服务不冒充真机）。
- **旧→新升级复验**：**未做（SKIP）** —— 需启动旧 0.1.4 写剪贴板；历史 §8 P1 升级证据保留为历史（旧构建 0.2.0-preview.1+e12309e 的旧数据升级），本轮 after 的升级路径未重跑、不冒充。

### 10.4 未测 / 待 final rebuild

- ~~最终 preview.2 ZIP/APK 同代码提交核对~~ → **已完成（§11）**：最终 preview.2（`0f33a5a`）包身份、ZIP 内 exe/dll 哈希、APK assets/locale/JVM、最终包全量 R1-5 冒烟（18/0）、W1/W8 截图均见 §11；`artifact-after`（F8E23D86…/5E55D752…，preview.1）保留为 R1 修复构建证据。
- **Android 真机/模拟器**：未测（无设备/AVD，未装 emulator、未覆盖日用手机）；新×新、旧×新真机均未测；Android R1-2 的 JVM/假服务证据另见 `android/PHASE07-R1-2-EVIDENCE.md`（未由本报告独立复跑）。
- **真实鼠标托盘右键/菜单 30 轮、`--minimized`**：本轮 S5 是关闭框→托盘→二次启动 30 轮（UIA/PostMessage）；托盘菜单/真实鼠标由 win-dev `test-tray-hwnd` 33/33、`test-tray-registration` 41/41（artifact-after、seam env）覆盖；未与我的 S5 同时运行。
- after 版上的设置/语言/清空历史/复制地址/点击历史卡片等交互未在 R1-5 重跑（历史/探针证据；不冒充）。R1-3 的 timer 阈值结论见 `docs/roadmap/evidence/phase07/win-r1-3/SUMMARY.md`（本报告只记 S2 观察 max tick gap 516 ms）。
- **S5 观察（已 A/B）**：after handles 664→784（+120/30 轮）；win-dev 在 artifact-before 跑同样 30 轮：661→794（+133，30/30 PASS）→ 既有关闭框/HWND 重建路径的既有行为，不是 R1-3 引入；未继续归因，不称泄漏（证据 `.tmp\phase07\logs\run-r1-5-before-tray-handle\`、`win-r1-3/SUMMARY.md`）。

## 11. 最终 preview.2 预览包冒烟 + 实际截图（2026-12-19 17:29–17:38；qa-reviewer）

> 构建提交 **`0f33a5a83d47cb9a16287b6f4161a89e508a8d41`**（release bump：preview.2 / Windows FileVersion 0.2.0.2 / Android versionCode 7）；文档提交晚于构建，**交付 HEAD 由 root 汇总**。预览包位于 `%LOCALAPPDATA%\LanClipTrayAB\phase07-r1\delivery\`（非仓库工作区，未安装/未部署）。
> 冒烟沿用 **安全 seam 模式**（`-SeamMode`：`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1`+`LANCLIP_TEST_UI_TELEMETRY=1`；POST 前核对 seam 日志；测试进程 0 OS 剪贴板调用、无快照/恢复；不启动旧 0.1.4）；与 win-dev 约定其不在时段内启动 LanClip/托盘；自建 runRoot，结束清理，无残留进程。

### 11.1 包身份（独立核对）

| 产物 | 大小 / 哈希 / 版本 |
|---|---|
| Windows 解压目录（冒烟 `-Artifact`） | `...\phase07-r1\delivery\windows\LanClip-0.2.0-preview.2-win-x64\` |
| `LanClip.exe` | 230,400 B；SHA-256 `7E4B0867343E354CB2911BA913D00605587A052CA7B96AD9922341A09353856B` |
| `LanClip.dll` | 507,392 B；SHA-256 `98A2F02C7674CB8693F2EF1103877CC3EBCFCEB87D369236888C6E6CFAE94B7B`；FileVersion **0.2.0.2**；ProductVersion **0.2.0-preview.2+0f33a5a83d47cb9a16287b6f4161a89e508a8d41** |
| Windows ZIP | 61,868,167 B；SHA-256 `63FC1CC1B8BCBFBC287C4D768AB36FBE31829B30703EB99FFD13DB55881BA255`；**ZIP 内 `LanClip.exe`/`LanClip.dll` 字节哈希 = 解压目录 = 上表**（zipfile 独立读回） |
| Android APK | `...\delivery\android\LanClip-android-0.2.0-preview.2.apk` = `android\build\outputs\LanClip-android.apk`；7,280,189 B；SHA-256 `F2D3D1235196D6B716288CC08E2D5D07A455901AF32A6A198EDF7D679DCB117C`；versionCode 7 / 0.2.0-preview.2（root/Android 记录；`aapt`/签名未由我独立复核） |
| APK 共享 locale | `assets/zh.json` 与根 `locale/zh.json` **逐字节一致**（29,746 B，sha 前缀 `2be2f471…`）；`assets/en.json` 与根 `locale/en.json` **逐字节一致**（29,800 B，`069ac8bf…`）→ 上一轮 preview.1 的 8 个 `windows.shell.devices.*` 英文差异已消失（R1-2 locale 变更后重建） |
| Android JVM 结果（读现有 XML） | `testDebugUnitTest`：**16 类 / 113 例 / 0 failures / 0 errors / 0 skipped**（R1-2 新增假服务/绑定用例；未由我重跑 Gradle；无设备/AVD → 真机项仍**未测**，不冒充） |

### 11.2 最终包 R1-5 冒烟 — runId `r1-5-final-1730`（18 PASS / 0 FAIL，424.3 s）

证据：`.tmp\phase07\logs\run-r1-5-final-1730\`（transcript.log、result.json、applogs/ 各 dataDir 的 app/server/clipboard/ui-telemetry 日志副本、devices.masked.json；**无 history/token/快照/图片**）；runRoot `qa-r1-5-final-1730` 已清理；控制台 `last-r1-5-final-console.log`。S0.1 断言为 root 在 `0f33a5a` 更新的 **preview.2 / 0.2.0.2**，通过；seam 证据（POST 前）`test seams active: suppressOsClipboard=True; uiTelemetry=True`、`clipboard format listener skipped…`、`osClipboardSuppressed=True`、无 listener registered/真实写剪贴板行。

- **S1 定位自测**：0 / 1 / 115 条合成历史各 3 次真实切换（剪贴板→文件传输→设备→剪贴板）**全部 3/3 PASS**，每数据集 `navigate page=` delta=3（115 条 17:30:14→17:30:21 约 7.1 s 含启动/退出）。
- **S2 100 次真实页面往返 = 200 次切换**：**200/200 通过、0 失败**；始页=剪贴板、末页=剪贴板；实际计数=200；telemetry `navigate page=` delta=**200**；`failures=[]`；17:30:25→17:35:13 ≈ **288 s**（含 20 次 POST 与每步页面独有标记断言）。
- **S3 同步/日志**：20 条合成手机文本（每 5 轮 1 条）→ seq **2..21 连续**、读回 20、全部 source=phone、无重、无 PC 回显；`server.log` seam suppressed **20/20**；无真实 listener/写剪贴板行；service-listening=1、clipboard-msg-window=1、tray-msg-window=1、listener-skip=1；OS 仅 1 监听端口（pid 10336 不变）；telemetry `tick gap_ms` 582 样本、**max 516 ms**、`history_reload` 120（观察；1500ms 阈值/R1-3 对比见 win-r1-3/SUMMARY，其 before/after 是 preview.1 artifact-before/after；本最终包只观察）。
- **S4 断连恢复**：10/10；同 PID、1 listener、service start 计数不变。
- **S5 托盘恢复 30/30**：tray HWND **0x5506B2（5572274）**全程不变+IsWindow+GetRect S_OK；hidden/show delta=30/30；同 PID；listener 1；handles 715→817（+102，与前次 after 664→784 / before 661→794 同量级，既有“关闭框+HWND 重建”路径，非 R1-3 引入）、threads 31→31。
- **S6 退出/重开 10/10**：端口释放、`latestSeq=21` 保留、1 listener、seam 仍生效；**S7** 最终退出/端口释放/数据目录无 transfers/security/.part；路由 404/无 8766（S0.4）；guard `osClipboardCalls=0; snapshots=0`。
- **最终包上未复跑**：S2.5 interop（新 Windows × 旧 Android 协议角色 9/9）与 S2.6 stress（protocol-polls 100/100、texts 100/100、reconnect 10/10）**已在 `artifact-after`（同修复代码、同 seam；dll F8E23D86…）通过**，最终 preview.2 只 bump 版本/重建、未在最终包重复跑这两项；旧 0.1.4/旧→新升级仍 **SKIP**；Android 真机/模拟器仍**未测**；真实鼠标托盘菜单/`--minimized` 未在最终包重跑（win-dev tray suites 在 artifact-after）。

### 11.3 最终包实际截图（W1 / W8；安全 seam + 合成数据）

| 文件 | 尺寸/大小/SHA-256 | 内容 |
|---|---|---|
| `docs\roadmap\evidence\phase07-r1\windows\w1-clipboard-preview2.png` | 1718×995；101,124 B；`1DBDF04FD8170462CE68F682D6D03DDAF598B2B68ED6D0E8DA49A2D465718E3C` | 最终 preview.2 **W1 剪贴板页**：4 条合成历史（3 条文字含中文/emoji + 1 张合成 640×360 抽象 PNG 图片卡片）；侧栏/底栏显示 `QA-PREVIEW2-PC`、`预览版 0.2.0-preview.2`；设备栏 `手机A/手机B`（离线，合成）；无真实 IP/令牌/用户名/桌面 |
| `docs\roadmap\evidence\phase07-r1\windows\w8-files-preview2.png` | 1718×995；71,752 B；`4D47262E7FA467A98FD0F00C80FF708A366877E4D94B4CB9D4267B60439C517D` | 最终 preview.2 **W8 文件传输占位页**：`NOT YET AVAILABLE · 暂未启用` / `文件传输将在后续版本启用` / `返回剪贴板` / `查看设备配对`；同样显示 `预览版 0.2.0-preview.2` |

- 采集：`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1`+`LANCLIP_TEST_UI_TELEMETRY=1`；启动**最终 delivery 目录的隔离副本**（自建 `qa-r1-5-shots-173731\app`；脚本先复制）；合成数据在 runRoot（4 条历史/2 设备/1 图片；`QA-PREVIEW2-PC`/`手机A`/`手机B`；tokenHash 为占位 hex，非真实）；`clipboard.log` 有 `clipboard format listener skipped`；**无 OS 剪贴板调用**。
- 抓取方式：`win-dev\tools\capture.ps1`（Win32 **PrintWindow flag=2**，仅捕获 LanClip 主窗 `hwnd=0x6B0844`，**非屏幕截图**；`printWindow=True`；`1718×995`）；W1→UIA PostClick `nav-files`→页面标记 `返回剪贴板` 出现后截 W8；日志 `.tmp\phase07\logs\capture-final-preview2.log`（脚本 `.tmp\phase07\capture-final-preview2.ps1` 为一次性采集脚本，未改源码）。**逐张目视核对**（read_image）：内容为最终版 UI、无桌面/任务栏/其他窗口/真实信息；W1 中 emoji 显示为系统字形（🌏/✅ 小图标），与 R1-0 截图观感一致。**未改原 21 张 R1-0 PNG、未恢复 W2 原图、未改 `07-visual-comparison.md`**；两图仅覆盖最终包 W1/W8，其余 19+2 张 R1-0 截图对应关系仍以 `07-visual-comparison.md` 为准（root 维护）。
- runRoot `qa-r1-5-shots-173731` 已清理；无自建 LanClip 进程残留。

### 11.4 最终状态（R1-5 结论）

**最终 preview.2 包上：S0/S1(0,1,115)/S2(100 往返=200 切换)/S3/S4(10)/S5(30)/S6(10)/S7 全 PASS（18/0）；W1/W8 真实运行截图已补（合成数据、仅窗口内容）。** 仍 **SKIP/未测**：旧 0.1.4 真实运行与旧→新升级（仅独立会话/VM）、Android 真机/模拟器与旧×新、真实鼠标托盘菜单/`--minimized` 在最终包（win-dev tray suites 于 artifact-after）、interop/stress 在最终包（artifact-after 通过，同代码同 seam）、以及 R1-4 安装器项（root/其他子任务范围）。交付 HEAD 与 final 文档索引由 root 汇总。


## 12. 剪贴板图片双击打开（Phase 07-R1 追加；preview.3，2026-12-21）

> 最终构建代码 `914c46b9dbd6e580c5cc3192d0cf592f05be2281`；Windows ZIP `CD1C7AC5…`（61,872,894 B）/ EXE `1692E0D7…` / DLL `B9FEC408…`（FileVersion 0.2.0.3 / preview.3）；Android APK `7A021764…`（7,280,445 B / code 8 / preview.3；仅 locale + 版本，Android UI 未改）。报告：`07-r1-image-open.md`。

| 验证 | 实际结果 | 证据/限制 |
|---|---|---|
| ImageOpenTarget 单测 | **通过**：`IntegrityRidTests` 63/63（+11） | 仅允许存在 PNG/JPEG 且位于 media 目录；文字/gif/缺失/外部/`..`/目录/非法/null 拒绝 |
| 最终 preview.3 包 `verify-image-open.ps1 -RunId final1` | **5/5 PASS**：single→`list_copy seq=2 via=click` 无查看器；image→`list_open seq=2 result=ok` + 真实默认查看器窗口 `c_5a17e0c0ffee0002.png`（Photos PID 不同于 app PID）；text/copy→无 `list_open`/无窗口；missing→`list_open seq=2 result=missing` 无窗口、app 仍运行 | `.tmp/phase07/logs/image-open-final1/`（本地；transcript/result/app/clipboard/telemetry）；隔离数据/端口 + 安全 seam；0 OS 剪贴板/无快照/无旧程序；默认无 -Artifact 只 SKIP |
| 最终包实际截图 | **已核对**：`evidence/phase07-r1-image-open/windows/w1-clipboard-preview3.png`（101,302 B，SHA `AA4A1610…`；图片卡显示“双击打开”，页脚 preview.3）；`w8-files-preview3.png`（71,668 B，SHA `4A1E9947…`） | PrintWindow 仅窗口内容；合成数据 `QA-PREVIEW3-PC`/手机A/B/合成图；无真实用户名/IP/令牌/桌面；逐张目视 |
| 构建/身份 | `dotnet build` 0 warnings/0 errors；ZIP 解压 exe 哈希与 ZIP 内一致；Android `aapt2` code 8/preview.3、assets zh/en 与根 locale 逐字节一致（428/428）、JVM 16 类 113 例 0 失败 | 首次 preview.3 build.gradle BOM 导致 Gradle 报错，已移除并 amend `914c46b` 后重建两产物；旧 preview.2/R1 证据保留不删 |
| **未测/限制** | **物理鼠标双击未自动化**（后台桌面不能可靠注入鼠标消息；用 opt-in handler seam 调真实 `OnMouseDoubleClick` 处理器 + 真实默认查看器打开/缺失路径验证）；真实用户首次点击仍会先复制同一图片（既有语义）；查看器依赖 Windows 文件关联（本机为 Photos）；Android 无双击打开改动/无真机；R1-1 safe-defaults 30/30 与 R1-5 200 切换/托盘/互通未在 preview.3 重跑（改动仅列表图片双击/提示与新增 opt-in seam） | 详见 `07-r1-image-open.md` §3/§5；不把 seam 验证写成物理鼠标测试 |
