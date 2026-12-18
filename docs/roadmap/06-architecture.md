# Phase 06：LanClip 模块化架构与文件传输方向设计（设计稿，未实现）

> 基线：仓库 `964d4be`（Phase 05 已合入）。源码 Windows/Android 0.1.4、协议 v1、Android versionCode 5；按 `docs/windows-tray-phase05.md`，已安装生产版仍是 0.1.3，0.1.4 仅隔离验证构建。
> 性质与标记：**本阶段只做设计，不改生产代码/资源/数据，不提交**。§1 为实际源码观察；§2 之后为提案。标记：**【现状】**观察行为、**【设计】**建议目标、**【建议值】**待 08/评审确认的默认值、**【待定】**需用户决策。界面原型与三套图标候选见并行交付物 `docs/design/phase-06/`（本文只定信息架构与落点）。**本文不替代 Phase 08 最终协议**：文件传输端点、字段、常量与状态码以 08 更新后的协议文档为准，避免两套协议。配套：`06-12-checklist.md`、`transfer-contract.md`、`docs/PROTOCOL.md`、`docs/windows-tray-phase05.md`。

## 0. 结论摘要

1. 剪贴板保留为第一模块，文件传输为第二模块；外壳装配共享服务与模块，**模块只做编译期注册**，不做动态插件、微服务或全量重写；技术栈保持 .NET 10 / WinForms / Kestrel 与 Java 17 / AndroidX / Material。
2. Windows：一个进程、一个 `ShellForm`、一个托盘宿主、一个 Kestrel 宿主。现有 HTTP 8765 与全部 v1 路由原样留给剪贴板；文件传输只开在独立 HTTPS 监听（建议 8766，不同路径不混跑）。任一模块/安全监听失败都不得阻断剪贴板。
3. Android：`MainActivity` 变为单 Activity 外壳 + 底部导航（剪贴板/文件/设备）；`ForegroundSession` 是进程内唯一连接宿主，统一管理前台生命周期、认证状态与两条独立循环。切页不启停连接，不新增后台 Service，不开放手机入站端口。
4. 数据兼容优先：`history.json`、`media\`、`seq.txt`、`devices.json`、`settings.json`、`lanclip-installed.flag`、日志名、安装目录、自启、包名/签名、配对 URI 全不动。**新状态不写进旧文件**（旧版整对象回写会丢弃未知字段）。新数据放 `data\transfers\`、`data\security\`，新增 `logs\transfer.log`。
5. 文件本体绝不进剪贴板历史、`history.json`、`media\`、`seq.txt`。Windows 接收默认存系统 Downloads 的 `LanClip` 子目录（可改），Android 存 SAF 用户选择位置；已保存文件不在应用数据目录内，不随更新、回滚、日志清理、清空历史、清理记录而删除。
6. 安全：文件、文件名、邀请、结果、文件凭据只走已固定服务端身份的 TLS；明文 HTTP 仅承载 v1 剪贴板。旧 v1 令牌不能访问文件路由、不能单独换文件凭据；旧端看不到文件能力；不静默降级、不做 TOFU、不接受变更后的证书。
7. 顺序：07 外壳与模块抽取（传输默认关闭）→ 08 协议与模拟客户端 → 09 手机→电脑 → 10 电脑→手机 → 11 多选/分享/图标 → 12 矩阵、升级、回滚。首版不承诺文件夹、PC↔PC、手机↔手机、后台常驻、跨重启续传、公网中转。

## 1. 现状：代码依赖与约束（观察到的代码）

### 1.1 Windows 实际依赖
| 文件（约行数） | 实际职责与依赖（观察） | 迁移含义 |
|---|---|---|
| `windows/Program.cs`（147） | 解析 `--data-dir/--port/--minimized/--no-elevate`；建 `AppPaths/Logs/SettingsStore/L10n`；按 DataDir 哈希建单实例互斥量与 `_show` 事件；`Application.Run(new MainForm(...))`；全局异常写日志 | 仍是唯一入口；装配移到 `AppHost`，此处只做进程引导 |
| `windows/UI/MainForm.cs`（2042） | **实际组合根 + 外壳 + 剪贴板页 + 设备/二维码页 + 托盘 + 生命周期**：构造 `DeviceStore/HistoryStore/PairingService/ClipboardService/ClipServer`（L124–128）；500 ms 计时器刷新设备/配对码/二维码；`WndProc` 分发 `WM_CLIPBOARDUPDATE`→`_clipboard.OnClipboardUpdate()`、`TaskbarCreated`、托盘回调；`OnLoad` 启服务；`OnFormClosed` 停服务（最多等 1 s）、保存设备、释放托盘；关闭框/最小化到托盘/`--minimized` | 最大重构风险点；拆外壳与页面时**先搬移、不改行为**；Phase 05 托盘确认、关闭框、恢复路径必须原样通过 |
| `windows/Core/ClipServer.cs`（631） | Kestrel 宿主 + 6 条路由 + 中间件（异常/局域网来源/访问日志/错误格式）+ Bearer 鉴权 + 配对 + 剪贴板幂等 + 历史/剪贴板写入，全在一个类；依赖 `DeviceStore/HistoryStore/PairingService/ClipboardService/settings` | 拆为 `EndpointHost` + 共享身份路由 + `ClipboardEndpoints` + `TransferEndpoints`；v1 响应形状、状态码、错误码必须逐字节兼容 |
| `windows/Core/DeviceStore.cs`（169） | `devices.json` 列表；`Create` 生成 64 位十六进制 token，仅存 SHA-256；`Authenticate` 固定时间比较；在线状态来自内存 `_runtimeSeen`（仅鉴权成功时更新，重启清零）；`GetViews(35s)`；**无撤销/重命名/删除** | 保留格式与哈希方案；新增撤销、事件、独立安全绑定存储（不能加字段进 `devices.json`） |
| `windows/Core/PairingService.cs`（139） | 6 位码仅内存；TTL 600 s；配对成功/过期/手动轮换；按来源 IP 计失败，60 s 内 5 次→封 60 s；从不记录配对码 | 保留 v1 语义；安全启用票据是新增一次性机制，不能削弱原轮换与限流 |
| `windows/Core/HistoryStore.cs`（488） | 内存列表 + `history.json`（`nextSeq`+`clips`）+ `seq.txt` 高水位 + `media\`；最多 200 条，裁剪时删对应媒体；`QueryAsync` 长轮询；事件 `ClipAdded/Cleared/PersistenceError`；`AddText/AddImage` 持久化 `clientId/deviceId` | 留在剪贴板模块；`seq.txt` 只服务剪贴板；文件模块不得读写这些文件 |
| `windows/Services/ClipboardService.cs`（535） | 读写剪贴板；时间窗+指纹抑制回环；敏感剪贴板标记跳过；`ApplyFromRemoteAsync` 切回 UI 线程；写前检查 `MaxTextChars`；`Notice` 事件；依赖 `Control` 与 `HistoryStore` | 留在剪贴板模块；消息分发改由外壳消息通道转发，逻辑不动 |
| `windows/Services/ImageUtil.cs`（495） | `MaxTextChars=100000`、`MaxImageBytes=10 MiB`、仅 PNG/JPEG、真实解码校验与规范化 | 留在剪贴板模块；文件按原字节传，不复用缩放/转码 |
| `AppPaths.cs`(132)/`AppSettings.cs`(99)/`Logs.cs`(122)/`L10n.cs`(137)/`Models.cs`(70)/`Network.cs`(111) | 数据目录解析与 marker；`settings.json`；3 个日志 `app/server/clipboard.log`（UTF-8，2 MiB+1 份 `.1`）；`locale/*.json` 回退；Clip/Device 模型；`NetworkGuard`（回环、RFC1918、链路本地、100.64/10、IPv6 ULA/链路本地）与候选网卡排序 | 提取为共享层，只增不改；不改解析优先级/日志格式/来源限制；`NetworkGuard` 须同时覆盖 8766 |
| `UI/TrayIconHost.cs`（348）/`TraySupport.cs`（124）/`Services/AutoStart.cs`（37） | 原生 `Shell_NotifyIconW` + `Shell_NotifyIconGetRect` 确认（`NotAttempted/Confirmed/Unconfirmed/Failed/Removed`）；`TaskbarCreated` 重建；自启写 `HKCU\...\Run\LanClip` = `"<exe>" --minimized` | Phase 05 成果原样保留；只扩展托盘菜单来源，不改确认/降级逻辑 |
| `UI/SettingsDialog.cs`（367）/`LogsDialog.cs`（187）/`Theme.cs`（631）/`ClipCard`/`DeviceRow`/`AppDialog`/`ChoiceDialog` | 设置：电脑名、端口、语言、自启、数据目录显示、退出；端口变更由 MainForm 回调重启服务并回滚；日志窗固定 3 个文件 | 仍是外壳级对话框；日志窗扩为 4 项；主题/卡片复用，不另起视觉 |
| `Core/IntegrityRid.cs`、`Resources/app.ico`、`LanClip.Windows.csproj` | 完整性诊断；图标；`net10.0-windows`、WinForms、Kestrel、QRCoder 1.6.0、内嵌 `locale/*.json` 与 `app.ico` | 图标定稿前不动 `app.ico`；语言仍从根 `locale/` 内嵌 |

### 1.2 现有路由、限制与所在位置【现状】
| 方法与路径 | 鉴权 | 当前行为 | 位置 |
|---|---|---|---|
| `GET /api/ping` | 无 | `{ok,app:"LanClip",protocol:1,version,serverName}` | `ClipServer.Ping` |
| `POST /api/pair` | 配对码 | JSON `code/deviceName/platform`；`deviceName` 1–48 字符，平台固定 `android`；成功返回 `token`（64 位十六进制随机串，仅此一次）、`deviceId`（`d_`+16 位十六进制）、`serverName/version/protocol`；成功后码轮换 | `PairAsync`、`PairingService`、`DeviceStore.Create` |
| `GET /api/info` | Bearer | `serverName/version/protocol/latestSeq/deviceId/deviceName`；`latestSeq` 取历史最后一条 `seq` | `InfoAsync` |
| `GET /api/clips` | Bearer | `after` 非负整数可省；`limit` 1–100 默认 50；`wait` 0–25 默认 0，仅带 `after` 且无新内容时挂起；返回升序 `clips/cursor/latestSeq` | `GetClipsAsync`、`HistoryStore.QueryAsync` |
| `POST /api/clips` | Bearer | 文字 ≤100000 个 UTF-16 单元；图片 `dataBase64`+`mime`（PNG/JPEG，解码后 ≤10 MiB）；成功 201；同设备 10 分钟内同 `clientId` 幂等（200+原 Clip）；写历史并 `ApplyFromRemoteAsync` 写 Windows 剪贴板 | `PostClipAsync`、`ImageUtil`、`IdempotencySeconds=600` |
| `GET /api/media/{id}` | Bearer | 原始图片字节，`ETag="<sha256>"`，`Cache-Control: private, max-age=31536000, immutable`，`If-None-Match`→304；非图片/不存在 404 | `GetMediaAsync` |
| 其他 | — | 统一 JSON 错误 `{ok:false,error}`（`bad_request/invalid_code/unsupported_media/unauthorized/forbidden_network/not_found/method_not_allowed/too_large/rate_limited/internal`）；非私网来源在鉴权前 403；访问日志记方法/路径/状态/耗时/IP/设备名 | 中间件 L131–226 |

- 请求体上限：`ClipServer.MaxRequestBytes = 16 MiB`（Kestrel `MaxRequestBodySize` 全局）；请求头 32 KiB；KeepAlive 3 分钟；JSON 最大深度 16（`TryReadJsonAsync`）。
- 鉴权：`Authorization: Bearer <64 hex>`；`DeviceStore.Authenticate` 仅接受 64 位十六进制并做 SHA-256 固定时间比较；**只有一种令牌、无 scope、无过期、无撤销界面**。
- 配对：600 s、5 次/60 s/IP→封 60 s；码在内存，重启失效；二维码 `lanclip://pair?host=<ipv4>&port=8765&code=<6位>&name=<电脑名>`，不含令牌。
- 来源：`NetworkGuard.IsLocalOrPrivate`（回环、`10/8`、`172.16/12`、`192.168/16`、`169.254/16`、`100.64/10`、IPv6 回环/链路本地/ULA）；公网 403。Kestrel 监听 `IPAddress.Any`，防火墙由 `scripts/allow-firewall.ps1` 单独放行。
- Android 限制（`ApiLimits`/`ApiClient`）：JSON 响应 40 MiB、媒体 24 MiB；超时：连接 8 s、普通读 15 s、发帖 30 s、长轮询 40 s、媒体 30 s；`usesCleartextTraffic="true"`。

### 1.3 数据目录与文件【现状】
Windows 数据目录（`AppPaths`）：`--data-dir` 最优先；安装副本（exe 旁有 `lanclip-installed.flag`）读 marker 的 `data-dir=<绝对路径>`，缺省/无效回退 `%LOCALAPPDATA%\LanClip\data`；便携副本用 `<exe目录>\data`（不可写回退 LocalAppData）。默认安装 `%LOCALAPPDATA%\Programs\LanClip`；自启 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\LanClip`；单实例互斥量由 DataDir 的 SHA-256 前 20 位十六进制派生（同 DataDir 单实例，不同 DataDir 可并存）。

| 路径（DataDir 下） | 内容与规则 |
|---|---|
| `history.json` | `HistoryFileModel { nextSeq, clips[] }`；Clip 含 `id/seq/kind/text/mime/size/chars/width/height/createdAt/source/sourceName/sha256` 及可空 `clientId/deviceId`；最多 200 条；裁剪删对应媒体；无文件类型 |
| `seq.txt` | 剪贴板 `nextSeq` 高水位；与文件无关 |
| `media\` | 仅剪贴板图片 `<clipId>.png`/`.jpg`；随历史裁剪/清空删除 |
| `devices.json` | `DeviceRecord[]`：`id/name/platform/tokenHash/pairedAt/lastSeenAt`；不存明文 token；整体原子写（`.tmp`→改名） |
| `settings.json` | `language/port/serverName/autoStart/selectedHost`；端口 1024–65535，否则回退 8765；整体重写 |
| `logs\app.log`、`server.log`、`clipboard.log` | UTF-8，`yyyy-MM-dd HH:mm:ss.fff [LEVEL]`；每份 2 MiB + 一份 `.1`；`app.log` 记启动时 dataDir/版本，`server.log` 记请求行与设备名；日志窗读末尾 160 KiB |
| `*.tmp`、`*.broken` | 原子写临时文件；加载失败时备份损坏文件 |

Android 数据：`SharedPreferences` 文件 `lanclip_prefs`（`token/deviceId/serverName/host/port/deviceName/language/pendingKind/pendingText/pendingImagePath`）；`files/logs/app.log|net.log`（2 MiB+`.1`）；`files/media/` 剪贴板图片缓存；`files/pending/share_image.raw`；`cache/logs/lanclip-logs-*.txt` 导出；历史只在内存、重进重拉；`allowBackup=false`。

### 1.4 Android 实际依赖
- `MainActivity`（1123）：**外壳+剪贴板页+全部生命周期**。`onCreate` 未配对直接跳 `PairActivity`，建 `SyncController/MediaStore/适配器`；`onStart` 启动 controller 并处理挂起分享；`onStop` 停止 controller；`onDestroy` 释放；`onNewIntent`/`handleShareIntent` 只处理 `ACTION_SEND` 的 `text/plain` 与 `image/*`；未配对时把文字/图片暂存到 Prefs/`files/pending`（`stashAndGoPair`）；顶部：语言、日志、设置；无底部导航。
- `SyncController`（315）：daemon 线程；`/api/info` → 最新 50 条 → `GET /api/clips?after=<cursor>&wait=20`；退避 1 s–30 s；401→`onUnauthorized`，协议不符→`onProtocolMismatch`；每次 `start()` 新建 `ApiClient`，`stop()` 断开在途请求；生命周期直接绑 Activity。
- `ApiClient`（461）：`HttpURLConnection` 明文 `http://host:port`；Bearer；固定超时/响应上限；`HttpResult` **整包缓冲**响应字节；`checkProtocol` 强制 `protocol == 1`；无 TLS/证书固定/流式上传下载。
- `BaseActivity`（80）：`Prefs/I18n` 初始化、语言选择、语言变化 `recreate()`、`goToPairingCleared`（清空任务栈回配对页）。`PairActivity`（364）扫码/手输配对；`SettingsActivity`（192）设备名/语言/日志/断开；`LogsActivity`（206）读日志并经 FileProvider 分享。
- `PairLink`（128）：解析 `lanclip://pair`，**只读 host/port/code/name，忽略未知查询参数**（已核对源码）；`ServerAddress` 规范化地址；二维码由 `MainForm` 用 QRCoder 生成。
- `ClipboardReader`（491，敏感标记/文本/图片 URI）、`ImageProcessor`（260，JPEG q≈88/PNG、最长边 ≤2560、`MAX_FILE_BYTES=10 MiB`、源 ≤96 MiB）、`ImageMath`、`Clip`、`ClipAdapter`、`MediaStore`、`ClipImageProvider`（导出，authority `com.lanclip.app.clipimages`）、`SensitiveContent`。
- Manifest：`INTERNET/CAMERA`；`allowBackup=false`；`usesCleartextTraffic=true`；`applicationId com.lanclip.app`；`minSdk 26 / targetSdk 36 / Java 17`；`PairActivity` 为 LAUNCHER；`MainActivity` 为 `singleTop` 且导出，带 `SEND text/plain` 与 `SEND image/*`；`FileProvider`（`com.lanclip.app.files`）仅用于日志分享。
- 本地化：根 `locale/zh.json`、`en.json`（各 286 key）是唯一文案源，Android assets 指向根 `locale`；`strings.xml` 只有 `app_name`；回退链 `当前语言→zh→key`。

### 1.5 现状约束对目标的硬影响
- 16 MiB 请求、10 MiB 图片、100000 字符、200 条历史、600 s 幂等窗、600 s 配对码与 5 次限流、明文 8765 都写在现有代码里，Phase 07–12 **只增不改**对旧端可见的行为。
- 只有一种 v1 令牌且不区分能力；文件路由不能复用 `Authenticate` 成功作为唯一授权，必须有独立凭据与 scope。
- `devices.json/settings.json` 由旧版**整对象读出再写回**：新字段回滚后会被旧版静默丢弃；因此安全绑定、传输配置必须放新文件。
- Android 只有一个 Activity、一个 `SyncController`；页面化后若各页启停/各建连接会重复轮询、丢失邀请或重复发送；现有 `ApiClient` 整包缓冲不能用于文件；现有日志/接口/数据没有文件概念，传输必须用独立事件、独立游标、独立文件，不得借用 `seq`。

## 2. 保留 / 提取 / 新增

| 现状文件 / 类 | 处置 | 目标归属（拟定名） | 风险与兼容注意 |
|---|---|---|---|
| `UI/MainForm.cs` | 拆为外壳+页面 | `App/ShellForm`、`App/SidebarNav`、`Modules/Clipboard/ClipboardPage`、`Modules/Transfer/TransferPage`、`Modules/Device/DevicesPage` | **高风险**：2000 行混合职责；托盘/关闭框/单实例/WndProc 搬移出错会重演 Phase 05；07 只做机械抽取，UIA/托盘脚本须原样通过 |
| `Core/ClipServer.cs` | 拆分传输外壳、共享身份、剪贴板业务 | `App/EndpointHost`、`Shared/Identity/IdentityEndpoints`、`Modules/Clipboard/ClipboardEndpoints`；文件路由归 `TransferEndpoints` | **高风险**：中间件顺序（局域网→异常→日志）、错误 JSON、404/405/413、`/api/info.latestSeq`、幂等窗、`clientId`；用 `qa_protocol.py`/`e2e_smoke.py` 做回归基线 |
| `Core/DeviceStore.cs` | 提取并增量增强 | `Shared/Devices/DeviceDirectory` | `devices.json` 字段/哈希方案不变；新增 `Revoke(deviceId)`、`DeviceRevoked`、配对/在线事件；安全绑定另存 |
| `Core/PairingService.cs` | 保留在共享层 | `Shared/Identity/PairingService` | v1 码轮换/限流不变；08 的"启用文件"票据独立一次性，不能复用/放宽旧码校验 |
| `Core/HistoryStore.cs` | 留在剪贴板模块 | `Modules/Clipboard/HistoryStore` | 文件记录严禁进入；`history.json`/`seq.txt`/`media\` 零 schema 变化；只允许剪贴板模块引用 |
| `Services/ClipboardService.cs`、`ImageUtil.cs` | 留在剪贴板模块 | 同名 | 回环抑制/敏感跳过/图片规范化不动；消息入口改为外壳转发的事件；文件通道不复用图片转码 |
| `Core/AppPaths.cs`、`AppSettings.cs`、`Logs.cs`、`L10n.cs`、`Models.cs`、`Network.cs` | 提取到共享层，只增不改 | `Shared/Configuration/AppPaths`、`Shared/...` | 不改解析优先级与创建时机；新目录属性懒创建；`NetworkGuard` 须同时覆盖 8766 |
| `UI/TrayIconHost.cs`、`TraySupport.cs`、`Services/AutoStart.cs` | 保留在 Windows 外壳/平台层 | `App/Tray/...` | 不碰 `NIM_ADD`/`GetRect`/状态机/`TaskbarCreated`/关闭框规则；托盘菜单由命令源拼装；未确认托盘绝不隐藏 |
| `UI/SettingsDialog.cs`、`LogsDialog.cs`、`Theme.cs`、卡片/对话框 | 保留并增量扩展 | 外壳级设置/日志窗/共用 UI | 端口变更须同时重启 HTTP+HTTPS 并整体回滚；日志窗 3→4 项；旧 3 个日志名/格式不变；文案走 `L10n` |
| Android `MainActivity.java` | 拆为外壳 + 三个 Fragment | `shell/MainActivity`、`clipboard/ClipboardFragment`、`transfer/TransferFragment`、`device/DevicesFragment` | **高风险**：1123 行；`singleTop`、分享过滤器、默认剪贴板、语言切换重建、`onNewIntent` 都要保留；页面不再各自持有 `SyncController` |
| Android `SyncController.java` | 提取为剪贴板循环，生命周期上移 | `clipboard/ClipboardSync` + `shell/ForegroundSession` | 轮询参数/退避/401/协议处理保留；启停只由 `ForegroundSession` 决定；`hold` 防止 SAF 选择器误停 |
| Android `ApiClient.java` | 保留为 v1 客户端；新增安全客户端 | `shared/net/ApiClient`(v1)、`transfer/TransferApi`(TLS)、`shared/net/PinnedTls` | 现有类整包缓冲，**不得**用于文件；新客户端流式、只信 pin、拒绝降级；旧 v1 行为不变 |
| Android `Prefs/LogStore/I18n/LocaleCatalog/BaseActivity/SettingsActivity/LogsActivity` | 共享/平台层，增量扩展 | 同名或 `shared/` | `lanclip_prefs` 旧键与写入方式不变（旧 APK 仍能读配对）；文件凭据放独立 Keystore 存储；日志加 `transfer.log`；语言入口仍在 |
| Android `PairActivity/PairLink/ServerAddress` | 设备模块，兼容式扩展 | `device/PairActivity`、`shared/net/PairLink` | 旧二维码仍能配对；新码仅在 query 追加可选字段；新客户端扫旧码仅启用剪贴板 |
| Android `ClipboardReader/ImageProcessor/ImageMath/Clip/ClipAdapter/MediaStore/ClipImageProvider` | 留在剪贴板模块 | `clipboard/...` | 不动读取/敏感标记/压缩/导出 Provider；分享分流放到 `ShareRouter` |
| Android `LanClipApp.java` | 进程引导，持有 `ForegroundSession` | `shell/...` | Application 只创建宿主，不自行启动同步 |
| **新增（Windows）** | — | `Shared/Security/{ServerIdentity,SecureSessionService}`、`Modules/Transfer/{TransferModule,TransferService,TransferStore,TransferEndpoints,TransferPage,TransferSaver}`、`Shared/Shell/InboxService` | 安全会话与传输状态是全新代码；先接口+模拟测试，再接 UI |
| **新增（Android）** | — | `shell/{ForegroundSession,ShareRouter}`、`transfer/{TransferFragment,TransferCoordinator,TransferApi,TransferStore,TransferTask,TransferSaver,SafSaveTarget}`、`shared/secure/DeviceBindingStore` | 流式、SAF、前台生命周期、Keystore 凭据均需真机/模拟器验收 |
| 脚本：`build-windows.ps1`、`install-windows.ps1`、`allow-firewall.ps1`、`deploy.ps1`、`android/scripts/build-android.ps1` | 保留；08/12 最小改动 | 同路径 | 防火墙放行安全端口；`data` 的"绝不删除"规则覆盖 `data\transfers`、`data\security`；不得读取/清理用户保存目录 |

**三个最需盯的风险**：① `MainForm`/`MainActivity` 拆分牵动已修好的托盘、关闭与同步生命周期；② `ClipServer` 混合传输与业务，拆错会导致 v1 兼容或安全边界漏洞（16 MiB 全局限制误伤流式上传、文件路由误挂明文端口）；③ 令牌作用域与信任引导：旧 v1 令牌在明文网络上传输，必须明确它换不到任何文件权限，首次启用文件必须用户在场确认。

## 3. 目标模块化架构

### 3.1 原则与非目标
- 单进程、单可执行/单 APK；模块是**编译期装配**的代码单元（接口+实现+自有数据+自有页面），不是运行时插件；不做插件加载器、插件市场、微服务、多进程或 DI 框架重写。
- 依赖单向：`App shell / composition root → Modules → Shared`。Shared 只放真正共享项：身份、配对、会话、安全凭据、配置、日志、本地化、Inbox 抽象、网络来源限制；**Shared 不引用模块，模块之间不互相引用**。
- 剪贴板与传输各自拥有 UI、数据、任务状态、循环/后台任务与失败处理；剪贴板数据模型不因传输改变；模块关闭或不可用时剪贴板照常工作。Windows 仍单 csproj（先以目录+命名空间强制边界，不急于拆程序集）；Android 仍单 `app` 模块+包分层。

### 3.2 Windows 依赖方向
```
                   Program.cs（进程引导：单实例、异常、L10n、Run）
                                   │
                     App/AppHost（组合根：共享服务 + 模块 + 端点 + 外壳）
          ┌────────────────────────┼──────────────────────────────┐
          ▼                        ▼                              ▼
   App/ShellForm            App/EndpointHost                Shared（共享层）
   窗口/侧栏/托盘            HTTP 8765(v1) +                 AppPaths, SettingsStore, Logs, L10n
   关闭框/单实例             HTTPS 8766(secure)              DeviceDirectory, PairingService
   消息分发/Inbox 汇总       局域网校验/错误格式/访问日志    ServerIdentity, SecureSessionService, InboxService
          │                        │                              ▲
          └────────────┬───────────┘                              │ 只依赖 Shared 接口
                       ▼                                          │
   Modules/Clipboard                                Modules/Transfer
    ClipboardEndpoints（/api/clips、/api/media）    TransferEndpoints（仅 SecureHttps）
    ClipboardService / HistoryStore / Page          TransferService / Store / Saver / Page
   （剪贴板不知道 Transfer；Transfer 不读写 history.json、media、seq.txt）
```

- `AppHost` 创建共享服务与 `EndpointHost`，注册 `ClipboardModule`、`TransferModule`，再创建 `ShellForm`；`ShellForm` 不再 `new DeviceStore/HistoryStore/ClipServer`（替换 `MainForm` L124–128 的装配）。
- `EndpointHost` 同时持有两个监听但按路径与协议隔离：HTTP 8765 只映射 v1 身份/剪贴板路由；HTTPS 8766 只映射安全会话/传输路由。它不引用 `ClipboardService/HistoryStore/TransferService`，只调用模块注册的路由与共享中间件。`/api/ping`、`/api/pair`、`/api/info` 属协议 v1 身份面，放共享 `IdentityEndpoints`；`/api/info` 经 `IInformationContributor` 收集可选字段（剪贴板贡献 `latestSeq`，共享层补 `capabilities/securePort`；旧客户端忽略未知字段）。
- 共享 `IDeviceDirectory` 是设备身份唯一来源；`Revoke` 同时移除 v1 令牌哈希与安全绑定并广播 `DeviceRevoked`，各模块自行清理任务与 Inbox。`WM_CLIPBOARDUPDATE` 由 `ShellForm` 消息分发器以事件发出，`ClipboardService` 订阅；`TaskbarCreated`、托盘回调仍由外壳处理，外壳与 `ClipboardService` 不再直接字段引用。

### 3.3 Windows 新增组件职责（拟定）
| 组件 | 职责 | 不做什么 |
|---|---|---|
| `App/AppHost` | 组装共享服务/模块/端点/外壳；启停顺序（先停模块任务与传输→停监听→保存设备与日志）；模块级失败隔离 | 不写业务路由、不碰剪贴板内容 |
| `App/ShellForm` | 唯一窗口与托盘；侧栏/页头；`Navigate(PageId)`；Inbox 角标；关闭框/`--minimized`；单实例激活；窗口消息分发 | 不直接读写 HistoryStore/TransferService（经页面/命令） |
| `App/EndpointHost` | Kestrel 引导、两监听、请求体限额、异常/错误格式、局域网校验、访问日志、路由分组与鉴权辅助；监听失败隔离与状态上报 | 不知道 Clip/Transfer 业务类型 |
| 共享身份与安全（`IdentityEndpoints`、`ServerIdentity`、`SecureSessionService`） | v1 `/api/ping`、`/api/pair`、`/api/info` 与旧令牌鉴权；配对码轮换/限流；TLS 身份生成/DPAPI 保护/SPKI 指纹；启用票据、文件凭据签发/校验/撤销、scope；`data\security\secure-devices.json` | 不签发 v1 token 给文件用；不挂文件路由；不处理文件字节/任务状态 |
| `Shared/Shell/InboxService` | 聚合模块发布的 `InboxItem`（待接收邀请、新保存接收文件、失败任务），向角标/剪贴板页条幅/托盘命令提供只读视图与 `Changed` | 不持久化剪贴板数据；不读写传输文件 |
| `Modules/Clipboard/ClipboardModule` | 注册剪贴板端点、页面、历史、剪贴板服务、托盘"同步当前剪贴板"命令；向 `/api/info` 提供 `latestSeq` | 不感知传输/安全会话 |
| `Modules/Transfer/{TransferModule,TransferService}` | 注册 TLS 路由、页面、状态机与任务编排（创建/接受/拒绝/取消/过期/失败/重试、保存确认、幂等、回执查询、重启标中断）；发布 Inbox | 不挂明文监听；不碰剪贴板历史与 `seq`；不做流式字节搬运本身 |
| `Modules/Transfer/{TransferStore,TransferSaver}` | `data\transfers\tasks.json`/`cursors.json` 原子读写、加载/恢复已完成/标记未完成/清理不动成品；空间检查、独占 `.part`、流式写入+计数+SHA-256、校验、防重名改名、只清理自己创建的临时文件 | 不写 transfers 之外数据；不存文件内容；不整文件入内存；不覆盖既有文件、不自动打开/执行 |
| `Modules/Transfer/TransferPage` | 发送目标选择与确认、接收邀请（来源/文件/数量/总大小/保存位置/接受/拒绝）、进度/取消、最近传输、重试失败、打开所在位置、清理记录 | 不阻塞 UI 线程做 I/O；不直接持有 Kestrel 请求对象 |

### 3.4 Android 目标组件与单一前台会话
```
LanClipApp（进程）
  └─ ForegroundSession（进程唯一；LanClipApp 懒创建，不自行启动）
        ├─ 生命周期：shell onStart/onStop；hold(reason, 上限) 仅给 SAF/权限弹窗的受控宽限
        ├─ 认证：401/撤销 → 统一广播；清栈回 PairActivity 由 shell 执行
        ├─ ClipboardSync ── ApiClient(v1, HTTP 8765) ── 内存历史 → ClipboardFragment
        └─ TransferCoordinator ── TransferApi(TLS 8766 + pin + 文件凭据) ── TransferStore → TransferFragment
MainActivity 外壳（底部 剪贴板/文件/设备；顶部 语言/日志/设置；ShareRouter）
PairActivity（配对/启用文件）· SettingsActivity · LogsActivity（次要 Activity，保持可返回）
```

- `ForegroundSession` 拥有唯一连接状态、v1 `ApiClient` 与 `TransferApi`（或共享连接池/凭据源）；`ClipboardSync` 与 `TransferCoordinator` 各自拥有独立游标、轮询节奏、退避与状态机，但启停由 Session 统一控制，进程内各仅一个实例。`onStart`→`onShellStarted()`；`onStop`→`onShellStopped()`（有活动 hold 则延迟到释放/超时）；`onDestroy` 且 `isFinishing`→`release()`；`onNewIntent` 只交 `ShareRouter`，不重启同步。
- SAF 选择器/权限弹窗：启动前 `hold("picker", 120_000)`，结果回调后释放。hold 期间保持循环；超时或真正后台且无 hold 时停止轮询、中止在途请求，进行中任务标"已中断/待重试"，不显示伪成功、不长期停在传输中；首版不用前台 Service。
- `ClipboardSync` 从 `SyncController` 迁入 `/api/info`、`GET /api/clips`、长轮询参数、退避、401/协议处理；`ClipboardFragment` 只订阅状态。`TransferCoordinator` 负责本设备邀请/任务轮询（独立游标）、接受/拒绝/取消/重试、上传/下载队列、SAF 交互（经 `TransferSaver`/`SafSaveTarget`），不引用剪贴板模块。
- `ShareRouter`：`ACTION_SEND`/`ACTION_SEND_MULTIPLE`→文字走剪贴板；图片弹"发原文件/发送到剪贴板"选择；其他文件走传输确认面板；旧文本/图片分享保留（图片默认仍走剪贴板，明确选原文件才进传输）；未就绪时文件分享提示先配对/启用，不把大文件塞进 Prefs/`files/pending`。`DeviceFragment` 承担当前配对信息、连接状态、设备名/语言/日志/设置入口、断开重配；`PairActivity` 负责旧码配对与新码安全配对/启用；`PairLink` 兼容两种码。切语言重建 shell 并保持当前 tab；`ensureLanguageCurrent` 保留；传输文案进共享词典（`transfer.*`），`LocaleFilesTest` 校验 zh/en 对齐。

### 3.5 第三个模块如何接入（无需改剪贴板数据模型）
1. 新建 `Modules/<Name>/`（Android `com.lanclip.app.<name>`）与 `<Name>Module`/Fragment，只依赖 Shared 接口；自建 `data\<name>\` 存储与（若敏感）TLS scope；在 `AppHost` 注册处加一行（Android 在导航配置加一项+Fragment）；共享层只增加真正共享的 scope。
2. 新模块经 `InboxService` 发布未读项、经 `EndpointHost` 注册路由组（默认只能 `SecureHttps`），自建页面/任务状态/失败清理；不得写 `history.json`、`media\`、`seq.txt` 或剪贴板 `seq`。
3. 剪贴板不新增依赖：历史模型、`/api/clips`、`/api/media`、回环抑制均不变。示例：将来加"局域网待办/片段"= `Modules/Notes/` + `data\notes\notes.json` + `/api/notes/v1/*`（TLS）+ 侧栏/Tab 一项 + Inbox 贡献，剪贴板零改动。
4. 关闭开关：迁移期由 `AppHost` 模块列表/特性开关控制（`TransferModule` 在 07 不启用）；关闭=不注册端点/页面/循环，不是运行时卸载程序集；该模块失败只影响自己的导航项与 Inbox 项。

## 4. 导航、壳层与跨页 Inbox

### 4.1 Windows
- `ShellForm`：左侧固定侧栏 **剪贴板 / 文件传输 / 设备**（文件传输项带待接收/未读角标），底部 **设置 / 日志**；页头保留品牌、连接状态、**语言切换按钮**（现有 `CycleLanguage` 行为）；内容区为可替换 UserControl；设置/日志仍模态；不新增顶层窗口。首次启动/升级后首次打开默认 **剪贴板**。配对二维码与配对码从剪贴板页迁到 **设备** 页（地址下拉、二维码、6 位码、换一个码、已配对设备）；剪贴板页保留连接状态与"添加设备"入口（跳设备页），首次使用仍一眼可达。
- 剪贴板页：保留历史列表、点卡片回写、同步当前剪贴板、清空历史、空状态、敏感剪贴板提示；顶部增加 **"最近接收"条带**（来自 Inbox，见 4.3），"查看全部"跳文件传输页。
- 文件传输页：发送区（选文件/拖入 → 目标手机确认框，未确认不发送）；待接收邀请区（来源、文件名、数量、总大小、保存位置+更改、接受/拒绝）；进行中（进度、已传字节、取消）；最近传输（逐文件结果、仅重试失败项、打开所在位置、清理记录）；默认保存位置显示并可改。拖入只预填确认框，不静默发送。
- 设备页：二维码/配对码/地址；设备行显示在线、平台、最近活动、文件能力（"可传文件/仅剪贴板/需重新扫码启用"）；**解除配对/撤销**（确认后移除 v1 令牌与安全绑定、取消未完成任务）；为已配对旧设备显示"启用文件传输"二维码/票据；显示 HTTP 端口与安全端口（可选指纹供人工核对）；不做重命名等额外功能。
- 托盘：Phase 05 确认机制、`--minimized`、关闭框、隐藏后再次启动恢复、`TaskbarCreated` 全保持；菜单保留 **打开 LanClip / 同步当前剪贴板 / 查看日志 / 退出**；模块可追加：有待接收文件时显示"待接收文件（N）"，点击 `ShowFromTray()` 并 `Navigate(Transfer)`；通知/bubble 仅作提示，失败或未确认托盘时应用内角标与剪贴板页条幅仍可处理。
- 单窗口/单服务：切页只切视图，不新建服务、不重启监听；剪贴板同步与传输在最小化/隐藏到托盘期间继续（进程活着）；真正退出后未完成任务下次启动标"已中断"，不续传（6.5）。

### 4.2 Android
- `MainActivity` 为唯一主 shell：底部导航 **剪贴板 / 文件 / 设备**（Material `BottomNavigationView`），顶部保留语言 chip、日志、设置；`SettingsActivity`/`LogsActivity` 仍为次要 Activity。未配对首次仍进 `PairActivity`；已配对首次默认 **剪贴板** 并恢复原历史/同步。切 tab 不触发网络启停；进程存活期间保留各 tab 滚动/输入状态（`hide/show` 或 ViewPager2，具体控件原型定）。
- 剪贴板页：原 `activity_main` 迁入 `ClipboardFragment`（发送手机剪贴板、发送图片、历史、复制、刷新/重试、离线条、前台说明）；顶部增加 **收到文件条幅**（"收到 N 个文件 · 查看"→文件 tab）；不把文件放进 `Clip` 列表、不改 `ClipAdapter` 模型。文件页：本机待接收邀请（来自电脑，含文件/数量/大小/保存位置/更改/接受/拒绝）、发送区（选文件→目标电脑确认→进度）、最近传输（逐文件结果、重试失败、打开 best-effort/保存位置说明、清理记录）、默认保存位置入口；离线显示等待/超时/取消，不用"已发送"冒充"已保存"。
- 设备页：当前电脑名称/地址/连接、手机名、文件启用状态、重新扫码启用/断开、语言/日志/设置入口；断开后清栈回 `PairActivity`。`PairActivity` 保留扫码与手输地址+码；新码先走 TLS 安全配对/启用，旧码仍走 v1 `/api/pair`（仅剪贴板）。返回键：文件/设备 tab 回剪贴板或系统返回退出（原型定）；不改"按 Home 后不轮询"的既有语义；首版不做 Android 通知/前台服务，邀请未读只在应用内可见、回前台拉取（不虚报送达）。

### 4.3 跨页 Inbox / 未读 / 接收文件在剪贴板页的可见方式
- 共享抽象 `IShellInbox`/`InboxItem`：`PendingInvite`（待我接受）、`ReceivedFile`（最近已保存，含来源、显示名、文件数/大小、保存位置/URI 引用、batchId/fileId）、`FailedTransfer`（失败/中断待处理）；只存引用与展示信息，不存文件内容。
- Windows：`TransferService` 发布、`InboxService` 聚合；侧栏"文件传输"角标=待处理邀请+未查看已接收批次；剪贴板页顶部条带显示最近已接收（如 2–3 条/按批次），"查看全部"切页；已读由 `TransferStore.seen` 持久化。Android：`TransferCoordinator` 持久化到 `files/transfers/tasks.json`；文件 tab 角标；剪贴板页"待确认 N 个文件 / 收到 N 个文件"条幅；点条幅切 tab 并定位批次，查看/处理后清角标。
- 验收落点：**条幅存在、可点击、切页后任务仍在、剪贴板历史与 `history.json`/`media`/`seq` 无新增**。已接收文件不进入历史卡片，不提供"重新复制回剪贴板"（原图文件不是剪贴板图片）。

### 4.4 必须保留的行为清单
首次打开=剪贴板；历史与点卡片回写；同步当前剪贴板；清空历史只清历史+缓存图片；敏感剪贴板跳过；配对码/二维码/地址选择；语言切换入口与持久化（两端）；托盘四项（Windows）；关闭框与最小化到托盘/任务栏规则；`--minimized` 与自启；二次启动恢复已有实例；单实例互斥；日志入口；Android 文本/图片分享与图片压缩；未配对扫码/手输；`onStart/onStop` 前台语义（Session 化后对用户表现不变）。

## 5. 数据兼容与新存储

### 5.1 既有路径与文件保持原样
下列全部不变：数据目录解析顺序（`--data-dir` > 安装 marker 的 `data-dir=` > `%LOCALAPPDATA%\LanClip\data` / 便携 `<exe>\data`）；安装目录 `%LOCALAPPDATA%\Programs\LanClip`；`lanclip-installed.flag`（format=2，`installed-at/source/data-dir`）；自启 Run 值；单实例互斥；`history.json` 的 `nextSeq/clips` 与 Clip 字段（不新增文件 kind）；`seq.txt` 仅剪贴板；`media\` 仅剪贴板图片；`devices.json` 仅现有 `DeviceRecord` 字段；`settings.json` 仅现有 `AppSettings` 字段；`app.log/server.log/clipboard.log` 的名称/位置/格式/2 MiB+`.1`；Android `lanclip_prefs` 旧键与语义、`files/logs/app.log|net.log`、`files/media/`、`files/pending/`；包名/签名/URI scheme `lanclip://pair`。

### 5.2 为什么新状态不能写进旧文件
旧版 `DeviceStore.Load/Save`、`SettingsStore.Load/Save`、`HistoryStore.SaveLocked` 都反序列化成旧模型再整对象重写。若把 `fileCredentialHash` 写进 `devices.json`、把 `securePort` 写进 `settings.json`，用户回滚到 0.1.4/0.1.3 再保存一次，字段被静默丢弃；Android 旧 `Prefs.clearPairing` 只删已知键，凭据混进 `lanclip_prefs` 会残留。**因此新增状态一律放新文件，旧文件保持"旧版能完整读写"的格式。**

### 5.3 新增目录 / 文件【设计】
| 路径 | 内容 | 写入者 / 读取者 | 清理与保留 |
|---|---|---|---|
| `data\transfers\tasks.json` | 批次/文件元数据、状态、逐文件结果、`seen`、每批保存位置本地引用；保留最近 200 条已完成+全部未完成 | `TransferStore`（原子 `.tmp`→改名） | "清理记录"只删条目与该任务临时文件，不删已保存文件；更新/回滚/清空历史/清日志不删 |
| `data\transfers\cursors.json`、`tmp\` | 每设备独立文件事件游标（`deviceId→eventSeq`，与 `seq.txt` 无关）；非载荷临时物（任务快照、回执去重）；Windows 载荷临时文件在目标目录，不在此（6.6） | `TransferStore`/`TransferEndpoints`/`TransferSaver` | 游标随设备撤销清除；仅清理自己创建且被记录的文件 |
| `data\security\server-identity.pfx`（+可选 `data\security\config.json`） | 服务端 TLS 私钥+自签证书，DPAPI(CurrentUser) 保护；安全端口等配置不写 `settings.json` | `ServerIdentity`/`TransferModule` | 不进日志/构建/仓库；回滚/升级保留；不可读时显式报告并重新启用，不静默换身份；损坏回退默认端口并记录 |
| `data\security\secure-devices.json` | 设备安全绑定：`deviceId→{credentialHash, scopes:["transfer"], createdAt, revokedAt?}`；可选客户端公钥固定；无明文凭据 | `SecureSessionService` | 撤销设备时删除；旧版忽略 |
| `data\logs\transfer.log`（Windows）、`files/logs/transfer.log`（Android） | 传输日志：batchId/fileId、方向、字节数、状态、错误码、耗时；**不写**显示文件名、源/保存全路径、令牌、票据、二维码、文件字节 | `Logs.Transfer`（2 MiB+`.1`，同格式）/ `LogStore` | 日志清理只影响日志；旧版日志窗不读它；`app.log`/`net.log` 原样保留 |
| Windows 接收文件（默认） | 系统 Downloads Known Folder 的 `LanClip\`（不硬编码 `%USERPROFILE%\Downloads`，尊重重定向；取不到回退该路径）；每批接受前可改到任意目录 | `TransferSaver` | **不在 DataDir/安装目录内**；清空历史、清理记录、日志清理、更新、回滚、卸载均不删；不覆盖同名文件 |
| Android 接收文件与暂存 | 用户 SAF 选择的目标文档/目录（推荐目录树+persistable grant，不可持久则重选）；`files/transfers/tmp/<fileId>.part` 校验后复制到目标并删除 | `SafSaveTarget`/`TransferSaver` | 文件本体不在应用数据内；只存内容 URI 引用用于打开/定位（best-effort）；清理记录只删元数据/暂存，不删 SAF 目标；清应用数据丢记录但保留已保存文件 |
| Android `files/transfers/tasks.json`、`cursors.json` 与文件凭据 | 任务元数据/游标；凭据放独立 Keystore 包装存储（如 `EncryptedSharedPreferences` 或 Keystore 加解密的独立文件，08 定），**不写 `lanclip_prefs`** | `TransferStore`/`DeviceBindingStore` | 断开/撤销/401 清凭据；清理记录不动成品 |

- `data\transfers`、`data\security` **懒创建**：模块首次启用才 `CreateDirectory`，纯剪贴板路径不产生新目录；`AppPaths` 构造仍只创建 `DataDir/LogsDir/MediaDir`。任务元数据可带保存位置本地引用（用于打开位置/清理临时文件），不进日志/README/提交；回滚后旧版不会读它，也不会据此删任何文件。

### 5.4 更新、回滚、卸载与清理
- **升级（0.1.3 / 0.1.4 → 新版）**：沿用 `lanclip-installed.flag` 与 `data` 迁移/保留逻辑；不改写 `history.json/media/devices.json/settings.json/seq.txt`，只在首次使用时新建 `data\transfers`、`data\security`；旧配对（v1 token）继续有效，文件能力按 08 独立启用流程追加，不需重配剪贴板；自启 Run 项不变。
- **回滚到 0.1.4/0.1.3**：旧程序只读旧文件、忽略新目录/新日志，剪贴板与旧配对仍照常工作。新 Android 若经安全配对拿到 v1 token，必须仍用旧键写 `lanclip_prefs`（旧 APK 降级后仍配对；文件凭据留独立存储被旧版忽略）。
- **接收文件与清理边界**：Windows/Android 接收文件都在程序与数据目录之外，安装器/构建脚本只操作 `data` 与程序目录，不得触碰；清空历史只清 `history.json/media`；清理记录只删元数据与临时文件（`.part` 仅删我们创建并记录的）；日志清理只动日志；撤销设备只动该设备 v1 哈希、安全绑定、相关任务/凭据；测试须在回滚/卸载脚本后核对接收文件逐字节仍在。
- **脚本（08/12）**：`allow-firewall.ps1` 放行 8765+安全端口（参数或两条规则）；`build-windows.ps1`/`install-windows.ps1` 的 `data` 归属判断与回滚保留覆盖新子目录（沿用"不删含用户数据的树"）；`deploy.ps1` 不打包用户数据。

### 5.5 AppPaths 扩展（拟定，只增属性）
```csharp
// windows/Core/AppPaths.cs（拟定；构造仍只创建 DataDir/LogsDir/MediaDir，新目录由模块懒创建）
public string TransfersDir        => Path.Combine(DataDir, "transfers");
public string TransferTasksFile   => Path.Combine(TransfersDir, "tasks.json");
public string TransferCursorsFile => Path.Combine(TransfersDir, "cursors.json");
public string TransferTempDir     => Path.Combine(TransfersDir, "tmp");
public string SecurityDir         => Path.Combine(DataDir, "security");
public string ServerIdentityFile  => Path.Combine(SecurityDir, "server-identity.pfx");
public string SecureDevicesFile   => Path.Combine(SecurityDir, "secure-devices.json");
// Logs.Init 增加：Logs.Transfer = new FileLog(Path.Combine(paths.LogsDir, "transfer.log"));
```

不修改 `DefaultDataDir`、`InstalledDataDir`、`ResolveInstalledDataDir`、`LaunchOptions`、`InstalledMarkerFileName`。

### 5.6 新旧两端互操作与能力协商【设计】
- 能力查询**可选、增量**：v1 `/api/info` 增加可选 `capabilities`/`securePort`（08 定名）；旧 Android 用 `opt*` 读取，忽略未知字段；旧 Windows 不返回→新 Android 视为旧端仅剪贴板；v1 协议号仍为 1。
- 明文 `/api/info` 的能力/端口只是**提示**不是信任锚；能否传文件以服务端是否已有该设备的**有效安全绑定**为准；不能凭客户端自报能力或旧令牌就发邀请。
- 旧 Android + 新 Windows：旧 UI 无传输入口；新 Windows 设备页显示"仅剪贴板/需升级并重新扫码启用"，不发邀请；v1 剪贴板双向正常。新 Android + 旧 Windows：无安全能力→文件入口提示"电脑端需升级，剪贴板不受影响"（或隐藏传输操作）；剪贴板正常。新 Android + 新 Windows：新码（原字段+可选安全字段）走安全配对/启用；旧码只够剪贴板；旧 Windows 不认识新字段但不会用到。
- 新 Android 扫旧码：无 pin/安全端口→仅 v1 配对；之后在设备页重扫电脑的"启用文件"新码即可，无需解除剪贴板配对。

### 5.7 QR / 配对兼容
- `lanclip://pair` 的 scheme、authority、`host/port/code/name` 含义不变（展示位置从剪贴板页移到设备页）；新增可选参数（如 `sport`/`fp`/`ticket`，08 定名）；旧 `PairLink` 忽略未知参数，旧版仍能扫码走 `/api/pair`。
- 指纹是公钥摘要（公开）可作人工核对；二维码整体、票据、令牌不写日志、不提交仓库。二维码变大时须在 06 原型/08 真机确认旧扫码器仍可识别（间距/纠错级别）。仍用 QRCoder；码轮换/限流/600 s TTL 不变；"启用文件"票据独立、短时、一次性且必须经已固定 TLS 提交，旧 v1 token 单独不能换取文件凭据（细节 08）。

## 6. 文件传输与安全：设计方向（非最终协议）

> 本节是 07–10 的约束与建议，**不是最终规范**。端点前缀、字段、状态码、票据格式、常量在 Phase 08 写入 `docs/PROTOCOL.md`（或配套协议文档）后以那里为准；本节不新增另一份协议文档。

### 6.1 拓扑与流程
Windows 始终是唯一服务端与权威状态方（局域网校验、任务状态、幂等、保存确认均在此）；Android 只是主动连接客户端，**不要求手机开入站端口**；PC 本机用户是服务端拥有者，手机身份只来自 TLS 会话上的设备凭据。传输仍走同一局域网（建议 HTTPS 8766），不用云/中继。

- **PC → 手机（邀请+拉取）**：PC 用户选文件并明确选目标设备 → 本机调用 `TransferService.CreateOfferAsync(receiverDeviceId, files)` → 服务端建批次（绑定单一 `receiverId`，带 TTL）→ 手机前台轮询自己的邀请/任务（TLS，凭据识别）→ 用户接受并选保存位置 → 手机 `GET` 内容流式下载 → 校验/写入 SAF/确认关闭成功 → `POST .../saved` → PC 变"已保存"；PC 在保存确认前只显示"等待对方保存"，不显示完成。
- **手机 → PC（元数据+接受+上传）**：手机选文件 → `POST` 批次元数据（TLS，`senderId` 取自会话，接收方固定 PC，状态"等待接收"）→ PC 收到后恢复窗口到文件页展示邀请（来源、文件名、数量、总大小、保存位置可改）→ 用户接受/拒绝；接受后手机轮询到"已接受"再 `PUT` 流式正文 → PC 写临时文件、校验、原子提交 → 返回"已保存"；拒绝时手机不发送任何正文。仅提交元数据不产生文件。
- **批次/文件**：一批可含多个文件（11 开放多选，09/10 先单文件）；方向互斥；同批同时只允许一个有效文件传输；逐文件结果独立。**拟定端点方向（08 细化，非最终）**：`POST /api/transfer/v1/requests`、`GET /api/transfer/v1/tasks?after=`、`GET .../tasks/{batchId}`、`POST .../{batchId}/accept|reject|cancel`、`GET|PUT .../{batchId}/files/{fileId}/content`、`POST .../{fileId}/complete|saved`、`GET .../inbox?after=&wait=`；**全部只在 8766/TLS 上存在，8765 上访问任何文件路径一律 404**。

### 6.2 信任边界与 TLS / 凭据【设计】
| 项 | 方向（推荐） | 说明 / 边界 |
|---|---|---|
| 传输与端口 | 标准 TLS（最低 1.2、优先 1.3，由 OS/平台栈实现）；同一 Kestrel 加 HTTPS **8766** 监听，8765 保留 v1 HTTP | 禁止自制加密/降级协商；明文 8765 不承载任何文件信息；两监听共享 `NetworkGuard`；安全监听失败只禁用传输，不阻断剪贴板；备选见 §8-1 |
| 服务端身份 | 首次启用传输时生成自签 ECDSA P-256 证书（建议 10 年）；私钥/密码用 DPAPI CurrentUser 保护存 `data\security\server-identity.pfx`；`fp = SHA-256(SPKI)` | 不依赖 CA/云/ACME；私钥不进程序目录、仓库、日志；损坏/不可读时显式报错并要求重新启用，不静默换新身份 |
| 固定（pinning） | 手机首次扫新码时记录 `(host, sport, fp)`；之后每次握手校验叶证书 SPKI 哈希等于已存 pin；设备页/二维码展示同一指纹 | 不只信系统 CA 或首次连接（TOFU）；不因"网络变了"信任新证书；pin 不匹配=硬失败并提示"电脑身份已变化"，只能显式遗忘后重新扫码启用 |
| 首次启用（追加可信确认） | 旧设备也必须重扫电脑展示的"启用文件"二维码；二维码含短时、一次性票据（或绑定码）；客户端先按 `fp` 校验证书，再在 TLS 内提票据（+ 旧 v1 token 证明已有设备，若适用）→ 服务端签发文件凭据 | **旧 v1 token 单独不能换取/使用文件凭据**；票据不写日志；票据形态与是否复用配对码由 08 定；新设备可在一次安全配对里同时拿 v1 token（剪贴板）与文件凭据 |
| 设备凭据、存储与撤销 | 每设备独立随机 ≥256-bit 文件凭据，仅签发一次，服务端只存哈希，scope 仅 `transfer`；Android 凭据放独立 Keystore 包装存储（不写 `lanclip_prefs`），v1 配对字段仍按旧键写入以保回滚；撤销时删 v1 令牌哈希+安全绑定+该设备未完成任务；手机 401/凭据失效→清凭据并提示重新扫码启用；旧版无撤销 UI 但设备 token 已移除，旧版同样拒绝 | v1 token 只用于 8765 v1 路由；文件凭据只用于 8766 文件路由；互不通用（401/404，不泄露）；日志/README/仓库不得出现完整凭据、票据、二维码；展示凭据只用掩码助手（首尾各 4 位，短于 9 位全遮）；撤销不改写已保存文件 |
| 不降级 | TLS/端口/pin/凭据任一失败→文件操作失败并显示原因；绝不改走 HTTP，绝不在未验证连接发送文件名/邀请/正文/凭据；不提供隐藏"仍然继续"开关 | 反向：旧端不支持文件能力时只提示升级，剪贴板继续 |
| 保留旧风险与最小权限 | v1 剪贴板仍明文 HTTP（token、正文可能被同一局域网嗅探），07–12 不迁移到 TLS，README/UI 明示；不让对方浏览本机文件系统，源文件由发送方亲自选、保存位置由接收方选、逐批确认、禁止接收方指定发送端本地路径、不自动执行/打开；拖放/分享只预填确认 | 文件能力不扩大旧通道权限；"打开"必须用户点击；文件正文绝不进剪贴板 |

### 6.3 能力协商与旧端边界（补充）
- 服务端"能传文件"与"某设备已启用文件"是两回事：前者取决于 08 是否启用，后者取决于安全绑定；旧 Android 不会发安全请求，新 Windows 永不把它当可传文件设备。
- 任务只按凭据对应 `deviceId` 过滤；`after` 游标按设备独立（`cursors.json`）；首版一批次只面向一台手机；新增字段"缺省即旧行为"，缺失不当作同意/支持。

### 6.4 授权检查（每个任务操作都做）
1. 先由 TLS 会话凭据解析 `sessionDeviceId`（绝不从请求体/查询/任务字段取身份）；凭据有效、未撤销、scope 含 `transfer`；无效→401 且不返回任务信息。
2. 批次存在且未过期；参与者校验：`sessionDeviceId == batch.receiverId || == batch.senderId`（PC 本机操作不在此列，由本机用户直接调 `TransferService`）；非参与者一律 **404/无信息错误**，不区分"存在但无权"与"不存在"；任务 ID 随机不可枚举只是辅助，不作为授权。
3. 角色/方向/状态匹配：接受/拒绝只能由接收方（PC→手机由手机在已固定凭据下接受；手机→PC 由 PC 本机 UI 接受）；取消允许发送方或接收方在未完成时发起；下载只允许接收方且已接受/传输中；上传只允许发送方且已被接受；`saved`/`complete` 只允许接收方本地成功后提交；手机→PC 不得指定别的接收手机，手机不能创建 PC→手机批次。
4. 文件属于该批次、批次方向、权限、有效期、并发上限满足；不满足返回明确错误（08 定 409/403/410）且不改状态。手机 B 的凭据访问手机 A 的批次在列表/详情/下载/取消/接受全不可见、不可操作（两个 `deviceId` 模拟客户端验收）。

### 6.5 任务状态、幂等与回执语义【设计，命名 08 定稿】
- 批次状态（建议）：`pending_accept`（等待接收）→ `accepted` → `transferring` → `verifying` → `saved`；终态 `rejected`、`expired`、`cancelled`、`failed`、`interrupted`（重启/断线，可显示为失败一类；未完成文件可从头重试，沿用同一 `fileId`）。多文件部分成功以逐文件状态为准，批次可显示"部分失败"（派生）；全部文件 `saved` 批次才"已保存"；逐文件 `pending→transferring→verifying→saved|failed`。状态机由服务端串行化（每批次加锁/actor，迁移在锁内比较写入，I/O 不在锁内）；接受 vs 取消/拒绝同时到→先提交者生效，后到者返回当前状态+冲突码；`saved` 后取消不删文件、返回当前状态；过期后接受被拒（`expired`），用服务端时钟。
- **保存确认与回执丢失**：只有接收方完成写入、校验长度+SHA-256、成功关闭/提交（Windows 原子改名；Android SAF 输出流关闭成功且校验通过）才置 `saved`；发送方"成功"=看到 `saved`（或逐文件结果），此前显示"等待对方保存/待确认"。接收方已保存但 `saved` 响应丢失→查询原任务或幂等重发 `saved` 得到 `saved`，不重新下载、不产生第二份；发送方未收到结果同样查询原任务，不新建批次。服务端以 `batchId/fileId` 幂等：重复 `saved`/`complete` 返回同一结果；重复下载返回同一内容不重复落盘。
- **幂等键与重试**：创建批次带客户端生成的 `requestKey`（按设备/方向唯一，建议 24 h 或按批次 TTL）；重复创建返回原批次；文件以 `fileId` 识别，**同名文件不是同一任务**；重试沿用同一 `fileId` 与新 `attempt`，只对 `failed` 文件从头重传，已 `saved` 文件不重传、不重复写入。
- **重启/断线**：服务端启动时把未完成（`transferring/verifying` 等）标 `interrupted/failed`（清理自己创建的临时文件，保留已完成历史），不续传；手机重连对账；`pending_accept` 邀请可按 TTL 有效，但首版不承诺重启后 PC 主动恢复未完成拉取，UI 显示中断并允许重发；Android 进程被杀/后台同理，已保存仍有效。取消/拒绝清理我们创建的 `.part`/暂存；用户已保存成品永不删除。

### 6.6 流式传输、落盘与文件名
- **Windows 落盘**：流式读取请求体 → 在最终目标目录以独占方式创建临时文件（如 `.lanclip-<fileId>.part`，不用用户文件名）→ 固定缓冲（建议 64–256 KiB）循环写并计数+增量 SHA-256 → `Flush(true)` 后核对实际字节数（声明长度须相等）与摘要（未知长度按 08 的 finalize 约定）→ 同目录原子改名到最终名（同卷 `File.Move`；存在绝不覆盖）→ 返回结果。失败只删本轮创建的临时文件并记录，不递归清理目录。最终名由清洗后的建议名生成，已存在则 `name (1).ext`、`name (2).ext`…（保留扩展名；用独占创建/原子改名消竞态；不覆盖原文件）；批次内同名文件依次落不同名并记录实际保存名。
- **文件名安全**：只把建议名当"组件"；剥离路径分隔符/目录部分（拒绝/替换 `/ \`）；去控制字符与 `<>:"|?*`；去尾部空格/点；拒绝 `.`、`..`；拒绝 Windows 保留名（`CON/PRN/AUX/NUL/COM1–9/LPT1–9`，不分大小写、含扩展名形式）；按 UTF-16 ≤255 并保留扩展名截断；清洗后为空用 `file-<fileId 前 8 位>`；保留中文/emoji；始终 `Path.Combine(目标目录, 名)` 后校验结果在目标目录内。SHA-256 只用于一致性，不替代 TLS/凭据认证。
- **未知长度与哈希**：允许发送方先不声明 `sizeBytes`（Android 内容提供方常见），界面显示"已传 N 字节/大小未知"；服务端仍执行实际字节/批次上限；写完后再提交实际长度+SHA-256（finalize；若 08 支持 `Content-Length` 也可提前给），未核对通过不提交成品。无长度也要先检查可用空间（6.7）。双方流式计算 SHA-256；接收端以实际字节核对后才 `saved`；日志可记 fileId/哈希前缀，不写文件内容。Windows 发送：后台异步读源、计数/哈希、流式写出；不整文件入内存；发送前查源存在/可读/未超限；中途源变化表现为长度/哈希不符或读错→按失败处理；原图/任意文件按字节发送，不缩放、不转码、不写剪贴板。
- **Android 接收（SAF）**：下载到应用私有暂存 `files/transfers/tmp/<fileId>.part`（流式、计数、SHA-256、受上限）→ 校验通过 → 经 SAF 创建/写入目标文档（`DocumentsContract.createDocument` 或 `ACTION_CREATE_DOCUMENT` 选定 URI；目录树更适合批量）→ 流式复制 → 关闭输出流并确认字节数 → 标 `saved`；任一步失败不标成功。SAF 无原子改名：失败只尝试删除**本次创建的**文档 URI，删不掉则记录残留并告知用户，绝不删既有文件；关闭失败按失败处理。建议校验通过前不写用户目标（避免坏文件），故需暂存空间（检查应用数据分区）。`takePersistableUriPermission`（目录树或可选时），权限丢失/过期让用户重选，不假设 URI 永久有效。
- **Android 发送**：`ACTION_OPEN_DOCUMENT`（11 起 `EXTRA_ALLOW_MULTIPLE`）或分享 Intent URI 读源；`ContentResolver.openInputStream` 流式读、统计字节、边读边 SHA-256；`OpenableColumns.SIZE` 可空（未知长度）；打开前查授权；进程死亡/授权回收后重试需重选文件（首版不承诺记住单文档 URI）；云端文档慢/未知长度按空闲/整体超时处理；源文件不修改。
- **内存**：禁止整文件读入、Base64 封装、无上限缓冲；固定缓冲；批量时一次一个文件（或 08 的小并发上限）；用 >16 MiB、近上限普通文件验证。

### 6.7 限额、超时与临时空间【建议值，08 定稿】
| 项 | 建议初始值 | 说明 |
|---|---|---|
| 单文件 / 每批文件数 / 批总量 | 4 GiB / 20 个 / 8 GiB | 声明长度时开始前拒绝超限；未知长度按实际字节越界中止并清理；11 多选也受此限；确认页展示数量/总大小 |
| 并发与整体超时 | 每设备同时 1 批 1 文件；整体超时按体积与最低有效速率设定（08 定） | 其他批次排队或拒绝；避免资源争用；不拖垮剪贴板 |
| 邀请 TTL / 接受后开始 | PC→手机 24 h；手机→PC 10 min；接受后 10 min 内开始 | 离线等待有明确超时，超时不可接受，用户可重发；接受后不长期停"已接受" |
| 空闲/连接/请求头超时 | 空闲 30 s 无字节进展→失败；连接 8–10 s、请求头 10–15 s（08 定） | 超时只影响传输与对应任务，不拖垮剪贴板监听/长轮询 |
| 临时空间 | 目标可用空间 ≥ 剩余未保存字节 + 64 MiB；未知长度按单文件上限/批剩余上限预检，写入中周期性（如每 8 MiB）复查 | Windows 查目标卷；Android 暂存卷用 `StatFs`，SAF 目标可用空间无法可靠获知时以写失败为准 |
| 请求体 | v1 全局 16 MiB 不变；传输路由按"单文件上限+小信封"单独配置流式上限，不整包缓冲 | Kestrel 路由级覆盖 `MaxRequestBodySize`；禁止把 16 MiB 套到文件 |

数值是设计起点，不是最终协议；08 须把最终数值、错误码、重试建议写入协议文档，并在 09/10 用 >16 MiB 与近上限体量实测验证。

### 6.8 Android 特有约束
- 前台限制：首版不承诺后台常驻；真正退后台/进程被回收时停止轮询、中止在途，任务标"已中断"；回前台可从头重试，不虚报"已保存"、不长期显示"传输中"。系统选择器/权限弹窗属**暂时切出**：用 `hold` 保持会话并保留待处理邀请/选择；返回时已超时则显示可重试，不丢服务端邀请。
- 待处理邀请在打开保存位置选择器期间保留（服务端状态不变，本地仅记录选择中的批次）；切换保存位置不重置接受状态。
- `targetSdk 36` 分区存储：只用 SAF/MediaStore 公共 API，不申请广泛存储权限（manifest 仅 INTERNET/CAMERA；如确需读取相册缩略图仍走系统选择器/现有 `ImageProcessor`）。
- 分享 Intent 的 URI 授权是临时性的：应用不在前台/进程被杀后不能假设可读；文件分享未配对/未启用时提示先设置后重新分享（大文件不做无界暂存）；图片分享必须在 UI 明确选"发原文件"或"发送到剪贴板"。网络：明文仅用于 v1 剪贴板（保留 `usesCleartextTraffic=true` 或等价仅旧路由策略）；传输只走 TLS 8766；新客户端禁用重定向跟随，防降级。

### 6.9 Windows 线程与资源
- 文件 I/O、哈希、网络读写、目录枚举、可用空间检查都在后台/异步；UI 线程只做对话框、选择器、展示；禁止 UI 线程 `.Result`/`.Wait()`（现有退出 1 s 等待仅限停机）；进度合并节流（如 ≤4–5 次/秒）`BeginInvoke` 回 UI，不能逐块 `Invoke`。
- Kestrel 全程 async 流式；每批状态锁只保护内存迁移，不持锁做 I/O；每批/文件有 `CancellationToken`，取消/停服会中止流并清理。窗口隐藏不影响后台传输；真正退出时中止未完成任务并记录（首版不续传）；保留 Phase 05 的 1 s 停机策略。
- 启动/安全端口失败只降级对应模块（安全监听失败→传输不可用，剪贴板照常），不弹死循环；8765 与 8766 都需防火墙放行（按现有专用/公用策略），未放行时 UI 给明确连接失败提示。**默认/建议项 vs 需评审项**：`§6` 所列均可在 08 细化（8766 TLS、pin/DPAPI、重扫二维码启用、凭据分离、不降级、撤销/隔离、保存位置、状态机/幂等、流式落盘、限额起点）；需用户拍板的是 §8 六项，08 前未确认的不得写成最终行为。

## 7. Phase 07–12 路线、接口与数据模型

### 7.1 阶段表（映射 `06-12-checklist.md`）
| 阶段 | 主要改动 | 主要风险 | 测试门 / 证据 | 本阶段不做 / 明确延后 |
|---|---|---|---|---|
| **07** 先容纳第二个模块 | Windows：`AppHost`、`EndpointHost`、`ShellForm`+侧栏三页+设置/日志；共享层提取（DeviceDirectory/Pairing/AppPaths/Logs）；Clipboard 模块抽取；Transfer 页占位、**传输默认关闭**。Android：`MainActivity` 外壳+底部三 tab（文件占位）、`ForegroundSession`、`ClipboardSync`、`ShareRouter` 雏形；设备页承载配对入口；包/URI/数据不变 | 拆分导致剪贴板/托盘/关闭/同步回归；双击/自启/托盘恢复；Android 重复轮询、tab 切换/语言重建；二维码搬家 | 现有矩阵复跑：RID 27、build 23、安装迁移 50、托盘 40，Android JVM 38/38；v1 脚本（`qa_protocol.py`、`e2e_smoke.py`）不改仍通过；UIA 检查首次打开=剪贴板、切页不重启服务、托盘四项/关闭框/最小化恢复；旧 APK 0.1.4 ↔ 新 Windows、新 APK ↔ 旧 Windows 0.1.4 剪贴板互通；老数据目录复制后启动 | 不启用任何传输路由/凭据；不改数据 schema；不改图标/包名/签名/安装路径；不碰真实安装 |
| **08** 协议与传输安全 | 写定 `docs/PROTOCOL.md` 增量能力+文件协议 v1（端点/字段/状态码/常量/限额）；`ServerIdentity`、`SecureSessionService`、安全会话端点、8766 监听、启用二维码；`TransferService/Store` 状态机骨架与鉴权；`allow-firewall.ps1` 支持安全端口；模拟客户端与状态机测试 | TLS/证书/DPAPI/pin 引导漏洞；旧 token 越权；明文/密文串线；第二端口占用/防火墙；`/api/info` 兼容；中间件顺序 | Python 模拟客户端（真 TLS）：正确 pin 成功、错 pin/改证书拒绝、无凭据/旧 token/跨设备拒绝且不泄露元数据；8765 文件路由 404 且无信息；明文打 8766 握手失败；邀请/接受/拒绝/取消/过期/重复/乱序/回执丢失/幂等；A/B 隔离；日志/产物无令牌/票据/文件名/路径；`openssl s_client` 核对 TLS 版本；旧 v1 回归 | 未完成安全会话与设备验证前仅限隔离/回环，不向真实用户开放；不要求真机（真实 SAF/TLS 09/10 验）；不写 UI 细节定稿 |
| **09** 手机 → 电脑 | Android 文件页（SAF 单文件/`ACTION_OPEN_DOCUMENT`）+ `TransferApi`(TLS)+提交元数据/轮询/上传；Windows 待接收邀请 UI（来源/文件名/数量/总大小/保存位置可改/接受/拒绝）、`TransferSaver` 流式落盘/校验/原子改名/防重名、进度/取消、结果 | 未知长度、SAF 授权、整文件入内存、覆盖/穿越、磁盘满/校验失败残留、UI 线程卡顿、拒绝仍发正文、伪成功 | 模拟客户端+首次真机：拒绝时 0 正文、取消/断网/断点、无覆盖、无重名、哈希双向一致、`.part` 可追踪清理、剪贴板同时可用；>16 MiB 普通文件实传并记录大小/耗时/峰值内存/源与目标 SHA-256；Windows UI 自动化确认不冻结；复制文字/切页/最小化不受影响 | 不做 PC→手机、多选、批量、分享文件（11）；不承诺后台/续传 |
| **10** 电脑 → 手机 | Windows 选文件/拖入→选择并确认目标手机→创建邀请；Android 前台轮询本设备邀请→接受并选保存位置→下载→暂存校验→SAF 写入→`saved`；离线等待/超时/取消；PC 托盘隐藏时收到手机请求恢复窗口；手机 B 隔离 | Android 后台/选择器切出、邀请游标/重复、未知长度、SAF 写入失败残留、伪成功、设备隔离、通知失效仍可应用内处理 | 模拟双手机+真机：A 可见可接受、B 不可见/不可下载/不可取消；保存位置选择器期间邀请保留；切后台无假送达；PC 托盘隐藏收到请求可恢复；重名/空文件/中文 emoji/原图字节一致；超时/取消/断网状态一致；剪贴板无文件记录 | 不做多选/批量/分享（11）；不做后台推送/通知服务、断点续传 |
| **11** 日常体验与正式图标 | 多选/批次队列、逐文件结果、总进度、取消、仅重试失败（从头）；最近传输/打开所在位置/清理记录；Android 分享单/多文件、图片"原文件/剪贴板"选择、保留文本分享；Windows 拖放仅确认不静默；按用户选定方向产图标（矢量源、Windows 多尺寸 ICO/简化托盘图标、Android 自适应前景背景/单色/兼容资源）；zh/en 文案同步 | 批次复杂化与重试重复写入；分享 URI 权限/重复 Intent；图标多尺寸/托盘可读性；文案缺 key；Android "打开所在位置"受 SAF 限制 | 矩阵行 1/4/5/6 组合：多文件逐项哈希、部分失败只重试失败且已完成不重复；重复分享 Intent 不重复发送；图标预览（Windows 16/24/32 实际尺寸、深浅任务栏、Android 圆形/圆角方形/单色）；`LocaleFilesTest` 等文案测试；真实安装截图核对；Android 打开/定位失败有明确说明 | 不做文件夹、PC↔PC、手机↔手机、公网、后台常驻；不改变包名/签名/URI/安装目录/数据路径；旧图标资源到定稿前保留 |
| **12** 验收、升级、回滚 | 全矩阵实跑；0.1.3/0.1.4→新版升级与回滚；确认 `data\transfers`、`data\security`、`Downloads\LanClip` 接收文件全程保留；更新 PROTOCOL/README/CHANGELOG/QA 报告；版本与产物；防火墙/安装脚本最终核对 | 脚本触碰用户数据/接收文件；旧安装被覆盖；升级丢配对/历史/语言；回滚删已收文件；证据未脱敏/未标未验证 | 执行 transfer-contract 全矩阵（标明设备/系统/版本/真实网络或模拟）；至少一轮真实 Android↔Windows 双向哈希校验；升级/回滚哨兵（历史、设备、设置、`history.json`/`media`/`devices.json`/`settings.json`/`seq.txt`、`data\transfers`、`Downloads\LanClip` 文件逐字节/哈希不变）；既有剪贴板/自启/托盘/安装回滚套件不删；最终 EXE/APK 绝对路径、版本、SHA-256；日志/截图脱敏检查；未验证项明确列出 | 不承诺动态插件、微服务、全量重写、跨重启续传、后台常驻、公网中转、PC/手机互传、文件夹、远程发现、自动更新服务 |

### 7.2 接口草图（C#，拟定，非生产代码）
```csharp
// windows/App/AppModule.cs + Shared/...（拟定；07 定形，08 细化传输接口）
public interface IAppModule { string Id { get; } /* "clipboard"|"transfer"|未来模块 */ Task StartAsync(ModuleContext ctx, CancellationToken ct); Task StopAsync(CancellationToken ct); }
public interface IHttpModule { void MapRoutes(IEndpointRouteBuilder routes, EndpointKind kind); } // LegacyV1Http / SecureHttps
public sealed class ModuleContext { public required AppPaths Paths { get; init; } public required SettingsStore Settings { get; init; } public required IDeviceDirectory Devices { get; init; } public required IShellInbox Inbox { get; init; } }
public interface IDeviceDirectory {
    IReadOnlyList<DeviceView> GetViews(TimeSpan onlineWindow);
    DeviceRecord? AuthenticateLegacyToken(string token);                  // 只用于 8765 v1 路由
    bool TryGetSecureBinding(string deviceId, out SecureBinding binding); // 文件能力门槛
    event Action<string>? DeviceRevoked;                                  // 模块自清理任务/Inbox
    bool Revoke(string deviceId);                                         // 删 v1 哈希 + 安全绑定 + 事件
}
public interface IShellInbox { IReadOnlyList<InboxItem> GetItems(); void Publish(InboxItem item); event Action? Changed; } // PendingInvite/ReceivedFile/FailedTransfer；剪贴板页/侧栏/托盘只订阅
// windows/Modules/Transfer/ITransferService.cs（本机 UI 与端点共用；08 定稿）
public interface ITransferService {
    event Action<TransferBatch>? BatchChanged;
    Task<TransferBatch> CreateOfferAsync(string receiverDeviceId, IReadOnlyList<SourceFile> files, CancellationToken ct);
    Task<TransferBatch> AcceptIncomingAsync(string batchId, string? newSaveDirectory, CancellationToken ct); // PC 本机
    Task RejectIncomingAsync(string batchId, CancellationToken ct);
    Task CancelAsync(string batchId, CancellationToken ct);
    Task<IReadOnlyList<TransferBatch>> GetRecentAsync(int limit);
    Task RetryFailedAsync(string batchId, CancellationToken ct);          // 仅从头重传失败文件
    Task ClearRecordsAsync();                                             // 只删元数据/临时物，不删成品
}
```

`EndpointKind` 决定监听：`LegacyV1Http` 只注册 8765，`SecureHttps` 只注册 8766；`TransferModule` 不实现 `LegacyV1Http`；`ClipboardModule` 首版不实现 `SecureHttps`（剪贴板不迁 TLS）。

### 7.3 接口草图（Java，拟定，非生产代码）
```java
// shell/ForegroundSession.java（拟定；LanClipApp 懒创建并持有，进程内唯一）
public final class ForegroundSession {
    void onShellStarted(); void onShellStopped(); // MainActivity.onStart / onStop（无活动 hold 才停；有 hold 延迟）
    Hold hold(String reason, long maxMs);         // SAF/权限弹窗的受控宽限，超时自动释放
    void addListener(Listener l);                 // 连接态、401、Inbox 变化；页面只订阅
    ApiClient clipboardApi();                     // v1 明文，仅剪贴板（HTTP 8765）
    TransferApi transferApi();                    // 仅已固定证书的 TLS（8766）+ 文件凭据
}
```

其余组件：`ClipboardSync`（原 `SyncController` 的轮询/退避/401/协议处理，由 Session 启停，不持有 Activity）；`TransferCoordinator`（邀请轮询、状态机、上传/下载队列、重试、Inbox，不依赖 Fragment）；`TransferApi`（流式 `HttpsURLConnection`、SPKI pin、文件凭据、禁重定向，不复用整包缓冲的 `ApiClient`）；`SaveTarget` 接口（`createTarget → openOutput → commit/abort`，Android 用 SAF 实现）；`DeviceBindingStore`（Keystore 包装的 pin/凭据存储，与 `lanclip_prefs` 旧键隔离）。

### 7.4 数据模型草图（高层，字段名 08 定）
```jsonc
// data\transfers\tasks.json（拟定；仅本机；原子替换；不进日志）
{ "version": 1, "eventSeq": 42, "batches": [{
    "batchId": "b_…", "requestKey": "…", "direction": "phone_to_pc", // 或 pc_to_phone
    "senderId": "d_…", "receiverId": "pc",                           // 或手机 deviceId
    "state": "saved", "createdAt": 0, "expiresAt": 0, "updatedAt": 0, "eventSeq": 41, "seen": true,
    "files": [{ "fileId": "f_…", "displayName": "…", "sizeBytes": 123, "mime": "…", "sha256": "…",
        "state": "saved", "bytesTransferred": 123, "attempt": 1, "errorCode": null,
        "savedName": "…", "savedLocation": "…" }] // 本机保存路径/Android content URI；仅本地元数据，不写日志
}] }
// data\transfers\cursors.json: { "d_<deviceId>": 41 }   // 每设备独立文件事件游标，与剪贴板 seq.txt 无关
// data\security\secure-devices.json: { "d_<deviceId>": { "credentialHash": "…", "scopes": ["transfer"], "createdAt": 0, "revokedAt": null } }
```

- 09/10 首版可先单文件，模型保留 `files[]` 与逐文件状态，11 起开放多选；任务历史保留上限（建议 200 条已完成）在 08/11 定，超出只裁元数据、绝不删成品。`eventSeq` 为传输专用计数器（独立于 `seq.txt`），服务端按设备维护游标，手机只看到自己的批次变化。

### 7.5 明确不做 / 不承诺（首版）
- 不做动态插件/插件市场/运行时热插拔；不做微服务/多进程/全量重写/更换技术栈。
- 不做文件夹、PC↔PC、手机↔手机、多电脑互传、陌生设备发现（mDNS 等）、公网中继/云盘、自动更新服务；不做跨重启续传、按字节断点续传、后台常驻下载（Android 必须前台）、Android 通知推送、自动保存/打开/执行、源文件预览/转码/压缩、文件内容进剪贴板。
- 不在 07–12 把剪贴板迁到 TLS，不保证旧明文剪贴板的机密性，不承诺旧设备能用文件能力；图标定稿前保留旧资源，不改包名、签名、URI scheme、安装目录、数据路径；产品名暂用 LanClip。

## 8. 待用户评审的决策（6 项）

| # | 决策 | 选项 | 建议 | 影响 / 未决时 |
|---|---|---|---|---|
| 1 | TLS 端口、证书与旧设备启用流程 | A：8765 保留 v1 HTTP；新增 8766 HTTPS（同 Kestrel）；自签 P-256+DPAPI；QR 加 `fp/安全端口`，旧设备**重扫二维码**启用（票据一次性）。B：8766 留旧 HTTP、8765 升 TLS（不推荐：破坏旧端默认端口）。C：同端口 ALPN/探测分流（不推荐：复杂无收益） | **A**；旧设备重扫二维码（而非仅 6 位码/旧 token）；防火墙放行 8765+8766 | 影响防火墙/安装脚本、二维码与配对页/设备页交互；选 B/C 会改变 07–10 工作量与旧端兼容。阻塞 07 占位/08 开工 |
| 2 | 默认保存位置与是否每批询问 | Windows：Downloads\LanClip（可改）vs 每次重选 vs 记住上次；Android：SAF 目录树（记住授权）vs 每次逐文件保存；是否允许默认位置不询问直接接受 | Windows 默认 Downloads\LanClip（Known Folder，可重定向），每批可改；Android 首次选择并记住目录树，可更改；每批接受前显示保存位置 | 影响接收邀请 UI、原型、Android 权限与"打开所在位置"；也是卸载/回滚不删的边界 |
| 3 | 目标选择 UX（发给谁、怎么确认） | A：先选文件→确认框/面板选目标并核对文件/大小→发送。B：先选设备→再选文件。C：拖入/分享直接发默认设备（**不采用**：易误发）。Android 图片分享的"原文件/剪贴板"选择位置 | **A**：Windows 选文件/拖入→确认框（目标设备+文件列表+总大小）；Android 文件页/分享→确认面板；绝不静默发送、不默认群发 | 影响原型与 09/10/11 互动实现；选 B 需调整文件传输页信息层级 |
| 4 | 图标方向与风格 | 三套候选：双设备互联 / 双向流动 / 模块组合；风格（线性/面性、冷色/双色、是否保留蓝绿品牌色、托盘单色简化程度）；要求不依赖剪贴板、文件夹、字母细节或既有品牌标志；提供 Windows 16/24/32、深浅任务栏、Android 圆形/圆角方形/单色预览 | 待 06 图标候选与并排对比图评审后选定；倾向同时表达"设备协作+双向流动"、16 px 可辨且托盘可单色化的方案；定稿前保留旧资源 | 决定 11 的图标资源替换与 README/安装器截图；不改包名/签名/URI/安装目录/数据路径；未决前不替换 `app.ico`/launcher |
| 5 | 产品名 | 保持 **LanClip**；备选名仅记录、未采用（如 LanFlow、邻传、LANDeck） | **保持 LanClip**（暂用并延续到 12）；未来更名须单独立项评估包名、签名、`lanclip://` URI、安装目录与数据路径兼容 | 改名牵动旧安装/配对二维码/数据目录与用户认知成本；本阶段不建议，不影响功能设计 |
| 6 | 首版限额与过期默认值 | 建议：单文件 4 GiB / 批 20 文件 / 批 8 GiB / 每设备同时 1 批 1 文件 / 邀请 TTL PC→手机 24 h、手机→PC 10 min / 接受后 10 min 开始 / 空闲 30 s / 暂存余量 64 MiB | 接受上述起点，08 写定时按实测微调；如常传大视频可评估提高单文件上限 | 影响 08 协议常量、09/10 限额/超时用例、接收前空间检查与 UI 文案（"超过上限"）；未定前 08 以建议值实现并标明可调 |

> 建议评审顺序：1（安全/端口，阻塞 07 占位与 08 开工）→ 2、3（交互原型）→ 4、5（品牌）→ 6（协议常量，08 定稿前给结论即可）。

## 9. 验证与验收策略

### 9.1 测试分层
| 层 | 内容 | 运行方式 / 现有基础 | 不能证明什么 |
|---|---|---|---|
| L1 单元（纯逻辑） | 文件名清洗/保留名/重名后缀；状态机迁移与竞争；幂等/回执丢失；字节计数/哈希流；SPKI 指纹/pin 比较；限额/空间检查；授权矩阵 | Windows 现有 `tests/windows/IntegrityRidTests` 控制台单测风格（可加 `TransferUnitTests`）；Android JVM JUnit（已有 8 个测试类：`ClipTest`、`ImageMathTest`、`LimitedReaderTest`、`LocaleFilesTest` 等） | 系统 TLS、SAF、真实 HTTP 栈、UI 线程/托盘 |
| L2 模拟客户端（无需真机） | Python 假手机 A/B：真实 TLS（`ssl`）+ 真实 HTTP 8765/8766；旧 v1/新安全配对；能力查询；邀请/接受/拒绝/取消/过期；上传/下载（流式、>16 MiB、chunked 未知长度、慢流/断流、错哈希、超限）；回执丢失/重复；跨设备访问；错 pin/改证书/旧 token；手机 B 隔离 | 新建 `tests/transfer/`（复用 `qa_protocol.py` 的 HTTP/配对经验但不改旧脚本）；可脚本化断网/半途断开；独立数据目录与端口 | Android Conscrypt/Keystore、SAF 权限/URI、分享 Intent、Activity 生命周期/后台行为 |
| L3 Windows 系统集成 | 真实剪贴板、托盘注册/恢复/关闭框/`--minimized`、拖放、文件/保存对话框、最小化到托盘时传输、UIA 可读的进度/取消/条幅、通知失效路径 | 现有 `test-tray-registration.ps1`（UIA+PostMessage）、`test-install-migration.ps1`、`test-build-safety.ps1` 与新增 UIA 脚本；真实 Windows 桌面、隔离实例 | Android 行为；真实跨设备网络性能 |
| L4 真机/模拟器（Android+Windows） | Android 平台 TLS/pin、Keystore、SAF（OpenDocument/Tree、persistable grant、云端/未知长度、输出失败/残留）、分享单/多文件、图片选择、前台→选择器→后台/重建、真实 Wi-Fi/热点、两手机 A/B；最终至少一轮真实 Android↔Windows 双向哈希校验 | 仓库记录此前无手机/模拟器；09 前准备真机或 AVD；测试配对与隔离数据 | —（最终验收必须包含） |
| L5 升级/回滚/安装 | 0.1.3/0.1.4→新版→回滚的数据/配对/自启/接收文件保留；脚本对含 `data\transfers`、`data\security`、`Downloads\LanClip` 哨兵的处理 | 复用/扩展 `test-install-migration.ps1`、`test-build-safety.ps1`，全部隔离目录/端口/数据副本 | 不覆盖用户当前安装/数据；接收文件用哨兵与哈希核对 |

### 9.2 最低验收矩阵映射（对 `transfer-contract.md`）
| 验收用例 | 模拟/自动覆盖（无需真机） | 需要真实 Windows / Android（或模拟器） |
|---|---|---|
| 双向普通文件、空文件、中文及 emoji 文件名、同名、多文件、原图 | L1 文件名/重名/空文件；L2 假手机双方向完整传输并逐文件比对源/目标 SHA-256，部分失败重试、原文件不被覆盖 | 真机 SAF 源/目标、原图按字节（不经压缩/裁剪）、Android 与 Windows 实际哈希、多选系统选择器 |
| >16 MiB、接近上限、超限、未知长度 | L2 生成 20–64 MiB 及近上限合成文件流式传；chunked 无长度；服务端/客户端实际字节上限；采样 Windows 进程工作集峰值，Android 记录内存曲线；记录至少两种体量的大小/耗时/峰值内存/双向哈希 | Android 真实内容提供方（云端/未知长度）与大文件读写、SAF 写入耗时/可用空间；真机内存/耗时 |
| 未配对、旧令牌、错误设备、变更证书、撤销配对 | L2：无凭据/错误凭据/仅 v1 token 访问文件（401/404 且无任务元数据）；错 pin/替换证书（握手失败）；手机 B 列表/详情/下载/接受/取消全拒绝；撤销后旧凭据失效；8765 文件路径无信息 | Android 撤销后 401/重新启用流程、Keystore 中 pin 实际行为、真实扫码更换证书后的 UI |
| 拒绝、取消、断网、磁盘不足、校验失败、回执丢失 | L2+L1：拒绝后无正文；取消/断流终态与临时文件清理；磁盘不足用限容目录/注入写失败（仅测试目录/测试实现）；错哈希/截断不落成品；回执丢失后重复请求不产生第二份、查询恢复 | 真实断网（飞行模式/Wi-Fi 断开）、真实满盘/权限失败、Windows 目标目录不可写/占用、Android SAF 输出流关闭失败与残留说明 |
| 两台手机同时配对，电脑点名发其中一台 | L2 两个假客户端 A/B（独立凭据与游标）：B 看不到/不能接受/不能取消/不能下载 A 的任务；剪贴板历史、`seq.txt` 与文件事件互不影响（传输期间复制文字仍同步） | 两台真实手机（或 1 真机+1 模拟器）联调：各自只收自己的邀请；角标不串；剪贴板仍双向可用 |
| 传文件时复制文字、切页、打开系统文件选择器、Windows 最小化 | Windows：L3 UIA 检查最小化到托盘/恢复、传文件时剪贴板不冻结、进度/取消可用；Android 生命周期用模拟器/真机；L1/L2 验证两循环独立、切页不重复启动（日志/测试钩子断言） | 真机打开 SAF 期间邀请保留；切后台不虚报送达；返回重试；不重复轮询；Windows 真实最小化/托盘与拖放 |
| 新旧两端交叉、升级及回滚 | L2 旧 v1 客户端对新 Windows；新客户端旧端降级路径用旧版 exe/旧 APK 在隔离环境验证；L5 升级/回滚副本 | 真实旧版安装/旧 APK 与新版交叉（剪贴板可用、旧端无文件 UI、新端提示升级）；升级/回滚后接收文件与数据不丢；旧版无法使用文件能力 |

### 9.3 无真机时怎么测、什么必须真机/模拟器
- 无真机可完成并作为证据：全部 Windows 服务端逻辑与真实 HTTP/TLS 交互（假手机）、状态机/幂等/越权/隔离、流式大文件（合成文件）、Windows UI/托盘/剪贴板/最小化自动化、安装/回滚脚本、旧 Windows 隔离副本对模拟客户端的 v1 回归；Android 纯 Java 逻辑（文件名/状态机/限额/`PairLink` 新参数/JSON/pin 纯逻辑）用 JVM 单测。
- 必须真机或 Android 模拟器（AVD）：平台 TLS/证书校验实际行为、Keystore/加密存储、SAF 选择器/目录树/授权持久化/输出流关闭失败/云端文档未知长度、分享单/多文件与图片选择、Activity 生命周期/切后台/进程重建/语言重建、真实 Wi-Fi/热点吞吐/耗电、角标（若后续有）。**当前无真机，09 前需准备一台真机或可运行 AVD；仅 JVM 单测不算真机验收。**
- 必须真实 Windows 桌面：托盘图标确认与真实鼠标（Phase 05 仍有物理交互待验）、拖放、系统文件/文件夹选择器、最小化到托盘后的传输、系统通知/气泡、防火墙规则；可在隔离实例做，不碰生产实例。
- 无法用模拟替代的最终判据：至少一轮真实 Android+Windows 双向文件哈希校验（transfer-contract 要求），记录设备/系统/版本/真实网络类型；模拟结果单独标注"模拟"。

### 9.4 测试环境与安全
- 隔离：独立 `--data-dir`（如 `%LOCALAPPDATA%\LanClipTrayAB\phaseNN\...` 或临时目录）、空闲端口（如 18765/18766）、独立测试配对/设备名、专用测试接收目录；**不读写真实 `%LOCALAPPDATA%\LanClip\data`、已安装 0.1.3、用户真实 Downloads 与真实配对**。测试数据用合成文件；剪贴板测试前备份、结束后恢复；只清理本轮创建并核实身份的进程/目录/端口，不按进程名批量结束。
- 脱敏：日志/报告/截图不含令牌、票据、二维码内容、完整路径、敏感文件名（报告用 fileId/哈希前缀/扩展名或合成名）、凭据；错误信息不进日志原文；不提交用户数据/证书 PFX/凭据/日志。真实设备测试前征得同意并只用测试配对。故障注入（大文件/断点/磁盘不足/证书错误）只在测试环境/测试目录，不得留生产后门；如加环境变量须默认关闭、文档注明（沿用 Phase 05）。测试结束核对端口释放、进程退出、临时文件清理或明确保留路径、用户原文件哈希不变。

### 9.5 每阶段证据要求
- 每阶段单独提交：提交号、修改文件清单、命令与通过数、失败/跳过项；真实设备/模拟/单元分别标注；不能只说"编译通过"。09/10 记录实际文件大小、耗时、Windows 峰值内存（采样方法）、Android 内存/存储观测、源与目标 SHA-256、网络类型、设备型号/Android 版本/Windows 版本；超限/故障记录实际错误码与 UI 状态。
- 12 记录：升级前/后数据清单与哈希（历史、设备、设置、seq、接收文件哨兵）；回滚后同上、接收文件仍存在；旧功能回归（剪贴板、自启、托盘恢复、安装回滚）；最终 EXE/APK 绝对路径、版本、SHA-256 与未验证项。阶段门禁：07 无传输路由可被外部访问；08 未通过模拟安全测试前不向真实设备开放；09/10 任一验收行失败即不得进入下一阶段（除非明确记录为已知问题并获同意）。

### 9.6 本设计稿（Phase 06）的验收
- 交付物：本文件 `docs/roadmap/06-architecture.md`；并行交付的界面原型与三套图标候选在 `docs/design/phase-06/`（不在本文范围）。本阶段**未改生产代码、资源、安装数据**，未提交/推送；评审后可再按决策结果微调本文。
- 评审通过标准：§8 六项有明确选择或"按建议"；§1 现状与基线 `964d4be` 代码一致；§2 保留/提取/新增与风险被接受；§5 数据兼容边界、§6 安全边界与"不承诺"被接受；§7 顺序/测试门可执行；§9 验证覆盖 transfer-contract 全矩阵与真机待验项。评审后 07 首先实施外壳与模块抽取（不启用传输），08 把最终协议写入 `docs/PROTOCOL.md` 并开始安全会话实现；本文与 08 协议冲突时以 08 协议文档为准，本文相应修订并注明。
