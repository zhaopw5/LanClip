# Phase 06-R3：LanClip 模块化架构与文件传输方向设计（第三轮定向复审修订稿，设计稿，未实现）

> 基线：`d1db9cb`（Phase 06-R2 交付：本文件 06-R2 版、UI v1.2、A–F 图标与 F 推荐、评审入口）；**06-R3 仅在 d1db9cb 之上定向修订源文件变化检测语义与测试/决策条目**（另对 `transfer-contract.md` 仅加一句哈希范围澄清）。源码/协议现状：Windows/Android 0.1.4、协议 v1、Android versionCode 5；按 `docs/windows-tray-phase05.md`，已安装生产版仍是 0.1.3，0.1.4 仅隔离验证构建。
> 性质：**Phase 06-R3（第三轮定向复审修订）仍为设计稿：只改设计文档，不改生产代码/资源/图标/托盘实现/模块化架构，不部署，未开始 Phase 07，不提交/推送；仍待复审/用户批准后才进入 07**。§1 为实际源码观察；§2 之后为提案。标记：**【现状】**观察行为、**【设计】**建议目标、**【建议值】**待 08/评审确认的默认值。**本文不替代 Phase 08 最终协议**：文件传输端点、字段、常量与状态码以 08 更新后的协议文档为准。
> 已通过的 06-R/06-R2 约定保持不变：模块化单体；`LegacyClipboardHost`(HTTP 8765) 与 `SecureTransferHost`(HTTPS 8766) **两个独立宿主** + `HostSupervisor` 的独立启停/健康/日志/重启/回滚与故障隔离；托盘实现；Phase 07 占位与 07–12 阶段拆分；数据/端口/路径兼容；峰值空间公式；post-12 剪贴板 HTTPS 路线；TTL 两方向自创建起 10 分钟；离线规则；Android 单电脑；不新增离线历史；文件 401/403 只清文件侧；角标 incoming pending、三态运行时单态、Android 固定底栏/安全区、预计需预留空间；A–F 六候选与 F 推荐（暂不替换正式图标）；产品名 LanClip。**06-R2 中“源指纹漏检由传输哈希兜底 / 最终以 SHA-256 校验作为源版本依据”的不准确表述已按 06-R3 删除并修正（§6.5/§6.6/§8/§9）。**
> 06-R3 本轮增量：区分**源文件版本检查（source-version check；文件属性+身份，best-effort，不保证识别全部内容变化）**与**传输完整性检查（integrity check；SHA-256/长度，仅证明本次发送/接收/落盘字节一致，不证明源版本、不能检测内容替换）**；保留接受后、正式传输前的**整批预检/整批 0 字节失败**；新增**每个文件开始读取前再次 revalidate** 与**正式传输期间后续文件变化时的部分失败/失败且无文件、已 saved 保留不追溯**语义；更新 §7.1/§8/§9 测试门与决策（含多文件后续源文件变化、原地覆盖属性不变不承诺检测）；**不重写已通过的模块拆分、双宿主、`HostSupervisor`、托盘与 07–12 结构**。配套：`06-12-checklist.md`、`transfer-contract.md`、`06-design-review.md`、`06-ui-prototypes.md`、`06-icon-candidates.md`、`docs/PROTOCOL.md`、`docs/windows-tray-phase05.md`。

> **06-R4 勘误（05-R4/R4-05，仅文档修正；不改变已通过架构）**：Android 元数据字段名以平台 API 为准——文件名/大小用 `OpenableColumns.DISPLAY_NAME`、`OpenableColumns.SIZE`；修改时间用 `DocumentsContract.Document.COLUMN_LAST_MODIFIED`，**按内容提供方能力读取，兼容字段缺失和空值**；缺失字段不臆造，按实际可用字段尽力检测。源文件属性检查仍为 best-effort，传输校验不能证明邀请时源版本。角标验收示例统一：W1/W4/A1 为“本机有待确认接收邀请”的示例；A4 隐藏底部导航并固定显示接收/拒绝操作；真实角标仅统计本机待确认的接收邀请；阶段 07 无真实邀请，角标为零且不显示。

## 0. 结论摘要

1. **模块化单体（modular monolith）**：剪贴板为第一模块，文件传输为第二模块；外壳装配共享服务与模块，**模块只做编译期注册**。不做动态插件/插件市场、微服务、多进程拆分或全量重写；技术栈保持 .NET 10 / WinForms / Kestrel 与 Java 17 / AndroidX / Material。
2. Windows：一个进程、一个 `ShellForm`、一个托盘宿主，加**两个相互独立的 Kestrel 宿主**——`LegacyClipboardHost`（独立 `WebApplication`，HTTP 8765，仅 v1 身份+剪贴板）与 `SecureTransferHost`（独立 `WebApplication`+TLS，HTTPS 8766，仅安全会话+文件）。二者分别启动/停止/重启/健康/日志/回滚：一个端口占用、启动异常或停止/重启**不拖垮另一个**。`/api/info` 的能力/安全端口是 legacy 宿主输出的**静态 hint**；HTTPS 挂了只是文件不可用。Phase 07 只启动 legacy 宿主，**不创建安全宿主、不监听 8766、无文件路由/凭据**。
3. Android：单 `MainActivity` 外壳 + 底部导航（剪贴板/文件/设备）；**底部导航固定在屏幕底部**，发送/接收/拒绝等操作栏固定在底部安全区，中间内容独立滚动（§4.2）；`ForegroundSession` 是进程内唯一连接宿主，统一前台生命周期与两条独立循环（剪贴板 v1 长轮询、文件安全会话轮询）。**首版一次只配对/连接一台电脑**（与现有 `Prefs` 单组 host/port/token 一致）；切换电脑须断开当前连接再重新扫码/配对。不新增后台 Service，不开放手机入站端口。文件角标只统计**本机作为接收方**的待确认邀请（incoming pending invitations；发送方等待对方接受不占角标）。
4. 数据兼容优先：既有文件/字段/路径/日志名/安装目录/自启/包名/签名/配对 URI 全不动；新状态不写进旧文件（旧版整对象回写会丢字段）。新数据只放 `data\transfers\`、`data\security\`、`logs\transfer.log`，且**仅在文件能力启用后懒创建**；Phase 07 不产生这些数据。Android **不新增离线剪贴板历史持久化**。
5. 文件本体绝不进剪贴板历史/`history.json`/`media\`/`seq.txt`。Windows 接收默认存系统 Downloads 的 `LanClip` 子目录（可改），Android 存 SAF 用户选择位置；已保存文件不在应用数据目录内，不随更新/回滚/日志清理/清空历史/清理记录删除。**空间**：Android 下载暂存 S 与最终 SAF 文件 S 在复制期间并存，**峰值 = S + S**；批次总需求 ≈ `ΣS + Smax + 64 MiB`（应用私有卷 ≥ `Smax+64 MiB`，目标卷保守按 ≥ `ΣS+Smax+64 MiB`）；Windows 在目标目录 `.part` 后原子改名，峰值 ≈ `ΣS+64 MiB`（不双份）。**接收确认/队列显示「预计需预留空间」**（Android 目标卷 `ΣS+Smax+64 MiB`、应用私有卷 `Smax+64 MiB`；A4 具体数值由 UI 文档给）。
6. 安全：文件、文件名、邀请、结果、文件凭据只走已固定服务端身份的 TLS；明文 HTTP 仅承载 v1 剪贴板。旧 v1 令牌不能访问文件路由、不能单独换文件凭据；旧端看不到文件能力；不静默降级、不做 TOFU、不接受变更后的证书。**文件路由 401/403 只清文件凭据/安全绑定与未完成文件任务，保留仍有效的 v1 剪贴板 token/配对与同步；只有 v1 剪贴板端点自身 401 才走既有断开流程**。PC 端「解除配对/撤销设备」（删 v1 token 哈希+安全绑定+未完成任务）才使该设备剪贴板也失效。剪贴板迁 HTTPS 仅列为 post-12 后续路线（§7.6），不纳入 07–12、不改变本轮协议。
7. 邀请与离线：邀请有效期**两方向均 10 分钟（从邀请创建时间起算，不因接受/预检/重试/开始传输延长）**；接受后 10 分钟内开始；空闲 30 s；过期不可接受、可重发。**PC→手机**：允许对已配对但离线的手机创建邀请，界面显示「等待对方接受/离线等待」，10 分钟内上线可见并可接受；超时/可取消，不虚报送达。**手机→PC**：电脑（服务端）不在线时不能发送（无本地队列、不虚报），提示「电脑不在线」。手机 B 不得见/操作手机 A 的任务。**发送等待三态**（等待对方接受/正在发送/等待对方保存）在设计对照稿可同屏，真实运行时只显示当前单态，三者都不是成功；**文件角标只统计本机作为接收方的待确认邀请**（incoming pending invitations；发送方等待对方接受不占），不统计历史/已接收/传输中/失败/占位。
8. **源文件版本检查与传输完整性检查（06-R3 修正）**：创建邀请时发送方记录每文件**源指纹（文件属性+身份：解析路径/URI、size、mtime、稳定身份；Windows 卷序列+文件 ID、Android document URI+元数据）**；不预读全文 hash、不做快照/版本库/持续监控；只做**尽力（best-effort）的常见变更检测**（不存在、删除/移动/重命名、身份变化、大小或 mtime 变化等），**不能保证识别所有内容变化**（原地覆盖且 size/mtime/身份不变时可能漏检，不承诺检测、不作为验收失败）。接受后、正式传输前做**整批预检**（逐文件 revalidate）：任一变化 → **整批 0 字节失败**、旧邀请失效不可再接受、接收端不保存/不残留、无旧重试、不自动重发/新建邀请，提示「源文件已变更或不存在，请重新选择文件并发送新邀请」；**“整批 0 字节失败”只适用于正式传输前的预检**。正式传输开始后：**每个文件开始读取前再次 revalidate**；后续文件在读取前/读取中检测到源文件属性/身份变化 → 停止发送该文件与剩余未发送文件，**已 saved 文件保留、不追溯/不回滚/不重传**，结果可为部分失败或失败且无文件（取决于已保存数量），未保存的不得显示已保存；变化文件的旧「重试」不可用，只能重新选择文件/新建邀请。**读取失败（读错、URI 失效/授权丢失）单独按读取/传输失败处理**（08 定错误码/文案；不复用「源文件已变更或不存在」、不称完整性失败；同样停止该文件及剩余未发送文件、已 saved 保留不追溯）。**SHA-256/长度校验只属于传输完整性检查**：仅证明本次发送/接收/落盘字节一致、未在链路/写入中损坏，**不能证明字节是邀请创建时版本，也不能兜底检测源文件内容替换**；源版本变化、读取失败与完整性失败是不同失败原因。TTL 仍从创建时间起算 10 分钟，不因预检/重试延长。
9. 顺序：07 外壳/模块抽取 + 统一占位页（传输关闭）→ 08 协议与双宿主安全（模拟客户端）→ 09 手机→电脑 → 10 电脑→手机 → 11 多选/分享/图标 → 12 全矩阵、升级、回滚；post-12 另立剪贴板 HTTPS 安全升级。首版不承诺文件夹、PC↔PC、手机↔手机、多电脑、后台常驻、跨重启续传、公网中转、Android 离线历史持久化。图标保留 A–F 六套、不再新增候选；**F「双屏一线 / Screen Link」为当前推荐**（待用户确认，暂不替换正式应用图标/资源，阶段 11 才定稿）；产品名保持 LanClip。

## 1. 现状：代码依赖与约束（观察到的代码）

### 1.1 Windows 实际依赖
| 文件（约行数） | 实际职责与依赖（观察） | 迁移含义 |
|---|---|---|
| `windows/Program.cs`（147） | 解析 `--data-dir/--port/--minimized/--no-elevate`；建 `AppPaths/Logs/SettingsStore/L10n`；按 DataDir 哈希建单实例互斥量与 `_show` 事件；`Application.Run(new MainForm(...))`；全局异常写日志 | 仍是唯一入口；装配移到 `AppHost`，此处只做进程引导 |
| `windows/UI/MainForm.cs`（2042） | **实际组合根 + 外壳 + 剪贴板页 + 设备/二维码页 + 托盘 + 生命周期**：构造 `DeviceStore/HistoryStore/PairingService/ClipboardService/ClipServer`（L124–128）；500 ms 计时器刷新设备/配对码/二维码；`WndProc` 分发 `WM_CLIPBOARDUPDATE`→`_clipboard.OnClipboardUpdate()`、`TaskbarCreated`、托盘回调；`OnLoad` 启服务；`OnFormClosed` 停服务（最多等 1 s）、保存设备、释放托盘；关闭框/最小化到托盘/`--minimized` | 最大重构风险点；拆外壳与页面时**先搬移、不改行为**；Phase 05 托盘确认、关闭框、恢复路径必须原样通过 |
| `windows/Core/ClipServer.cs`（631） | **现状**：单个 Kestrel 宿主 + 6 条路由 + 中间件（异常/局域网来源/访问日志/错误格式）+ Bearer 鉴权 + 配对 + 剪贴板幂等 + 历史/剪贴板写入，全在一个类；依赖 `DeviceStore/HistoryStore/PairingService/ClipboardService/settings` | 只抽为 legacy 宿主 `LegacyClipboardHost` + 共享身份 + `ClipboardEndpoints`；安全/文件宿主 `SecureTransferHost` 08 新增（目标为**两个独立宿主**，见 §3.2）；v1 响应形状、状态码、错误码逐字节兼容；16 MiB 等 Kestrel 配置只留在 legacy 宿主 |
| `windows/Core/DeviceStore.cs`（169） | `devices.json` 列表；`Create` 生成 64 位十六进制 token，仅存 SHA-256；`Authenticate` 固定时间比较；在线状态来自内存 `_runtimeSeen`（仅鉴权成功时更新，重启清零）；`GetViews(35s)`；**无撤销/重命名/删除** | 保留格式与哈希方案；新增撤销、事件、独立安全绑定存储（不能加字段进 `devices.json`） |
| `windows/Core/PairingService.cs`（139） | 6 位码仅内存；TTL 600 s；配对成功/过期/手动轮换；按来源 IP 计失败，60 s 内 5 次→封 60 s；从不记录配对码 | 保留 v1 语义；安全启用票据是新增一次性机制，不能削弱原轮换与限流；配对码 600 s 与邀请 TTL 10 分钟是两件事 |
| `windows/Core/HistoryStore.cs`（488） | 内存列表 + `history.json`（`nextSeq`+`clips`）+ `seq.txt` 高水位 + `media\`；最多 200 条，裁剪时删对应媒体；`QueryAsync` 长轮询；事件 `ClipAdded/Cleared/PersistenceError`；`AddText/AddImage` 持久化 `clientId/deviceId` | 留在剪贴板模块；`seq.txt` 只服务剪贴板；文件模块不得读写这些文件 |
| `windows/Services/ClipboardService.cs`（535） | 读写剪贴板；时间窗+指纹抑制回环；敏感剪贴板标记跳过；`ApplyFromRemoteAsync` 切回 UI 线程；写前检查 `MaxTextChars`；`Notice` 事件；依赖 `Control` 与 `HistoryStore` | 留在剪贴板模块；消息分发改由外壳消息通道转发，逻辑不动 |
| `windows/Services/ImageUtil.cs`（495） | `MaxTextChars=100000`、`MaxImageBytes=10 MiB`、仅 PNG/JPEG、真实解码校验与规范化 | 留在剪贴板模块；文件按原字节传，不复用缩放/转码 |
| `AppPaths.cs`(132)/`AppSettings.cs`(99)/`Logs.cs`(122)/`L10n.cs`(137)/`Models.cs`(70)/`Network.cs`(111) | 数据目录解析与 marker；`settings.json`；3 个日志 `app/server/clipboard.log`（UTF-8，2 MiB+1 份 `.1`）；`locale/*.json` 回退；Clip/Device 模型；`NetworkGuard`（回环、RFC1918、链路本地、100.64/10、IPv6 ULA/链路本地）与候选网卡排序 | 提取为共享层，只增不改；不改解析优先级/日志格式/来源限制；`NetworkGuard` 逻辑两宿主各用一份；日志增加 host 标记与 `transfer.log` |
| `UI/TrayIconHost.cs`（348）/`TraySupport.cs`（124）/`Services/AutoStart.cs`（37） | 原生 `Shell_NotifyIconW` + `Shell_NotifyIconGetRect` 确认（`NotAttempted/Confirmed/Unconfirmed/Failed/Removed`）；`TaskbarCreated` 重建；自启写 `HKCU\...\Run\LanClip` = `"<exe>" --minimized` | Phase 05 成果原样保留；只扩展托盘菜单来源，不改确认/降级逻辑 |
| `UI/SettingsDialog.cs`（367）/`LogsDialog.cs`（187）/`Theme.cs`（631）/`ClipCard`/`DeviceRow`/`AppDialog`/`ChoiceDialog` | 设置：电脑名、端口、语言、自启、数据目录显示、退出；端口变更由 MainForm 回调重启服务并回滚；日志窗固定 3 个文件 | 仍是外壳级对话框；日志窗扩为 4 项；端口变更只重启对应宿主并只回滚该宿主；主题/卡片复用，不另起视觉 |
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
- 只有一种 v1 令牌且不区分能力；文件路由不能复用 `Authenticate` 成功作为唯一授权，必须有独立凭据与 scope；**文件凭据失效不能牵连 v1 剪贴板配对**。
- `devices.json/settings.json` 由旧版**整对象读出再写回**：新字段回滚后会被旧版静默丢弃；因此安全绑定、传输配置必须放新文件。
- Android 只有一个 Activity、一个 `SyncController`；页面化后若各页启停/各建连接会重复轮询、丢失邀请或重复发送；现有 `ApiClient` 整包缓冲不能用于文件；现有日志/接口/数据没有文件概念，传输必须用独立事件、独立游标、独立文件，不得借用 `seq`。
- Android 只有一组 `Prefs` 配对（host/port/token/deviceId），无多电脑列表；历史仅内存、图片缓存 `files/media` 持久存在；现有 `clearPairing` 只清 5 个键、不清 `files/media`，也无「清空历史」动作——离线历史/缓存清理是 06-R 新约定（07/11 实现），不新增正文持久化。

## 2. 保留 / 提取 / 新增

| 现状文件 / 类 | 处置 | 目标归属（拟定名） | 风险与兼容注意 |
|---|---|---|---|
| `UI/MainForm.cs` | 拆为外壳+页面 | `App/ShellForm`、`App/SidebarNav`、`Modules/Clipboard/ClipboardPage`、`Modules/Transfer/TransferPage`、`Modules/Device/DevicesPage` | **高风险**：2000 行混合职责；托盘/关闭框/单实例/WndProc 搬移出错会重演 Phase 05；07 只做机械抽取，UIA/托盘脚本须原样通过 |
| `Core/ClipServer.cs` | 拆为 legacy 宿主+共享身份+剪贴板业务；安全/文件宿主 08 新增 | `App/LegacyClipboardHost`（独立 `WebApplication`，HTTP 8765，v1 only）、`App/SecureTransferHost`（08，独立 `WebApplication`+TLS，HTTPS 8766）、`Shared/Identity/IdentityEndpoints`、`Modules/Clipboard/ClipboardEndpoints`；文件路由归 `TransferEndpoints` | **高风险**：v1 响应/错误/中间件顺序/`/api/info.latestSeq`/幂等窗/`clientId` 保持；16 MiB 等 Kestrel 配置只属 legacy；路由不得跨宿主；`SecureTransferHost` 在 07 不创建、不监听 |
| （新增）`App/HostSupervisor` 与双宿主生命周期 | 新增 | `App/HostSupervisor`：分别持有两宿主；独立 Start/Stop/Restart、`Stopped/Starting/Running/Failed` 健康状态（端口、lastError、startedAt）、host 事件与日志、端口变更/重置的逐宿主回滚 | **高风险（新增）**：双宿主绑定/状态——8766 被占/启动异常/停启不得拖垮 8765，反之亦然；不得共享 `WebApplication`/Kestrel/DI；每宿主独立短超时停机；需端口占用与独立重启测试 |
| （新增）安全会话与文件凭据 | 新增 | `Shared/Security/{ServerIdentity,SecureSessionService}`、`SecureSessionEndpoints`；`data\security\` | **高风险（新增）**：文件路由 401/403 只清文件凭据/安全绑定与未完成文件任务，**不得清仍有效的 v1 剪贴板配对**；PC 撤销设备才删 v1 token 哈希；票据/凭据/私钥不泄露 |
| `Core/DeviceStore.cs` | 提取并增量增强 | `Shared/Devices/DeviceDirectory` | `devices.json` 字段/哈希方案不变；新增 `Revoke(deviceId)`（同时删 v1 哈希+安全绑定+事件）、`ResetFileAuthorization(deviceId)`（只删文件侧）、配对/在线事件；安全绑定另存 |
| `Core/PairingService.cs` | 保留在共享层 | `Shared/Identity/PairingService` | v1 码轮换/限流不变；08 的"启用文件"票据独立一次性，不能复用/放宽旧码校验 |
| `Core/HistoryStore.cs` | 留在剪贴板模块 | `Modules/Clipboard/HistoryStore` | 文件记录严禁进入；`history.json`/`seq.txt`/`media\` 零 schema 变化；只允许剪贴板模块引用 |
| `Services/ClipboardService.cs`、`ImageUtil.cs` | 留在剪贴板模块 | 同名 | 回环抑制/敏感跳过/图片规范化不动；消息入口改为外壳转发的事件；文件通道不复用图片转码 |
| `Core/AppPaths.cs`、`AppSettings.cs`、`Logs.cs`、`L10n.cs`、`Models.cs`、`Network.cs` | 提取到共享层，只增不改 | `Shared/Configuration/AppPaths`、`Shared/...` | 不改解析优先级与创建时机；新目录属性懒创建；`NetworkGuard` 须分别用于两个宿主；日志加 host 标记/`transfer.log` |
| `UI/TrayIconHost.cs`、`TraySupport.cs`、`Services/AutoStart.cs` | 保留在 Windows 外壳/平台层 | `App/Tray/...` | 不碰 `NIM_ADD`/`GetRect`/状态机/`TaskbarCreated`/关闭框规则；托盘菜单由命令源拼装；未确认托盘绝不隐藏 |
| `UI/SettingsDialog.cs`、`LogsDialog.cs`、`Theme.cs`、卡片/对话框 | 保留并增量扩展 | 外壳级设置/日志窗/共用 UI | 端口变更只重启对应宿主并只回滚该端口，不连带重启另一宿主；支持逐宿主恢复默认端口；日志窗 3→4 项；文案走 `L10n` |
| Android `MainActivity.java` | 拆为外壳 + 三个 Fragment | `shell/MainActivity`、`clipboard/ClipboardFragment`、`transfer/TransferFragment`、`device/DevicesFragment` | **高风险**：1123 行；`singleTop`、分享过滤器、默认剪贴板、语言切换重建、`onNewIntent` 都要保留；页面不再各自持有 `SyncController`；07 文件页为占位 |
| Android `SyncController.java` | 提取为剪贴板循环，生命周期上移 | `clipboard/ClipboardSync` + `shell/ForegroundSession` | 轮询参数/退避/401/协议处理保留；启停只由 `ForegroundSession` 决定；`hold` 防止 SAF 选择器误停；v1 401 才清配对 |
| Android `ApiClient.java` | 保留为 v1 客户端；新增安全客户端 | `shared/net/ApiClient`(v1)、`transfer/TransferApi`(TLS)、`shared/net/PinnedTls` | 现有类整包缓冲，**不得**用于文件；新客户端流式、只信 pin、拒绝降级；旧 v1 行为不变 |
| Android `Prefs/LogStore/I18n/LocaleCatalog/BaseActivity/SettingsActivity/LogsActivity` | 共享/平台层，增量扩展 | 同名或 `shared/` | 单电脑：`lanclip_prefs` 旧键与写入方式不变（旧 APK 仍能读配对）；文件凭据放独立 Keystore 存储；文件 401 不清 `lanclip_prefs`；断开/切换电脑清文件凭据+缓存；日志加 `transfer.log`；语言入口仍在 |
| Android `PairActivity/PairLink/ServerAddress` | 设备模块，兼容式扩展 | `device/PairActivity`、`shared/net/PairLink` | 旧二维码仍能配对；新码仅在 query 追加可选字段；新客户端扫旧码仅启用剪贴板；切换电脑=断开当前+重新扫码 |
| Android `ClipboardReader/ImageProcessor/ImageMath/Clip/ClipAdapter/MediaStore/ClipImageProvider` | 留在剪贴板模块 | `clipboard/...` | 不动读取/敏感标记/压缩/导出 Provider；分享分流放到 `ShareRouter`；不新增离线正文存储；`files/media` 清理规则按 06-R |
| Android `LanClipApp.java` | 进程引导，持有 `ForegroundSession` | `shell/...` | Application 只创建宿主，不自行启动同步；07 不创建 TransferCoordinator |
| **新增（Windows 传输）** | — | `Modules/Transfer/{TransferModule,TransferService,TransferStore,TransferEndpoints,TransferPage,TransferSaver}`、`Shared/Shell/InboxService` | 安全会话与传输状态是全新代码；先接口+模拟测试，再接 UI；07 只保留占位页，不启用任何文件路由/凭据 |
| **新增（Android 传输）** | — | `shell/{ForegroundSession,ShareRouter}`、`transfer/{TransferFragment,TransferCoordinator,TransferApi,TransferStore,TransferTask,TransferSaver,SafSaveTarget}`、`shared/secure/DeviceBindingStore` | 流式、SAF、前台生命周期、Keystore 凭据、峰值空间与单电脑切换均需真机/模拟器验收；07 只有占位 `TransferFragment` |
| 脚本：`build-windows.ps1`、`install-windows.ps1`、`allow-firewall.ps1`、`deploy.ps1`、`android/scripts/build-android.ps1` | 保留；08/12 最小改动 | 同路径 | 防火墙放行 8765 与 8766（07 只需 8765）；`data` 的"绝不删除"规则覆盖 `data\transfers`、`data\security`；不得读取/清理用户保存目录 |

**五个最需盯的风险**：① `MainForm`/`MainActivity` 拆分牵动已修好的托盘、关闭与同步生命周期；② `ClipServer` 拆为两宿主时 v1 兼容或路由/限额串线（16 MiB 误伤流式上传、文件路由误挂 8765）；③ 令牌作用域与信任引导（旧 v1 令牌换不到文件权限，首次启用须在场确认）；④ **双宿主绑定/状态**：端口占用、启动异常、停止/重启必须互不拖垮，健康/日志/回滚各自独立；⑤ **文件 401 误清剪贴板**（只清文件侧；v1 401 才走既有断开）与 Android 峰值空间不足时的伪成功。

## 3. 目标模块化架构

### 3.1 原则与非目标
- **模块化单体（modular monolith）**：单进程、单可执行/单 APK；模块是**编译期装配**的代码单元（接口+实现+自有数据+自有页面），不是运行时插件；**不做动态插件加载、插件市场、微服务、多进程拆分、DI 框架重写或全量重写**。
- 依赖单向：`App shell / composition root → Modules → Shared`。Shared 只放真正共享项：身份、配对、会话、安全凭据、配置、日志、本地化、Inbox 抽象、网络来源限制；**Shared 不引用模块，模块之间不互相引用**。
- 剪贴板和传输各自拥有 UI、数据、任务状态、循环/后台任务与失败处理；剪贴板数据模型不因传输改变；模块关闭或不可用时剪贴板照常工作。Windows 仍单 csproj（先以目录+命名空间强制边界，不急于拆程序集）；Android 仍单 `app` 模块+包分层。

### 3.2 Windows 依赖方向（两个独立宿主）
```
                    Program.cs（进程引导：单实例、异常、L10n、Run）
                                    │
                     App/AppHost（组合根：共享服务 + 模块 + 外壳）
                                    │
                  App/HostSupervisor（独立启动/停止/重启/健康/回滚）
              ┌─────────────────────┴──────────────────────────┐
              ▼                                                ▼
   LegacyClipboardHost（独立 WebApplication）      SecureTransferHost（独立 WebApplication；08+；07 不启动）
   HTTP 8765；仅 v1 身份 + 剪贴板路由              HTTPS 8766；仅安全会话 + 文件路由
   16 MiB/请求头/KeepAlive 等独立 Kestrel 配置     流式限额/空闲超时/TLS 等独立 Kestrel 配置
   独立中间件/健康/日志(host=legacy)               独立中间件/健康/日志(host=secure)
   IdentityEndpoints + ClipboardEndpoints          SecureSessionEndpoints + TransferEndpoints
              └─────────────────────┬──────────────────────────┘
                                    ▼
   Shared：AppPaths, SettingsStore, Logs, L10n, DeviceDirectory, PairingService,
           ServerIdentity, SecureSessionService, InboxService
   Modules：Clipboard（Page + ClipboardService + HistoryStore）
            Transfer（Page + TransferService + TransferStore + TransferSaver）
   （剪贴板不知道 Transfer；Transfer 不读写 history.json/media/seq.txt；两宿主不共享 WebApplication/Kestrel/DI）
```

- `AppHost` 创建共享服务、注册模块、创建 `HostSupervisor` 与 `ShellForm`；`ShellForm` 不再 `new DeviceStore/HistoryStore/ClipServer`（替换 `MainForm` L124–128 的装配）。
- **两宿主各自独立**：`LegacyClipboardHost` 拥有自己的 `WebApplication`/Kestrel，只映射 v1 身份（`/api/ping`、`/api/pair`、`/api/info`）与剪贴板路由（`/api/clips`、`/api/media/{id}`）；`SecureTransferHost` 拥有另一个独立 `WebApplication`/Kestrel + TLS，只映射安全会话与 `/api/transfer/v1/*`。二者不共享 `WebApplication`、DI 容器、监听或请求限额；`NetworkGuard`/错误格式/访问日志只是各自装配的同类中间件（不是同一实例）。**不是同一 Kestrel 的两个 Listen 端点。**
- 启动/停止/故障隔离：`HostSupervisor` 对每个宿主分别 try/catch、分别持 `CancellationToken`、分别启动（互不等待、互不依赖）；任一端口绑定失败/启动异常/运行时崩溃只把该宿主标 `Failed`（端口、lastError），另一宿主继续服务。停止/重启只作用于该宿主；停一个不等待/不取消另一个；退出时各自短超时停机，一个卡住不阻塞另一个或进程退出（沿用 Phase 05 的 1 s 思路）。每宿主有健康状态与事件，状态/启停/重启/回滚写 `app.log` 并带 `host=legacy|secure`；v1 访问日志仍写 `server.log`，安全/传输日志写 `transfer.log`。
- 端口变更/恢复默认：legacy 端口沿用 `settings.json.port`（默认 8765）；安全端口放 `data\security\config.json`（默认 8766）。改哪个端口只重启对应宿主；新端口失败只把该宿主回滚到旧端口并报错；**不连带重启/回滚另一宿主**。各自可「恢复默认端口」（8765 / 8766）。8765 改了需手机更新地址/重扫码（既有行为）；8766 改了新端可从 v1 `/api/info` 拿到新 `securePort` 并对新端口重新校验同一 `fp`（pin 不匹配则硬失败并要求重新扫码确认），安全宿主不变更证书身份。两端口都需防火墙放行（07 仅 8765）。
- `/api/info` 的能力/安全端口提示由 **legacy 宿主**输出、是**静态 hint**（来自配置/模块注册，不探测 `SecureTransferHost` 健康）：08+ 文件能力启用时始终带 `capabilities`/`securePort`，即使安全宿主当前 `Failed`；手机拿到 hint 后尝试 TLS，失败只显示「文件服务暂不可用，剪贴板仍可用」。07 文件能力未启用 → 无该 hint/能力；旧客户端忽略未知字段。`/api/info` 仍由剪贴板提供 `latestSeq`（`IInformationContributor`）。
- 07 范围：只启动 `LegacyClipboardHost`；**不创建 `SecureTransferHost`、不监听 8766、无文件路由、无安全会话端点、无文件凭据、无 `data\security`/`data\transfers` 新建**；文件功能由 `TransferModule` 的特性开关置关闭，页面显示统一占位（§4/§5.6）。08 在隔离开关下引入 `SecureTransferHost` 供模拟测试；09/10 逐方向开放真实用户功能。

### 3.3 Windows 新增组件职责（拟定）
| 组件 | 职责 | 不做什么 |
|---|---|---|
| `App/AppHost` | 组装共享服务/模块/`HostSupervisor`/`ShellForm`；启动顺序不依赖任一宿主成功；退出顺序：停模块任务与传输→逐宿主停机→保存设备与日志 | 不写业务路由、不碰剪贴板内容 |
| `App/HostSupervisor` | 分别持有 `LegacyClipboardHost`/`SecureTransferHost`；逐宿主 Start/Stop/Restart、端口变更与回滚、独立 `CancellationToken` 与短超时；健康 `Stopped/Starting/Running/Failed`（端口、lastError、startedAt）；`HostChanged` 事件供设置/设备页/托盘显示；日志带 `host=`；一宿主异常不向外抛出到另一宿主 | 不映射路由、不解析任务、不因一个宿主失败而停止另一个或阻塞退出 |
| `App/ShellForm` | 唯一窗口与托盘；侧栏/页头；`Navigate(PageId)`；**待确认邀请角标**（只统计本机作为接收方的待确认邀请 incoming pending invitations；发送方等待对方接受不占；不统计历史/已接收/传输中/失败/占位）；关闭框/`--minimized`；单实例激活；窗口消息分发；显示宿主/文件服务状态（用户文案，不暴露栈/端点） | 不直接读写 HistoryStore/TransferService（经页面/命令）；不直接启停宿主（经 HostSupervisor） |
| `App/LegacyClipboardHost` | 独立 `WebApplication`/Kestrel，HTTP 8765；加载/绑定端口；v1 身份+剪贴板路由与中间件；v1 限额（16 MiB、请求头 32 KiB、KeepAlive 3 分钟）与访问日志 `server.log`；`/api/info` 静态 hint 输出；健康状态 | 不挂文件/安全会话路由；不含 Transfer/安全会话业务（不引用 `TransferService`/`SecureSessionService`）；不读安全宿主状态 |
| `App/SecureTransferHost` | 独立 `WebApplication`/Kestrel + TLS，HTTPS 8766；安全会话+传输路由与流式独立配置（单文件/批次限额、空闲/整体超时，不套 16 MiB 整包）；TLS 身份；健康状态；日志 `transfer.log`；可选无认证 `GET /api/transfer/v1/health`（仅 TLS，只返回服务名/协议，供独立健康核查，08 定） | 不挂 v1 身份/剪贴板路由；不读取 `HistoryStore`/`seq.txt`；07 不创建/不监听 |
| 共享身份与安全（`IdentityEndpoints`、`ServerIdentity`、`SecureSessionService`、`SecureSessionEndpoints`） | v1 `/api/ping`、`/api/pair`、`/api/info` 与旧令牌鉴权；配对码轮换/限流；TLS 身份生成/DPAPI 保护/SPKI 指纹；启用票据、文件凭据签发/校验/撤销/仅文件授权重置、scope；`data\security\secure-devices.json`；文件 401/403 只拒文件请求 | 不签发 v1 token 给文件用；不挂文件业务路由；不因文件凭据失败撤销 v1 token；不处理文件字节/任务状态 |
| `Shared/Shell/InboxService` | 聚合模块发布的 `InboxItem`（待接收邀请、新保存接收文件、失败任务），向角标/剪贴板页条幅/托盘命令提供只读视图与 `Changed`；**角标只取本机作为接收方的待确认邀请（`PendingInvite`，incoming pending invitations；发送方等待对方接受不算）**，已接收/失败/进行中只用于条带/最近文件/提示，不计角标 | 不持久化剪贴板数据；不读写传输文件 |
| `Modules/Clipboard/ClipboardModule` | 向 `LegacyClipboardHost` 注册剪贴板端点/页面/历史/剪贴板服务/托盘"同步当前剪贴板"命令；向 `/api/info` 提供 `latestSeq` | 不感知传输/安全会话；不在 07–12 注册 `SecureHttps`（剪贴板不迁 TLS） |
| `Modules/Transfer/{TransferModule,TransferService}` | 向 `SecureTransferHost` 注册 TLS 路由、页面、状态机与任务编排（创建/接受/拒绝/取消/过期/失败/重试、**源版本指纹（文件属性+身份，非内容哈希；best-effort）记录、正式传输前整批预检、每文件读取前复验、重试复验、传输中变更尽力检测**、保存确认、幂等、回执查询、重启标中断）；发布 Inbox；07 仅占位，不注册路由/任务 | 不挂明文监听；不碰剪贴板历史与 `seq`；不做流式字节搬运本身 |
| `Modules/Transfer/{TransferStore,TransferSaver}` | `data\transfers\tasks.json`/`cursors.json` 原子读写、加载/恢复已完成/标记未完成/清理不动成品；空间预检与峰值核算；独占 `.part`、流式写入+计数+SHA-256、校验、防重名改名、只清自己创建的临时文件 | 不写 transfers 之外数据；不存文件内容；不整文件入内存；不覆盖既有文件、不自动打开/执行 |
| `Modules/Transfer/TransferPage` | 发送目标选择与确认（含离线已配对手机「等待对方接受/离线等待」）；**发送等待三态（等待接受/正在发送/等待对方保存）运行时只显示当前单态**，三者都不是成功；接收邀请（来源/文件/数量/总大小/保存位置/「预计需预留空间」/接受/拒绝）；进度/取消；最近传输；重试失败（失败项；源指纹变化后旧重试不可用，仅显示「重新选择文件并发送新邀请」）；源文件变更提示「源文件已变更或不存在，请重新选择文件并发送新邀请」；打开所在位置、清理记录；07 占位态 | 不阻塞 UI 线程做 I/O；不直接持有 Kestrel 请求对象；不显示端口/端点/票据等技术细节 |

### 3.4 Android 目标组件与单一前台会话
```
LanClipApp（进程）
  └─ ForegroundSession（进程唯一；LanClipApp 懒创建，不自行启动）
        ├─ 生命周期：shell onStart/onStop；hold(reason, 上限) 仅给 SAF/权限弹窗的受控宽限
        ├─ 认证：v1 剪贴板 401 → 既有断开流程（清 Pairing 回配对页）；文件 401/403 → 只清文件凭据/任务/安全绑定提示，v1 配对与同步保留
        ├─ ClipboardSync ── ApiClient(v1, HTTP 8765) ── 内存历史（不持久化）→ ClipboardFragment
        └─ TransferCoordinator（07 不启动）── TransferApi(TLS 8766+pin+文件凭据) ── TransferStore → TransferFragment（07 为占位页）
MainActivity 外壳（底部 剪贴板/文件/设备；顶部 语言/日志/设置；ShareRouter）
PairActivity（配对/启用文件）· SettingsActivity · LogsActivity（次要 Activity，保持可返回）
```
- `ForegroundSession` 拥有唯一连接状态、v1 `ApiClient` 与 `TransferApi`（或共享连接池/凭据源）；`ClipboardSync` 与 `TransferCoordinator` 各自拥有独立游标、轮询节奏、退避与状态机，但启停由 Session 统一控制，进程内各仅一个实例。`onStart`→`onShellStarted()`；`onStop`→`onShellStopped()`（有活动 hold 则延迟到释放/超时）；`onDestroy` 且 `isFinishing`→`release()`；`onNewIntent` 只交 `ShareRouter`，不重启同步。**07 只有 ClipboardSync + 占位页，不创建 TransferCoordinator/TransferApi、不连 8766。**
- **首版单电脑**：`Prefs` 只有一组 host/port/token/deviceId，`ForegroundSession` 只对应一台电脑；设备页只显示当前电脑，不提供多电脑列表/切换器。切电脑 = 先「断开」（沿用既有断开流程清 `lanclip_prefs` 配对、清当前进程历史与 `files/media`）→ 回 `PairActivity` 重新扫码/配对；同时清除旧文件凭据、旧文件任务元数据/暂存与 pin；旧电脑上的设备记录/绑定仍需在该电脑「解除配对/撤销」才删除。不会自动迁移或并行连接。
- **文件 401/403 与 v1 401 分流**：文件请求收到 401/403 → 只清文件凭据/安全绑定（本地）、未完成文件任务与文件 Inbox；**保留服务器身份 pin**（重新启用时仍按同一 `fp` 校验）与 **`lanclip_prefs` 配对**；停止文件轮询并提示「文件传输授权已失效，请重新扫码启用（剪贴板仍可用）」；**不停止 `ClipboardSync`**。v1 剪贴板端点自身 401 → 既有 `onUnauthorized` 流程（清配对→回配对页）。PC 端完整撤销设备会同时删 v1 token 哈希，因此随后 v1 401 仍会触发既有断开。
- **剪贴板离线语义（首版不新增离线历史持久化）**：文字历史仍只在内存，不新增数据库/文件；**当前进程已加载的列表**在暂时离线/断网时保留显示，并标注「仅本次打开期间」；冷启动且电脑不在线时没有历史，显示「离线，连接电脑后查看」；重新连上后按既有游标/快照同步。`files/media` 保留为剪贴板图片缓存：**清空历史、断开、切换电脑、清缓存（系统清缓存/应用清数据）时清除**；缓存不是正文历史，不作为离线文字记录保存。Windows 仍由本地 `history.json` 提供离线历史（本机服务）。
- SAF 选择器/权限弹窗：启动前 `hold("picker", 120_000)`，结果回调后释放；hold 期间保持循环；超时或真正后台且无 hold 时停止轮询、中止在途请求，进行中任务标「已中断/待重试」，不显示伪成功、不长期停在传输中；首版不用前台 Service。
- `ShareRouter`：`ACTION_SEND`/`ACTION_SEND_MULTIPLE`→文字走剪贴板；图片弹「发原文件/发送到剪贴板」选择；其他文件走传输确认面板；旧文本/图片分享保留；未就绪时提示先配对/启用，不把大文件塞进 Prefs/`files/pending`。07 文件分享（非文字/图片）不执行传输，提示占位文案。`DeviceFragment` 承担当前电脑配对、连接状态、文件启用状态、断开/重新扫码启用、语言/日志/设置入口；`PairActivity` 负责旧码配对与新码安全配对/启用；`PairLink` 兼容两种码。切语言重建 shell 并保持当前 tab；传输文案进共享词典（`transfer.*`），`LocaleFilesTest` 校验 zh/en 对齐。

### 3.5 第三个模块如何接入（无需改剪贴板数据模型）
1. 新建 `Modules/<Name>/`（Android `com.lanclip.app.<name>`）与 `<Name>Module`/Fragment，只依赖 Shared 接口；自建 `data\<name>\` 存储与（若敏感）TLS scope；在 `AppHost` 注册处加一行（Android 在导航配置加一项+Fragment）；共享层只增加真正共享的 scope。
2. 新模块向**对应宿主**注册路由组：默认只能 `SecureTransferHost`（`SecureHttps`）；`LegacyClipboardHost` 仅供 v1 身份/剪贴板，不接纳新模块明文路由。经 `InboxService` 发布未读项，自建页面/任务状态/失败清理；不得写 `history.json`、`media\`、`seq.txt` 或剪贴板 `seq`。
3. 剪贴板不新增依赖：历史模型、`/api/clips`、`/api/media`、回环抑制均不变。示例：将来加"局域网待办/片段"= `Modules/Notes/` + `data\notes\notes.json` + `/api/notes/v1/*`（TLS，独立宿主路由组）+ 侧栏/Tab 一项 + Inbox 贡献，剪贴板零改动。
4. 关闭开关：迁移期由 `AppHost` 模块列表/特性开关控制（`TransferModule` 在 07 关闭：不注册路由/页面操作，仅占位；`SecureTransferHost` 不创建）；关闭=不创建/不注册，不是运行时卸载程序集；模块/宿主失败只影响自己的导航项、能力与 Inbox 项。

## 4. 导航、壳层与跨页 Inbox

### 4.1 Windows
- `ShellForm`：左侧固定侧栏 **剪贴板 / 文件传输 / 设备**（文件传输项**角标只统计本机作为接收方的待确认邀请** incoming pending invitations；发送方等待对方接受不占角标；不统计历史/已接收/传输中/失败/占位），底部 **设置 / 日志**；页头保留品牌、连接状态、**语言切换按钮**（现有 `CycleLanguage` 行为）；内容区为可替换 UserControl；设置/日志仍模态；不新增顶层窗口。首次启动/升级后首次打开默认 **剪贴板**。配对二维码与配对码从剪贴板页迁到 **设备** 页（地址下拉、二维码、6 位码、换一个码、已配对设备）；剪贴板页保留连接状态与"添加设备"入口（跳设备页）。
- 剪贴板页：保留历史列表、点卡片回写、同步当前剪贴板、清空历史、空状态、敏感剪贴板提示；本地 `history.json` 离线可用（Windows 本机服务）。文件能力启用后顶部增加 **"最近接收"条带**（来自 Inbox，见 4.3），"查看全部"跳文件传输页；07 无此条带。
- **文件传输页（Phase 07 占位）**：统一占位态，无文件选择/拖入/发送/接收/接受/拒绝/取消等操作，文案「文件传输将在后续版本启用，剪贴板不受影响」；不显示端口/宿主/端点等技术信息；侧栏入口保留；设备页显示「文件传输未启用」。
- 文件传输页（09/10 起）：发送区（选文件/拖入 → 目标手机确认框；**已配对但离线的手机也可选** → 发送后显示「等待对方接受/离线等待」，10 分钟内上线可见并可接受；超时/可取消；不虚报送达）；**发送等待三态**：等待对方接受 / 正在发送 / 等待对方保存——设计对照稿 W7 可并排三态，**真实运行时同一时刻只显示当前单态**，三者都不是成功，只有接收端保存并回执才显示「已保存」；待接收邀请区（来源、文件名、数量、总大小、保存位置+更改、**「预计需预留空间」**、接受/拒绝、剩余有效期）；进行中（进度、已传字节、取消）；最近传输（逐文件结果、仅重试失败项、打开所在位置、清理记录；**源指纹变化后旧重试不可用**）；**源文件在邀请后变更/不存在**时提示「**源文件已变更或不存在，请重新选择文件并发送新邀请**」，旧邀请/旧重试失效（§6.5）；该检查只比较文件属性+身份（best-effort，不保证识别全部内容变化；不预读全文、无快照；SHA-256 仅证明传输/落盘字节一致，不证明源版本，§6.5）；读取失败（读错/URI 失效/授权丢失）单独按读取/传输失败，不复用源文件文案、不称完整性失败；默认保存位置显示并可改。拖入只预填确认框，不静默发送。
- 设备页：二维码/配对码/地址；设备行显示在线、平台、最近活动、文件能力状态（按 §5.6 统一口径：「文件传输未启用」「对方版本不支持」「需重新扫码启用」「文件服务暂不可用」「可传文件」）；**解除配对/撤销设备**（确认后移除 v1 令牌哈希+安全绑定+未完成任务，剪贴板也失效）；另有"重置文件授权"（只清安全绑定+文件任务，保留剪贴板配对）；为已配对旧设备显示"启用文件传输"二维码/票据；显示各宿主健康摘要（如「剪贴板服务：运行中 / 文件服务：暂不可用」）与端口（不向普通文案暴露端点细节）；不做重命名等额外功能。
- 托盘：Phase 05 确认机制、`--minimized`、关闭框、隐藏后再次启动恢复、`TaskbarCreated` 全保持；菜单保留 **打开 LanClip / 同步当前剪贴板 / 查看日志 / 退出**；模块可追加：有待确认邀请时显示"待接收文件（N）"（**N=本机作为接收方的待确认邀请数，与角标同源；发送方等待不占**），点击 `ShowFromTray()` 并 `Navigate(Transfer)`；通知/bubble 仅作提示，失败或未确认托盘时应用内角标与剪贴板页条幅仍可处理。**文件服务/宿主失败不影响托盘与剪贴板同步**；托盘/设备页可显示「文件服务暂不可用」，但不得只靠通知。
- 单窗口/单服务：切页只切视图，不新建服务、不重启监听/宿主；剪贴板同步与传输在最小化/隐藏到托盘期间继续（进程活着）；真正退出时中止未完成任务并记录，下次启动标"已中断"，不续传（6.5）。

### 4.2 Android
- `MainActivity` 为唯一主 shell：底部导航 **剪贴板 / 文件 / 设备**（Material `BottomNavigationView`），顶部保留语言 chip、日志、设置；`SettingsActivity`/`LogsActivity` 仍为次要 Activity。首次启动（未配对）仍进 `PairActivity`；已配对首次默认 **剪贴板** 并恢复原历史/同步。切 tab 不触发网络启停；进程存活期间保留各 tab 滚动/输入状态（`hide/show` 或 ViewPager2，具体控件原型定）。**Android 平台行为（06-R2）**：底部导航栏**固定在屏幕底部**（不随内容滚动、不被内容顶出）；发送/接收/拒绝等操作栏**固定在底部安全区域**（`WindowInsets` 处理手势条/三键导航留白）；中间内容独立滚动、不把底栏顶出、不在底栏下方留重复空白；A3/A4 等步骤页隐藏底栏、改用底部固定操作栏（细节以 UI 文档为准）。**「文件」角标只统计本机作为接收方的待确认邀请**（incoming pending invitations；本机发送等待对方接受不占；不统计历史/已接收/传输中/失败/占位）。
- 剪贴板页：原 `activity_main` 迁入 `ClipboardFragment`（发送手机剪贴板、发送图片、历史、复制、刷新/重试、离线条、前台说明）；文件能力启用后顶部增加 **收到文件条幅**（"收到 N 个文件 · 查看"→文件 tab）；不把文件放进 `Clip` 列表、不改 `ClipAdapter` 模型。**离线历史**：A2 等离线态中，当前进程已加载的列表可继续查看/复制，但必须标注「仅本次打开期间」；冷启动且离线时无历史，显示「离线，连接电脑后查看」；不新增离线正文持久化；`files/media` 图片缓存按 3.4 清理规则。文件能力未启用/占位时无文件条幅。
- 文件页（07 占位）：统一占位文案「文件传输将在后续版本启用，剪贴板不受影响」，无选择文件/发送/接收/接受/拒绝操作。启用后（09/10）：待接收邀请/接收确认（来自电脑，含文件/数量/大小/保存位置/更改/**「预计需预留空间」**/接受/拒绝/有效期；**预计需预留空间 = 目标卷 `ΣS + Smax + 64 MiB`、应用私有卷 `Smax + 64 MiB`，A4 具体数值由 UI 文档给**）；发送区（选择文件 → 与当前唯一电脑确认 → 进度）；**发送等待三态**（等待接受/正在发送/等待对方保存）**真实运行时只显示当前单态**，三者都不是成功、不显示「已保存」；W7（PC→手机）等待接受可含离线等待；**A7（手机→电脑）不写离线等待：电脑离线后无法接受，可取消，重连后再发送**；**电脑不在线时不能发送**：发送入口禁用/提示「电脑不在线，连接后再试」，不建本地队列、不虚报发送；**源文件变更（仅文件属性+身份 best-effort 检查；不保证全部内容变化；不预读全文；SHA-256 仅完整性）**：正式传输前预检任一变化→整批 0 字节失败；正式传输中每个文件读取前复验，后续文件变化→停止该文件与剩余未发送文件、已保存保留不追溯（部分失败或失败且无文件）；失败提示「**源文件已变更或不存在，未保存**」（发送端为「源文件已变更或不存在，请重新选择文件并发送新邀请」）；重试前复验源指纹，变化后旧重试不可用，改「重新选择文件并发送新邀请」；**读取失败（读错/URI 失效/授权丢失）单独按读取/传输失败，不复用源文件文案、不称完整性失败**；最近传输（逐文件结果、重试失败、打开 best-effort/保存位置说明、清理记录）；默认保存位置入口；离线/超时/取消状态明确，不用"已发送"冒充"已保存"。
- 设备页：**只显示当前这一台电脑**（名称/地址/连接、手机名、文件启用状态、重新扫码启用文件、断开配对、语言/日志/设置入口）；不提供多电脑列表。「断开」：既有流程清 `lanclip_prefs` 配对、回 `PairActivity`，同时清文件凭据/任务/暂存/pin、当前进程历史与 `files/media`，并清空文件 Inbox。文件 401/403：只清文件凭据/任务/Inbox 并提示「文件传输授权已失效，请重新扫码启用（剪贴板仍可用）」，仍停留当前电脑、剪贴板同步继续；v1 401 才走既有断开。`PairActivity` 保留扫码与手输地址+码；新码先走 TLS 安全配对/启用，旧码仍走 v1 `/api/pair`（仅剪贴板）。返回键：文件/设备 tab 回剪贴板或系统返回退出（原型定）；不改"按 Home 后不轮询"的既有语义；首版不做 Android 通知/前台服务，邀请未读只在应用内可见、回前台拉取（不虚报送达）。

### 4.3 跨页 Inbox / 未读 / 接收文件在剪贴板页的可见方式
- 共享抽象 `IShellInbox`/`InboxItem`：`PendingInvite`（待我接受）、`ReceivedFile`（最近已保存，含来源、显示名、文件数/大小、保存位置/URI 引用、batchId/fileId）、`FailedTransfer`（失败/中断待处理）；只存引用与展示信息，不存文件内容。
- Windows：`TransferService` 发布、`InboxService` 聚合；**侧栏「文件传输」角标 = 本机作为接收方的待确认邀请数（incoming pending invitations）**；发送方等待对方接受（W7/A7）不占角标；不统计历史/已接收/正在传输/失败/占位/已处理邀请；剪贴板页顶部条带显示最近已接收（如 2–3 条/按批次），"查看全部"切页；`TransferStore.seen` 只影响条带/「最近文件」/未读展示，不参与角标。Android：`TransferCoordinator` 持久化到 `files/transfers/tasks.json`；**「文件」tab 角标同样只统计本机作为接收方的待确认邀请**（本机发送等待不占）；剪贴板页"待确认 N 个文件 / 收到 N 个文件"条幅；点条幅切 tab 并定位批次，处理后清条带。**07 占位/文件未启用时无 Inbox 条幅与角标**。
- 邀请 TTL **从创建时间起算 10 分钟**：过期后邀请从待确认/角标移除并提示可重发；邀请被接受、拒绝、取消、过期、失败或开始传输后，角标即减一/移除（**角标只数本机作为接收方的待确认邀请**，不数发送等待/传输中/已保存/失败）；PC→手机离线等待中的邀请在手机上线前不显示为「已送达」；手机离线/回前台后才可见。文件 401/403 只清文件 Inbox（待处理邀请、失败项）；剪贴板页条带/历史不受影响。
- **发送等待三态**：等待对方接受 / 正在发送 / 等待对方保存是设计对照稿（W7/A7）同屏评审的三个进行中状态；**真实运行时同一时刻只显示对应当前状态**（单态视图/单卡），不把三态同时呈现给用户；三者都不是成功，不显示「已保存」；只有接收端保存成功并回执后才进入「已保存」。
- 验收落点：**条幅存在、可点击、切页后任务仍在、剪贴板历史与 `history.json`/`media`/`seq` 无新增**。已接收文件不进入历史卡片，不提供"重新复制回剪贴板"（原图文件不是剪贴板图片）。

### 4.4 必须保留的行为清单
首次打开=剪贴板；历史与点卡片回写；同步当前剪贴板；清空历史只清历史+缓存图片；敏感剪贴板跳过；配对码/二维码/地址选择；语言切换入口与持久化（两端）；托盘四项（Windows）；关闭框与最小化到托盘/任务栏规则；`--minimized` 与自启；二次启动恢复已有实例；单实例互斥；日志入口；Android 文本/图片分享与图片压缩；未配对扫码/手输；`onStart/onStop` 前台语义（Session 化后对用户表现不变）；**06-R 新增保留**：单电脑范围、不新增离线正文历史、文件 401 不清剪贴板、文件占位文案统一；**06-R2 新增保留**：角标只统计本机作为接收方的待确认邀请（发送方等待不占）、发送等待运行时单态、Android 底栏固定底部/操作栏底部安全区/内容独立滚动、源文件变更不静默改用新内容、图标 A–F 不新增候选/F 当前推荐/暂不替换正式资源。

## 5. 数据兼容与新存储

### 5.1 既有路径与文件保持原样
下列全部不变：数据目录解析顺序（`--data-dir` > 安装 marker 的 `data-dir=` > `%LOCALAPPDATA%\LanClip\data` / 便携 `<exe>\data`）；安装目录 `%LOCALAPPDATA%\Programs\LanClip`；`lanclip-installed.flag`（format=2，`installed-at/source/data-dir`）；自启 Run 值；单实例互斥；`history.json` 的 `nextSeq/clips` 与 Clip 字段（不新增文件 kind）；`seq.txt` 仅剪贴板；`media\` 仅剪贴板图片；`devices.json` 仅现有 `DeviceRecord` 字段；`settings.json` 仅现有 `AppSettings` 字段；`app.log/server.log/clipboard.log` 的名称/位置/格式/2 MiB+`.1`；Android `lanclip_prefs` 旧键与语义、`files/logs/app.log|net.log`、`files/media/`、`files/pending/`；包名/签名/URI scheme `lanclip://pair`。**Android 不新增离线剪贴板历史文件/数据库**；`files/media` 仍是图片缓存（清理规则见 §5.3/§6.8），不保存文字正文历史。

### 5.2 为什么新状态不能写进旧文件
旧版 `DeviceStore.Load/Save`、`SettingsStore.Load/Save`、`HistoryStore.SaveLocked` 都反序列化成旧模型再整对象重写。若把 `fileCredentialHash` 写进 `devices.json`、把 `securePort` 写进 `settings.json`，用户回滚到 0.1.4/0.1.3 再保存一次，字段被静默丢弃；Android 旧 `Prefs.clearPairing` 只删已知键，凭据混进 `lanclip_prefs` 会残留，且文件 401 时误清 `lanclip_prefs` 会连带丢剪贴板配对。**因此新增状态一律放新文件，旧文件保持"旧版能完整读写"的格式。**

### 5.3 新增目录 / 文件【设计】
| 路径 | 内容 | 写入者 / 读取者 | 清理与保留 |
|---|---|---|---|
| `data\transfers\tasks.json` | 批次/文件元数据、状态、逐文件结果、`seen`、每批保存位置本地引用；保留最近 200 条已完成+全部未完成；**文件能力启用后才创建** | `TransferStore`（原子 `.tmp`→改名） | "清理记录"只删条目与该任务临时文件，不删已保存文件；更新/回滚/清空历史/清日志不删；07 不创建 |
| `data\transfers\cursors.json`、`tmp\` | 每设备独立文件事件游标（`deviceId→eventSeq`，与 `seq.txt` 无关）；非载荷临时物（任务快照、回执去重）；Windows 载荷临时文件在目标目录，不在此（6.6） | `TransferStore`/`TransferEndpoints`/`TransferSaver` | 游标随设备撤销清除；仅清理自己创建且被记录的文件；07 不创建 |
| `data\security\server-identity.pfx`（+可选 `data\security\config.json`） | 服务端 TLS 私钥+自签证书，DPAPI(CurrentUser) 保护；安全端口（默认 8766）等配置不写 `settings.json` | `ServerIdentity`/`TransferModule` | 不进日志/构建/仓库；回滚/升级保留；不可读时显式报告并重新启用，不静默换身份；损坏回退默认端口并记录；**07 不创建** |
| `data\security\secure-devices.json` | 设备安全绑定：`deviceId→{credentialHash, scopes:["transfer"], createdAt, revokedAt?}`；可选客户端公钥固定；无明文凭据 | `SecureSessionService` | 仅文件撤销/完整撤销/重置文件授权时删除；旧版忽略；**文件 401 只清该设备文件绑定，不删 `devices.json` 的 v1 记录**；07 不创建 |
| `data\logs\transfer.log`（Windows）、`files/logs/transfer.log`（Android） | 传输/安全宿主日志：batchId/fileId、方向、字节数、状态、错误码、耗时、host 状态；**不写**显示文件名、源/保存全路径、令牌、票据、二维码、文件字节 | `Logs.Transfer`（2 MiB+`.1`，同格式）/ `LogStore` | 日志清理只影响日志；旧版日志窗不读它；`app.log`/`net.log` 原样保留 |
| Windows 接收文件（默认） | 系统 Downloads Known Folder 的 `LanClip\`（不硬编码 `%USERPROFILE%\Downloads`，尊重重定向；取不到回退该路径）；每批接受前可改到任意目录 | `TransferSaver` | **不在 DataDir/安装目录内**；清空历史、清理记录、日志清理、更新、回滚、卸载均不删；不覆盖同名文件 |
| Android 接收文件与暂存 | 用户 SAF 选择的目标文档/目录（推荐目录树+persistable grant，不可持久则重选）；`files/transfers/tmp/<fileId>.part` 校验后复制到目标并删除；**复制期间暂存 S 与最终 S 并存，峰值 S+S（§6.6/6.7）** | `SafSaveTarget`/`TransferSaver` | 文件本体不在应用数据内；只存内容 URI 引用用于打开/定位（best-effort）；清理记录只删元数据/暂存，不删 SAF 目标；清应用数据丢记录但保留已保存文件；暂存不与 `files/media` 混用 |
| Android `files/transfers/tasks.json`、`cursors.json` 与文件凭据 | 任务元数据/游标；凭据放独立 Keystore 包装存储（如 `EncryptedSharedPreferences` 或 Keystore 加解密的独立文件，08 定），**不写 `lanclip_prefs`** | `TransferStore`/`DeviceBindingStore` | **断开/切换电脑/完整撤销**：清旧文件凭据、pin、任务元数据/暂存、缓存；**文件 401/403**：只清文件凭据/任务/暂存/Inbox，保留 pin 与 v1 配对；完整断开另按既有流程清 `lanclip_prefs`；清理记录不动成品 |
| Android `files/media/`（既有） | 剪贴板图片缓存，保持 | `MediaStore` | 清空历史、断开、切换电脑、系统清缓存/应用清数据时清除；不是正文历史；切电脑/断开不保留为新历史 |

- `data\transfers`、`data\security` **懒创建**：文件能力启用后（08 测试/09 实装）才 `CreateDirectory`；07 与纯剪贴板路径不产生新目录；`AppPaths` 构造仍只创建 `DataDir/LogsDir/MediaDir`。任务元数据可带保存位置本地引用；不进日志/README/提交；回滚后旧版不会读它，也不会据此删任何文件。
- **Android 缓存清理规则（06-R 新设计，07/11 实现）**：清空历史（Android 本地动作）仅清当前进程历史与 `files/media`；断开连接清 `lanclip_prefs` 配对、旧文件凭据/pin/任务、当前进程历史与 `files/media`；切换电脑=断开后重新配对并同样清理；系统清缓存/应用清数据可能清掉 `files/media`，不影响已保存的 SAF 文件。现有代码只 `MediaStore.invalidate(clipId)` 单图删除、断开仅 `Prefs.clearPairing`，上述统一清理为新增设计。

### 5.4 更新、回滚、卸载与清理
- **升级（0.1.3 / 0.1.4 → 新版）**：沿用 `lanclip-installed.flag` 与 `data` 迁移/保留逻辑；不改写 `history.json/media/devices.json/settings.json/seq.txt`，只在文件能力首次启用时新建 `data\transfers`、`data\security`；旧配对（v1 token）继续有效，文件能力按 08 独立启用流程追加，不需重配剪贴板；自启 Run 项不变。07 不创建新目录/不监听 8766。
- **回滚到 0.1.4/0.1.3**：旧程序只读旧文件、忽略新目录/新日志，剪贴板与旧配对仍照常工作。新 Android 若经安全配对拿到 v1 token，必须仍用旧键写 `lanclip_prefs`（旧 APK 降级后仍配对；文件凭据留独立存储被旧版忽略）。
- **接收文件与清理边界**：Windows/Android 接收文件都在程序与数据目录之外，安装器/构建脚本只操作 `data` 与程序目录，不得触碰；清空历史只清 `history.json/media`（Android 清内存列表+`files/media`）；清理记录只删元数据与临时文件（`.part` 仅删我们创建并记录的）；日志清理只动日志；**完整撤销设备**只动该设备 v1 哈希、安全绑定、相关任务/凭据；**重置文件授权/文件 401 只动文件侧**；测试须在回滚/卸载脚本后核对接收文件逐字节仍在。
- **脚本（08/12）**：`allow-firewall.ps1` 放行 8765 与安全端口 8766（07 仅 8765；支持参数或两条规则；改端口时要重跑）；`build-windows.ps1`/`install-windows.ps1` 的 `data` 归属判断与回滚保留覆盖新子目录（沿用"不删含用户数据的树"）；`deploy.ps1` 不打包用户数据。安全宿主失败与安装无关；安装/回滚不删除已接收文件、不重置安全端口配置。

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

### 5.6 能力协商、离线与可用性/占位态（统一口径）【设计】
- 能力查询**可选、增量**：v1 `/api/info` 增加可选 `capabilities`/`securePort`（08 定名），由 **legacy 宿主**按静态配置输出，不探测 `SecureTransferHost`；旧 Android 用 `opt*` 读取、忽略未知字段；旧 Windows 不返回→新 Android 视为旧端仅剪贴板；v1 协议号仍为 1。旧端/新端、占位/未就绪用下表统一，不暴露端口/宿主/端点/票据等技术流程：

| 场景 | 内部判定 | 用户可见（Windows/Android 统一口径） | 剪贴板与数据 |
|---|---|---|---|
| **本版本文件未启用（Phase 07 占位）** | 本机 `TransferModule` 关闭；无 `SecureTransferHost`、无 8766、无文件路由/凭据；`/api/info` 无文件 hint | 文件页统一占位：「**文件传输将在后续版本启用，剪贴板不受影响**」；无文件选择/发送/接收/接受/拒绝/取消操作；设备页显示「文件传输未启用」 | 剪贴板正常；无新目录/无文件数据；不显示技术原因 |
| **对方版本不支持（旧端/未就绪端）** | 对端无安全能力（旧 Windows 无 hint，或旧 Android 无文件 UI）；本机已启用文件 | Windows 设备行「仅剪贴板（对方版本不支持文件传输）」；Android「电脑端需升级后使用文件传输，剪贴板不受影响」；不发邀请、不生成任务；旧 Android 本无文件入口 | 剪贴板 v1 正常；不暴露技术细节 |
| **该设备尚未启用文件 / 文件授权失效** | hint 有，但服务端无该设备有效安全绑定或客户端无文件凭据；或文件路由 401/403 | 未启用：「**文件传输尚未启用，请重新扫码启用**」；文件 401/403：「**文件传输授权已失效，请重新扫码启用（剪贴板仍可用）**」；清文件凭据/安全绑定/未完成任务，不删已保存文件；不自动重试文件路由 | **保留 v1 配对/同步**；仅 v1 端点自身 401 才回配对页；文件授权失效不清 `lanclip_prefs` |
| **文件服务暂不可用** | hint 有但 `SecureTransferHost` 当前 `Failed`/连不上（端口占用、停止等）；或证书 pin 不匹配（另提示「电脑身份已变化，文件传输已暂停，请重新扫码确认」） | 「**文件服务暂不可用，剪贴板仍可用**」；可重试；pin 不匹配时按身份变化提示，不自动信任新证书 | 剪贴板 v1 正常；不降级走 HTTP 传文件；不暴露端口/堆栈给普通文案（设备页/日志可给诊断） |
| **可传文件** | hint 有 + 该设备有效安全绑定 + 安全宿主 `Running` + pin 匹配 | 正常文件操作（发送/接收/邀请/进度）；离线手机可被选为等待对象（10 分钟内上线） | 剪贴板仍走 v1；文件永不进剪贴板历史 |

- 明文 `/api/info` 的能力/端口只是**提示**，不是信任锚；能否传文件以服务端是否已有该设备的**有效安全绑定**为准；不能凭客户端自报能力或旧令牌就发邀请。`/api/info` 静态 hint 在安全宿主挂了时仍在 → 手机显示「文件服务暂不可用」，而不是「已就绪」或静默降级。
- 旧 Android + 新 Windows：旧端无文件 UI；新 Windows 设备页按上表「仅剪贴板/需升级并重新扫码启用」；v1 剪贴板双向正常。新 Android + 旧 Windows：无 hint→「电脑端需升级后使用文件传输」；剪贴板正常。新 Android + 新 Windows：新码走安全配对/启用，旧码只够剪贴板。新 Android 扫旧码：仅 v1 配对；之后在设备页重扫电脑的"启用文件"新码即可，无需解除剪贴板配对。
- **离线规则**：PC→手机允许对已配对但离线手机创建邀请（不要求对端在线；Windows 在已配对设备中可选离线项），状态「等待对方接受/离线等待」；手机 10 分钟内上线可见并可接受，超时不可接受、可重发、可取消，不虚报送达。手机→PC：PC（服务端）不在线时客户端无法访问 `/api/transfer/v1/*`，手机不允许创建本地待发队列，提示「电脑不在线」，不显示已发送/已排队。手机 B 永远看不到 A 的邀请/任务。
- 文件路由 401/403 与 v1 401 分流（见 §6.2/§6.4）；**完整撤销设备**删 v1 哈希 + 安全绑定 + 未完成任务（旧版剪贴板也失效）。

### 5.7 QR / 配对兼容
- `lanclip://pair` 的 scheme、authority、`host/port/code/name` 含义不变（展示位置从剪贴板页移到设备页）；新增可选参数（如 `sport`/`fp`/`ticket`，08 定名）；旧 `PairLink` 忽略未知参数，旧版仍能扫码走 `/api/pair`。
- 指纹是公钥摘要（公开）可作人工核对；二维码整体、票据、令牌不写日志、不提交仓库。二维码变大时须在原型/真机确认旧扫码器仍可识别（间距/纠错级别）。仍用 QRCoder；配对码轮换/限流/600 s 配对码 TTL 不变；"启用文件"票据独立、短时（建议 ≤120 s 且一次性，08 定）、一次性且必须经已固定 TLS 提交，旧 v1 token 单独不能换取文件凭据。配对码 600 s 与邀请 TTL 10 分钟互不影响；邀请 TTL 从邀请创建起算。

## 6. 文件传输与安全：设计方向（非最终协议）

> 本节是 07–10 的约束与建议，**不是最终规范**。端点前缀、字段、状态码、票据格式、常量在 Phase 08 写入 `docs/PROTOCOL.md`（或配套协议文档）后以那里为准；本节不新增另一份协议文档。`docs/roadmap/transfer-contract.md` 仍为硬约束。

### 6.1 拓扑与流程
Windows 始终是唯一服务端与权威状态方（局域网校验、任务状态、幂等、保存确认均在此）；Android 只是主动连接客户端，**不要求手机开入站端口**；PC 本机用户是服务端拥有者，手机身份只来自 TLS 会话上的设备凭据。传输走同一局域网（建议 `SecureTransferHost` HTTPS 8766），不用云/中继；**Android 一次只连接一台电脑**，不并行连接/切换自动迁移。

- **PC → 手机（邀请+拉取）**：PC 用户选文件并明确选目标设备（**可以是已配对但离线的手机**）→ 本机调用 `TransferService.CreateOfferAsync(receiverDeviceId, files)`：**记录每文件源版本指纹（文件属性+身份：解析后路径、大小、mtime、卷序列+文件 ID；非内容哈希；不预读全文）** → 服务端建批次（绑定单一 `receiverId`，`expiresAt = createdAt + 10 min`）→ 手机前台轮询自己的邀请/任务（TLS，凭据识别）；**离线时 PC 显示「等待对方接受/离线等待」，手机上线后 10 分钟内可见并接受；超时/可取消，不虚报送达**。接受并选保存位置 → **PC 逐文件 revalidate 源指纹（§6.5）；任一变更是整批 0 字节失败、旧邀请失效，提示「源文件已变更或不存在，请重新选择文件并发送新邀请」** → 通过后手机 `GET` 内容流式下载（正式传输中每个文件开始读取前再次 revalidate）→ 校验/写入 SAF/确认关闭成功 → `POST .../saved` → PC 变"已保存"；PC 在保存确认前只显示"等待对方保存"（三态运行时单态），不显示完成。正式传输中检测到源文件属性/身份变化→停止该文件及剩余未发送文件、已 saved 保留且不追溯（结果部分失败或失败且无文件，§6.5）；读取失败（读错/URI 失效/授权丢失）另按读取/传输失败（08 定，不复用源文件文案、不称完整性失败）；长度/SHA-256 不符→完整性失败（不是源版本变化，§6.5/6.6）。
- **手机 → PC（元数据+接受+上传）**：手机选文件 → `POST` 批次元数据（TLS，`senderId` 取自会话，接收方固定 PC，状态"等待接收"，`expiresAt = createdAt + 10 min`）；**手机本地记录每文件源版本指纹（文件属性+身份：document URI+提供方元数据；非内容哈希；不预读全文）** → PC 收到后恢复窗口到文件页展示邀请（来源、文件名、数量、总大小、保存位置可改、预计需预留空间）→ 用户接受/拒绝；接受后手机轮询到"已接受"，**开始上传前逐文件 revalidate 源指纹（§6.5）；任一变更是整批 0 字节失败、旧邀请失效，提示「源文件已变更或不存在，请重新选择文件并发送新邀请」** → 正式传输中每个文件开始读取前再次 revalidate，通过后才 `PUT` 流式正文（须在 10 分钟内开始）→ PC 写临时文件、校验、原子提交 → 返回"已保存"；拒绝时手机不发送任何正文。**PC（服务端）不在线时手机不能发送**：无本地队列、不虚报，提示「电脑不在线」；仅提交元数据不产生文件。正式传输中检测到源文件属性/身份变化→停止该文件及剩余未发送文件、已 saved 保留且不追溯（结果部分失败或失败且无文件，§6.5）；读取失败（读错/URI 失效/授权丢失）另按读取/传输失败（08 定，不复用源文件文案、不称完整性失败）；长度/SHA-256 不符→完整性失败（不是源版本变化，§6.5/6.6）。
- **批次/文件**：一批可含多个文件（11 开放多选，09/10 先单文件）；方向互斥；同批同时只允许一个有效文件传输；逐文件结果独立。**拟定端点方向（08 细化，非最终）**：`POST /api/transfer/v1/requests`、`GET /api/transfer/v1/tasks?after=`、`GET .../tasks/{batchId}`、`POST .../{batchId}/accept|reject|cancel`、`GET|PUT .../{batchId}/files/{fileId}/content`、`POST .../{fileId}/complete|saved`、`GET .../inbox?after=&wait=`；**全部只在 `SecureTransferHost`（8766/TLS）上存在**；`LegacyClipboardHost`（8765）访问任何文件路径一律 404，不泄露认证要求。可选 `GET /api/transfer/v1/health`（仅 TLS、无认证、只返回服务名/协议）用于独立健康核查，08 定。

### 6.2 信任边界与 TLS / 凭据【设计】
| 项 | 方向（推荐） | 说明 / 边界 |
|---|---|---|
| **双宿主隔离与端口** | **两个独立 `WebApplication`/Kestrel 实例**：`LegacyClipboardHost`（HTTP 8765，仅 v1 剪贴板）与 `SecureTransferHost`（HTTPS 8766，TLS 最低 1.2、优先 1.3，由平台栈实现，仅安全会话/文件）。各自独立启动/停止/重启/健康/日志/回滚；端口占用、启动异常、停启互不拖垮 | 不是同一 Kestrel 的两个 Listen；禁止自制加密/降级协商；明文 8765 不承载任何文件信息；8766 被占/挂了只是文件不可用（剪贴板照常）；8765 被占/挂了，安全宿主仍可独立启动/服务已有绑定的文件请求（剪贴板不可用）；`/api/info` 静态 hint 由 legacy 宿主输出（安全宿主挂了仍带 hint → 手机提示文件服务不可用）；改端口只重启对应宿主并只回滚该宿主；两端口防火墙按 §5.4；07 不创建安全宿主/不监听 8766；备选见 §8-1 |
| 服务端身份 | 首次启用文件时生成自签 ECDSA P-256 证书（建议 10 年）；私钥/密码用 DPAPI CurrentUser 保护存 `data\security\server-identity.pfx`；`fp = SHA-256(SPKI)`；与端口/宿主无关，改端口不换身份 | 不依赖 CA/云/ACME；私钥不进程序目录、仓库、日志；损坏/不可读时显式报错并要求重新启用，不静默换新身份；安全宿主失败不删除/不更换身份材料 |
| 固定（pinning） | 手机首次扫新码时记录 `(host, sport, fp)`；之后每次握手校验叶证书 SPKI 哈希等于已存 pin；设备页/二维码展示同一指纹；8766 改端口后可从 v1 `/api/info` 取新 `securePort` 并对新端口校验同一 `fp`；pin 不匹配=硬失败 | 不只信系统 CA 或首次连接（TOFU）；不因"网络变了/端口改了"信任新证书；pin 不匹配提示"电脑身份已变化"，只能显式遗忘后重新扫码启用；文件身份变化不影响 v1 剪贴板（除非用户解除配对） |
| 首次启用（追加可信确认） | 旧设备也必须重扫电脑展示的"启用文件"二维码；二维码含短时、一次性票据（或绑定码）；客户端先按 `fp` 校验证书，再在 TLS 内提票据（+ 旧 v1 token 证明已有设备，若适用）→ 服务端签发文件凭据 | **旧 v1 token 单独不能换取/使用文件凭据**；票据不写日志；票据形态与是否复用配对码由 08 定；新设备可在一次安全配对里同时拿 v1 token（剪贴板）与文件凭据 |
| 设备凭据、存储与单电脑 | 每设备独立随机 ≥256-bit 文件凭据，仅签发一次，服务端只存哈希，scope 仅 `transfer`；Android 凭据放独立 Keystore 包装存储（不写 `lanclip_prefs`），v1 配对字段仍按旧键写入以保回滚；**首版 Android 只保存/使用当前这一台电脑的凭据**，断开/切换电脑清旧凭据、pin、任务与暂存；不提供多电脑列表 | v1 token 只用于 8765 v1 路由；文件凭据只用于 8766 文件路由；互不通用（401/404，不泄露）；日志/README/仓库不得出现完整凭据、票据、二维码；展示凭据只用掩码助手（首尾各 4 位，短于 9 位全遮）；旧电脑的绑定需在该电脑完整撤销；切换电脑不自动迁移旧绑定 |
| **401/403 与撤销（不清剪贴板）** | **文件路由 401/403** → Android 只清文件凭据/安全绑定（本地）、未完成任务/文件 Inbox，保留服务器身份 pin，停止文件轮询并提示重扫启用；**保留 v1 剪贴板 token、`lanclip_prefs` 配对与 `ClipboardSync`**。**只有 v1 剪贴板端点自身 401** 才走既有清配对→回配对页。PC 端「撤销文件授权/重置文件授权」只删安全绑定+未完成任务，保留 v1 token；PC 端「解除配对/撤销设备」删 v1 token 哈希+安全绑定+未完成任务（旧版因此剪贴板也失效）。文件凭据仅因凭据失效/绑定重置而 401/403；状态冲突用 409/410 | 文件授权失效/安全绑定被重置/凭据轮换后，旧文件凭据失效但剪贴板仍可用；测试「file 401 + clipboard still valid → clipboard works」。旧版无撤销 UI，但完整撤销后 v1 哈希已移除，旧版同样拒绝；完整撤销不改写已保存文件。文案见 §5.6；不自动重试文件路由、不清 `files/media`/剪贴板历史 |
| 不降级 | TLS/端口/pin/凭据任一失败→文件操作失败并显示原因；绝不改走 HTTP，绝不在未验证连接发送文件名/邀请/正文/凭据；不提供隐藏"仍然继续"开关 | 反向：旧端不支持文件能力时只提示升级，剪贴板继续；安全宿主挂了只提示文件服务不可用，不静默降级 |
| 保留旧风险、最小权限与未来 | v1 剪贴板仍明文 HTTP（token、正文可能被同一局域网嗅探），07–12 不迁移到 TLS，README/UI 明示；不让对方浏览本机文件系统，源文件由发送方亲自选、保存位置由接收方选、逐批确认、禁止接收方指定发送端本地路径、不自动执行/打开；拖放/分享只预填确认 | 文件能力不扩大旧通道权限；"打开"必须用户点击；文件正文绝不进剪贴板；剪贴板 HTTPS 列为 post-12 后续（§7.6），不改变本轮协议 |

### 6.3 能力协商与旧端边界（补充）
- 服务端"能传文件"与"某设备已启用文件"是两回事：前者取决于 08 是否启用（→ legacy `/api/info` 静态 hint），后者取决于安全绑定；旧 Android 不会发安全请求，新 Windows 永不把它当可传文件设备；占位/旧端/未启用/服务不可用/可传五态按 §5.6 表格统一，不向用户暴露技术流程。
- 任务只按凭据对应 `deviceId` 过滤；`after` 游标按设备独立（`cursors.json`）；首版一批次只面向一台手机；Android 一次只连一台电脑；新增字段"缺省即旧行为"，缺失不当作同意/支持；**文件 401/403 只影响文件侧**，v1 401 才触发既有断开。

### 6.4 授权检查（每个任务操作都做）
1. 先由 TLS 会话凭据解析 `sessionDeviceId`（绝不从请求体/查询/任务字段取身份）；凭据有效、未撤销、scope 含 `transfer`；无效→401 且不返回任务元信息/文件名/数量；Android 仅在文件侧清理（不清剪贴板配对）。v1 与文件凭据互不通用。
2. 批次存在且未过期（`now < expiresAt`；TTL 从创建起 10 min）；参与者校验：`sessionDeviceId == batch.receiverId || == batch.senderId`（PC 本机操作不在此列，由本机用户直接调 `TransferService`）；非参与者一律 **404/无信息错误**，不区分"存在但无权"与"不存在"；任务 ID 随机不可枚举只是辅助，不作为授权。
3. 角色/方向/状态匹配：接受/拒绝只能由接收方（PC→手机由手机在已固定凭据下接受；手机→PC 由 PC 本机 UI 接受）；取消允许发送方或接收方在未完成时发起；下载只允许接收方且已接受/传输中；上传只允许发送方且已被接受并在接受后 10 min 内开始；`saved`/`complete` 只允许接收方本地成功后提交；手机→PC 不得指定别的接收手机，手机不能创建 PC→手机批次。
4. 文件属于该批次、批次方向、权限、有效期、并发上限满足；不满足返回明确错误（08 定 409/410 等；**401/403 保留给凭据/授权失效**，触发 §6.2 的文件侧重扫流程）且不改状态。手机 B 的凭据访问手机 A 的批次在列表/详情/下载/取消/接受全不可见、不可操作（两个 `deviceId` 模拟客户端验收）。PC 本机撤销/重置按 §6.2。

### 6.5 任务状态、幂等与回执语义【设计，命名 08 定稿】
- 批次状态（建议）：`pending_accept`（等待接收）→ `accepted` → `transferring` → `verifying` → `saved`；终态 `rejected`、`expired`、`cancelled`、`failed`、`interrupted`（重启/断线，可显示为失败一类；未完成文件可从头重试，沿用同一 `fileId`）。多文件部分成功以逐文件状态为准，批次可显示"部分失败"（派生）；全部文件 `saved` 批次才"已保存"；逐文件 `pending→transferring→verifying→saved|failed`。状态机由服务端串行化（每批次加锁/actor，迁移在锁内比较写入，I/O 不在锁内）；接受 vs 取消/拒绝同时到→先提交者生效，后到者返回当前状态+冲突码；`saved` 后取消不删文件、返回当前状态。**角标只统计本机/本设备作为接收方的 `pending_accept` 邀请（incoming pending invitations；PC→手机时 PC 侧、手机→PC 时 Android 侧的发送等待不占）；进入 `accepted/transferring/verifying/saved`、`rejected/expired/cancelled/failed`、历史或占位均不计角标。**
- **有效期与离线**：邀请 `expiresAt = createdAt + 10 min`（两方向一致、服务端时钟；**从邀请创建时间起算，不因接受/预检/重试/开始传输而延长**）；过期后 `expired`，不可接受、可重发/重新邀请；`pending_accept` 可被取消，取消后发送方看到已取消，不产生文件。PC→手机：离线手机 10 分钟内上线 → 前台拉取到邀请并可接受；离线期间不显示已送达/已接受/已开始，只显示等待/离线等待；超时后不可接受。手机→PC：PC 不在线时手机不发请求/不建本地任务，提示电脑不在线，不显示已发送/已排队。`accepted` 后 10 分钟内未开始传输 → 过期/失败（08 定终态名），空闲 30 s 无字节进展 → 失败；**发送方离线/预检未通过/未开始**按失败/过期处理，接收端不保存、不残留临时文件；失败/取消/过期清理我们创建的临时物。
- **源文件版本检查（source-version check；best-effort；06-R3 修正）与“源指纹”**：发送方在创建邀请时为每文件记录**文件属性+身份指纹**：解析后的路径/URI、大小、mtime、稳定身份（Windows：卷序列号+文件 ID；Android：document URI+文档提供方元数据——名称用 `OpenableColumns.DISPLAY_NAME`、大小用 `OpenableColumns.SIZE`、修改时间用 `DocumentsContract.Document.COLUMN_LAST_MODIFIED`；**按提供方能力读取，兼容字段缺失和空值**，缺失字段不臆造，按实际可用字段处理，08 说明）。**这是文件属性/身份检查，不是内容哈希**：不预读全文 hash、不做内容快照/版本库/持续监控；只用于**尽力（best-effort）检测常见变更**（文件不存在、删除/移动/重命名、稳定身份变化、大小变化、mtime 变化等），**不能保证识别所有内容变化**——尤其原地覆盖且 size/mtime/稳定身份均不变的替换，首版可能完全无法检测（不承诺检测、不作为验收失败；漏检时可能按新内容继续发送/接收，完整性校验只能保证本次传输字节一致，不能保证源版本正确）。PC→手机由 PC 发送方记入 `tasks.json`；手机→PC 由 Android 发送方记入本机 `TransferStore`（不随协议发给接收端）；不写日志。
- **接受后、正式传输前的整批预检（pre-transfer precheck；“整批 0 字节失败”只在此阶段适用）**：发送方在发出任何正文前对批次内每文件重新读取并比较源指纹；**任一文件不存在/稳定身份变化/大小或 mtime 变化 → 整批预检失败、发送 0 字节正文**（不得回退发送 0 字节占位或新内容、不静默改用替换后的文件）；旧邀请立即失效、不可再接受；接收方得到失败状态（若能通知；失败原因显示「**源文件已变更或不存在，未保存**」），**不保存任何文件、不创建/不残留任何临时文件**；发送方不自动重发、不自动新建邀请；提示「**源文件已变更或不存在，请重新选择文件并发送新邀请**」，旧邀请无「重试」；必须由用户重新选择文件、创建新邀请（多文件整批同理，不跳过坏文件继续其余）。预检通过后才开始发正文；TTL 仍从创建时间起算。
- **正式传输期间：每个文件实际开始读取前再次 revalidate（per-file revalidate before read；06-R3）**：不是只在批次预检时检查一次。若后续文件在**读取前或读取中**检测到源文件属性/身份变化（不存在/移动/重命名/稳定身份变化/大小或 mtime 变化）→ **按“传输期间源文件变化”处理，不按整批预检处理**：停止发送该文件及**剩余未发送文件**；接收端删除该文件暂存/不完整目标、不显示已保存；**此前已 saved 的文件保留且不追溯/不回滚/不重传**；已完整发送并校验、或已进入接收端保存阶段的文件同样不追溯（保存内容为已发送并校验的字节，不暗示源版本）；未保存文件不得显示已保存；最终结果可为**部分失败（已有保存项）或失败且无文件（无保存项）**，**不得称为“整批 0 字节失败”**。发送端提示「源文件已变更或不存在，请重新选择文件并发送新邀请」，接收端失败原因「源文件已变更或不存在，未保存」；发送端检测到变化时绝不静默改用替换后的文件。**读取失败单独归类**：读错、URI 失效/授权丢失等 I/O/授权问题 → 按**读取/传输失败**处理（08 定错误码/文案；**不复用「源文件已变更或不存在」、不称完整性失败**）；同样停止该文件与剩余未发送文件、已 saved 保留不追溯/不回滚/不重传、未保存不得显示已保存。
- **传输完整性检查（integrity check）与失败原因区分（06-R3）**：发送端读取字节流、接收端写入字节流各自计算长度与 SHA-256，接收端核对一致后才可能 `saved`；它只证明**本次实际发送/接收/落盘的字节一致、未在链路或写入中损坏**，**不能证明这些字节是邀请创建时的版本，也不能用于检测源文件在邀请后被内容替换**（尤其属性/身份不变的原地覆盖）。长度/SHA-256 不符是**完整性失败**（传输/落盘损坏）；与**源版本检查失败**（文件属性/身份变化）、**读取失败**（读错/URI 失效/授权丢失）是**不同失败原因**，08 分别定义错误码/文案与重试策略；完整性失败时删除当前暂存/不完整目标、不显示已保存，已 saved 不追溯/不回滚，不把完整性失败说成源文件变化或读取失败，反之亦然。**SHA-256 不再作为“源指纹漏检兜底”或源版本依据。**
- **重试与源指纹复验（06-R2/R3）**：仅对失败项重试；重试前发送方必须重新校验将重试文件的源指纹（属性+身份；best-effort）；若已变化 → 该文件旧「重试」不可用，只能**重新选择文件并发送新邀请**；未变才可沿用「仅重试失败项（从头）」；完整性失败的文件在重试前同样要复验源指纹（08 定重试策略）。预检失败的整批**没有旧重试**（旧邀请失效；只能重新选择文件/新建邀请）。
- **发送等待三态与成功（06-R2）**：等待对方接受 / 正在发送 / 等待对方保存是三个进行中状态；**设计对照稿（W7/A7）可同屏展示，真实运行时同一时刻只显示当前单态**；三者都不是成功、不显示「已保存」/「已发送」；只有接收端保存成功并回执（`saved`）才显示「已保存」。「已发送」仅用于否定句（已发送 ≠ 已保存）或字节级「已传完」。发送方等待三态期间不占文件角标（角标只数本机作为接收方的待确认邀请）。
- **保存确认与回执丢失**：只有接收方完成写入、**核对长度+SHA-256（传输完整性检查；只证明本次发送/落盘字节一致，不证明源版本，§6.5）**、成功关闭/提交（Windows 原子改名；Android SAF 输出流关闭成功且校验通过）才置 `saved`；发送方"成功"=看到 `saved`（或逐文件结果），此前显示"等待对方保存/待确认"。接收方已保存但 `saved` 响应丢失→查询原任务或幂等重发 `saved` 得到 `saved`，不重新下载、不产生第二份；发送方未收到结果同样查询原任务，不新建批次。服务端以 `batchId/fileId` 幂等：重复 `saved`/`complete` 返回同一结果；重复下载返回同一内容不重复落盘；`requestKey` 保留期至少覆盖邀请 TTL 与重试窗口（仅幂等去重，不延长邀请有效期）。
- **幂等键与重试**：创建批次带客户端生成的 `requestKey`（按设备/方向唯一）；重复创建返回原批次；文件以 `fileId` 识别，**同名文件不是同一任务**；重试沿用同一 `fileId` 与新 `attempt`，只对 `failed`/`interrupted` 文件从头重传，已 `saved` 文件不重传、不重复写入；**重试前须重新校验源指纹（见上）；预检失败的整批不可重试**。
- **重启/断线**：服务端启动时把未完成（`transferring/verifying` 等）标 `interrupted/failed`（清理自己创建的临时文件，保留已完成历史），不续传；手机重连对账；`pending_accept` 邀请在 10 min TTL 内仍有效，但首版不承诺重启后 PC 主动恢复未完成拉取；Android 进程被杀/后台同理。**文件 401/403**：只清未完成文件任务与文件凭据/绑定，已保存文件与剪贴板历史不受影响；剪贴板 token 保留。取消/拒绝清理我们创建的 `.part`/暂存；用户已保存成品永不删除。**源文件变更/预检失败/重试被拒不是重启可恢复状态**；重连后如需继续只能重新选择文件并新建邀请（已保存文件不回滚）。

### 6.6 流式传输、落盘与文件名
- **Windows 落盘**：流式读取请求体 → 在最终目标目录以独占方式创建临时文件（如 `.lanclip-<fileId>.part`，不用用户文件名）→ 固定缓冲（建议 64–256 KiB）循环写并计数+增量 SHA-256 → `Flush(true)` 后核对实际字节数（声明长度须相等）与摘要（未知长度按 08 的 finalize 约定；**长度/SHA-256 属于传输完整性检查，只证明本次发送/落盘字节一致，不证明源版本，§6.5**）→ 同目录原子改名到最终名（同卷 `File.Move`；存在绝不覆盖）→ 返回结果。失败只删本轮创建的临时文件并记录，不递归清理目录。最终名由清洗后的建议名生成，已存在则 `name (1).ext`、`name (2).ext`…（保留扩展名；用独占创建/原子改名消竞态；不覆盖原文件）；批次内同名文件依次落不同名并记录实际保存名。
- **Windows 峰值（区分）**：临时 `.part` 与最终文件在**同一目标卷、同一目录**；改名不产生第二份数据。逐文件顺序时目标卷峰值 ≈ **ΣS（本批最终总大小）+ 余量 64 MiB**（改名后 .part 即最终文件，不双计）；跨盘保存不受影响（临时文件不先落 DataDir）。接收确认/队列显示「**预计需预留空间**」：W4 例 `预计需预留约 90 MB（含 64 MiB 余量）`（22.6 MB 批次：22.6+67.108864≈89.71 MB）；W5 元信息 `需预留约 90 MB`；具体数值由 UI 文档给。
- **文件名安全**：只把建议名当"组件"；剥离路径分隔符/目录部分（拒绝/替换 `/ \`）；去控制字符与 `<>:"|?*`；去尾部空格/点；拒绝 `.`、`..`；拒绝 Windows 保留名（`CON/PRN/AUX/NUL/COM1–9/LPT1–9`，不分大小写、含扩展名形式）；按 UTF-16 ≤255 并保留扩展名截断；清洗后为空用 `file-<fileId 前 8 位>`；保留中文/emoji；始终 `Path.Combine(目标目录, 名)` 后校验结果在目标目录内。SHA-256 仅用于传输完整性/保存校验（只证明本次发送/接收/落盘字节一致，不证明源版本、不能检测源文件内容替换），不替代 TLS/凭据认证。
- **未知长度与哈希**：允许发送方先不声明 `sizeBytes`（Android 内容提供方常见），界面显示"已传 N 字节/大小未知"；服务端仍执行实际字节/批次上限；写完后再提交实际长度+SHA-256（finalize；若 08 支持 `Content-Length` 也可提前给），未核对通过不提交成品。无长度也要先按上限/保守值检查可用空间（见下）。双方流式计算 SHA-256；接收端以实际字节核对后才 `saved`；日志可记 fileId/哈希前缀，不写文件内容。**Windows 发送（06-R3）**：后台异步读源、计数/哈希、流式写出；不整文件入内存；创建邀请时记录**源版本指纹（文件属性+身份：解析路径、size、mtime、卷序列+文件 ID；非内容哈希；不预读全文、不存快照）**；**接受后、发正文前做整批预检**（任一不存在/身份变化/大小或 mtime 变化 → 整批 0 字节失败、旧邀请失效、无旧重试，提示「源文件已变更或不存在，请重新选择文件并发送新邀请」）；**正式传输中每个文件开始读取前再次 revalidate**；后续文件读取前/读取中检测到源文件属性/身份变化 → 停止该文件及剩余未发送文件、**已 saved 保留不追溯/不回滚/不重传**，结果部分失败或失败且无文件（不称整批 0 字节，§6.5）；**读取失败（读错/URI 失效/授权丢失）另按读取/传输失败处理**（08 定，不复用源文件文案、不称完整性失败）；**长度/SHA-256 不符属于完整性失败（链路/落盘损坏），不是源版本变化**；检测到变化时不静默改用替换后的文件；**原地覆盖且属性/身份不变的内容替换首版可能漏检、不承诺检测、不作验收失败**；SHA-256 不兜底源版本；重试前再次校验源指纹（变化则旧重试不可用）。原图/任意文件按字节发送，不缩放、不转码、不写剪贴板。
- **Android 接收（SAF）与峰值磁盘空间**：下载到应用私有暂存 `files/transfers/tmp/<fileId>.part`（**S 字节**；流式、计数、SHA-256、受上限）→ 校验通过（**长度/SHA-256 为传输完整性检查，不证明源版本，§6.5**）→ 经 SAF 创建/写入目标文档（`DocumentsContract.createDocument` 或 `ACTION_CREATE_DOCUMENT` 选定 URI；目录树更适合批量）→ 流式复制 → 关闭输出流并确认字节数 → 标 `saved`；任一步失败不标成功。复制期间**暂存 S 与最终文件 S 同时存在，峰值 = S + S**（跨卷时应用私有卷占用 S、目标卷占用 S；同卷时该卷占用 S+S）。**逐文件顺序执行、每文件完成后立刻删暂存**；批次总需求 ≈ `ΣS + Smax + 64 MiB`（`ΣS` = 已保存 + 待保存的最终文件总大小；`Smax` = 最大单文件；余量 64 MiB）。**应用私有卷至少 `Smax + 64 MiB`；目标卷保守按至少 `ΣS + Smax + 64 MiB`**（若两卷不同，目标卷实际只需约 `ΣS`；预检按最坏同卷/保留值；无法可靠读取 SAF 目标卷可用空间时按 best-effort：能读则预检，逐文件复查；写入失败/空间不足立即失败并清理自己创建的临时/未完成文档，**不得伪成功**，不删既有文件）。未知长度按单文件上限/批剩余上限计算并在 UI 标注"大小未知，按上限预留"。**接收确认/队列显示「预计需预留空间」**：A4 例 `预计需预留约 77 MB` + 说明 `暂存与最终文件短暂并存，另含 64 MiB 余量`（例：ΣS=4.2+1.8=6.0 MB、Smax=4.2 MB、64 MiB=67.11 MB → 目标卷 6.0+4.2+67.108864≈77.31 MB≈77 MB；应用私有卷 Smax+64 MiB≈71.3 MB，仅文档/说明）；A5 队列小字 `预留约 77 MB`；**具体数值由 UI 文档给，公式以本节为准**。SAF 无原子改名：失败只尝试删除**本次创建的**文档 URI，删不掉则记录残留并告知用户，绝不删既有文件；关闭失败按失败处理。建议校验通过前不写用户目标（避免坏文件）。`takePersistableUriPermission`（目录树或可选时），权限丢失/过期让用户重选，不假设 URI 永久有效。
- **Android 发送与源版本检查（06-R3）**：`ACTION_OPEN_DOCUMENT`（11 起 `EXTRA_ALLOW_MULTIPLE`）或分享 Intent URI 读源；`ContentResolver.openInputStream` 流式读、统计字节、边读边 SHA-256（完整性）；`OpenableColumns.SIZE` 可空（未知长度）；打开前查授权；进程死亡/授权回收后重试需重选文件（首版不承诺记住单文档 URI）；云端文档慢/未知长度按空闲/整体超时处理；源文件不修改。**创建邀请时记录源版本指纹：document URI + 提供方元数据（`OpenableColumns.DISPLAY_NAME`、`OpenableColumns.SIZE`、`DocumentsContract.Document.COLUMN_LAST_MODIFIED` 等；按提供方能力读取，兼容字段缺失/空值，能取到多少记多少，缺失不臆造；非内容哈希；不预读全文）；接受后、开始上传前做整批预检：文件不存在/移动/重命名/稳定身份变化/实际获得的元数据（大小/修改时间等）变化 → 整批 0 字节失败、旧邀请失效，提示「源文件已变更或不存在，请重新选择文件并发送新邀请」；URI 失效/授权丢失等读取/授权失败另按读取/传输失败处理（08 定；不复用源文件文案、不称完整性失败）；正式传输中每个文件开始读取前再次 revalidate；后续文件读取前/读取中检测到源文件属性/身份变化 → 停止该文件及剩余未发送文件、已 saved 保留不追溯/不回滚/不重传，结果部分失败或失败且无文件（不称整批 0 字节）；**读取失败（读错/URI 失效/授权丢失）另按读取/传输失败处理（08 定，不复用源文件文案、不称完整性失败）**；长度/SHA-256 不符是完整性失败、不是源版本变化；检测到变化时不静默改用替换后的文件；原地覆盖且属性/身份不变的内容替换首版可能漏检、不承诺检测、不作验收失败；重试前重新校验源指纹，变化后旧重试不可用，只能重新选择文件并发送新邀请。** 发送不在手机留正文暂存；PC 不在线时不允许发起/排队。
- **内存**：禁止整文件读入、Base64 封装、无上限缓冲；固定缓冲；批量时一次一个文件（或 08 的小并发上限）；用 >16 MiB、近上限普通文件验证。

### 6.7 限额、超时与临时空间【建议值，08 定稿】
| 项 | 建议初始值 | 说明 |
|---|---|---|
| 单文件 / 每批文件数 / 批总量 | 4 GiB / 20 个 / 8 GiB | 声明长度时开始前拒绝超限；未知长度按实际字节越界中止并清理；11 多选也受此限；确认页展示数量/总大小/「预计需预留空间」 |
| 并发与整体超时 | 每设备同时 1 批 1 文件；整体超时按体积与最低有效速率设定（08 定） | 逐文件顺序；其他批次排队或拒绝；避免资源争用；不拖垮剪贴板 |
| **邀请 TTL / 接受后开始** | **邀请 TTL 两方向均 10 min（从邀请创建时间起算，不因接受/预检/重试/开始传输延长）**；接受后 10 min 内开始；过期不可接受、可重发 | PC→手机：离线已配对手机也可收邀请（等待/离线等待，10 min 内上线可见可接受）；手机→PC：PC 不在线不能发送（无本地队列、不虚报）；手机 B 不可见 A 的任务；**正式传输前预检**失败→整批 0 字节失败、旧邀请失效（仅此阶段；正式传输中的后续文件变化见下行/§6.5） |
| **源文件版本检查（best-effort；06-R3）与预检/重试** | 创建邀请记录**文件属性+身份**（解析路径/URI、size、mtime、稳定身份；Windows 卷序列+文件 ID；Android document URI+元数据；**不是内容哈希**）；接受后、正式传输前整批预检；任一变化→整批 0 字节失败、旧邀请失效不可再接受、无旧重试；正式传输中**每文件开始读取前再次 revalidate**；后续文件读取前/读取中变化→停止该文件及剩余未发送文件，已 saved 保留/不追溯/不回滚/不重传，结果**部分失败或失败且无文件**（不称整批 0 字节）；**读取失败（读错/URI 失效/授权丢失）另按读取/传输失败（08 定，不复用源文件文案、不称完整性失败）**；重试前复验指纹，变化→旧重试不可用，只能重新选择文件/新建邀请 | 不预读全文 hash、不做快照/版本库/持续监控；只尽力检测常见变更，**不能保证识别所有内容变化（尤其原地覆盖且 size/mtime/身份不变）**，不承诺检测、不作验收失败；检测到变化时不静默改用替换内容；**SHA-256 不兜底源版本**；TTL 不因预检/重试延长；08 定字段与错误码 |
| **传输完整性（integrity；06-R3）** | 发送端读取字节流与接收端写入字节流各自计算长度+SHA-256；接收端核对一致后才 `saved`；不符→**完整性失败**，删除当前暂存/不完整目标、不显示已保存；与源版本检查失败、读取失败是**不同失败原因**（错误码/文案/重试策略分开；读取失败不复用源文件文案、不称完整性失败） | 只证明**本次实际发送/接收/落盘字节一致、未在链路或写入中损坏**；**不证明字节是邀请创建时版本，不能检测源文件内容替换，不作为源指纹兜底**；已 saved 不追溯/不回滚；08 定错误码 |
| 空闲/连接/请求头超时 | 空闲 30 s 无字节进展→失败；连接 8–10 s、请求头 10–15 s（08 定） | 超时只影响传输与对应任务，不拖垮剪贴板监听/长轮询或另一宿主 |
| **空间：Windows** | 目标卷 ≥ `ΣS + 64 MiB`（逐文件；临时文件在目标目录同卷原子改名，峰值 ≈ `ΣS + 64 MiB`，不双份） | 预检目标卷可用空间；未知长度按上限；不足→受控失败，不创建成品 |
| **空间：Android（峰值）** | 应用私有卷 ≥ `Smax + 64 MiB`；目标卷保守 ≥ `ΣS + Smax + 64 MiB`；批次总需求 ≈ `ΣS + Smax + 64 MiB`；复制期间暂存 `S` + 最终 `S` 并存 | 逐文件顺序、每文件完成后删暂存；`ΣS`=已保存+待保存最终总大小；`Smax`=最大单文件；SAF 目标空间读不到时 best-effort：写失败/ENOSPC 即失败并清理，**不伪成功**；接收确认/队列显示「预计需预留空间」（A4 例 77 MB、应用私有≈71 MB；A5 `预留约 77 MB`；具体数值由 UI 文档给） |
| 请求体 | v1 全局 16 MiB 不变（仅 `LegacyClipboardHost`）；`SecureTransferHost` 按"单文件上限+小信封"单独配置流式上限，不整包缓冲 | 两个宿主独立 Kestrel 配置；禁止把 16 MiB 套到文件；路由级覆盖不能污染 legacy 配置 |

数值是设计起点，不是最终协议；08 须把最终数值、错误码、重试建议，以及**源文件版本检查（best-effort，属性+身份）/整批预检/每文件读取前复验/传输完整性失败**的失败原因与状态语义写入协议文档（源版本失败与完整性失败分开），并在 09/10 用 >16 MiB 与近上限体量实测验证；Android 峰值公式与「预计需预留空间」在 09/10/11 验收。

### 6.8 Android 特有约束
- **单电脑范围**：首版一次只配对/连接一台电脑（与现有 `Prefs` 单组 host/port/token 一致）；无多电脑列表、无并行双连接、无自动切换。**切换电脑 = 断开当前 → 清 `lanclip_prefs` 配对（既有流程）、旧文件凭据/pin/任务/暂存/当前进程历史与 `files/media` → 回 `PairActivity` 重新扫码/配对**；旧电脑上的设备记录与安全绑定需在该电脑完整撤销才清除。新电脑需重新启用文件（重扫二维码）。Windows 仍可配对多台手机并选择目标。
- **离线发送/接收**：电脑（服务端）不在线时**不能发送**文件——无本地待发队列、不显示已发送/已排队，提示「电脑不在线」；也不存在离线接收（邀请由 PC 创建，手机无网络拿不到）；回到前台/连上后拉取自己的邀请（TTL 10 min）。PC→手机离线邀请由 PC 等待，手机上线后可见/可接受，不虚报送达。
- **离线剪贴板**：不新增离线正文历史持久化；仅当前进程已加载列表在暂时离线时继续显示，标注「仅本次打开期间」；冷启动离线没有历史，显示「离线，连接电脑后查看」；`files/media` 仅图片缓存，按清空历史/断开/切换电脑/清缓存清除（§3.4/§5.3）；不保存为新正文历史；Windows 仍以本地 `history.json` 提供离线历史。
- **file 401/403 vs v1 401**：文件路由 401/403 → 只清文件凭据/安全绑定/未完成任务/文件 Inbox，停止文件轮询并提示重扫（剪贴板仍可用）；**不清 `lanclip_prefs`、不停止 ClipboardSync**；v1 401 → 既有 `onUnauthorized` 清配对回配对页。完整撤销设备后 v1 也失效，随后按既有流程断开。文案见 §5.6。
- **源文件版本检查与变更（Android 作为发送方，06-R3；best-effort）**：源指纹=document URI+提供方元数据（名称 `OpenableColumns.DISPLAY_NAME`、大小 `OpenableColumns.SIZE`、修改时间 `DocumentsContract.Document.COLUMN_LAST_MODIFIED`；**按提供方能力读取，兼容字段缺失/空值，缺失字段不臆造**；**文件属性+身份，不是内容哈希**；不预读全文、不做快照/持续监控）；接受后、开始上传前做整批预检：文件不存在/移动/重命名/稳定身份变化/实际获得的元数据变化 → **整批 0 字节失败、旧邀请失效**，提示「**源文件已变更或不存在，请重新选择文件并发送新邀请**」；**URI 失效/授权丢失等读取/授权失败另按读取/传输失败处理**（08 定；不复用源文件文案、不称完整性失败）；正式传输中每个文件开始读取前再次 revalidate；后续文件读取前/读取中检测到源文件属性/身份变化 → 停止该文件及剩余未发送文件、已 saved 保留不追溯/不回滚/不重传，不显示未保存为已保存，结果部分失败或失败且无文件（不称整批 0 字节）；**读取失败（读错/URI 失效/授权丢失）另按读取/传输失败处理（08 定，不复用源文件文案、不称完整性失败）**；**长度/SHA-256 不符是完整性失败、不是源版本变化**；检测到变化时不静默改用替换后的文件；原地覆盖且属性/身份不变的内容替换首版可能漏检、不承诺检测、不作验收失败；重试前复验指纹，变化后旧重试不可用→`重新选择文件并发送新邀请`。已保存不回滚；TTL 仍从创建起算。
- **Phase 07 占位**：文件 tab 只显示统一占位页（无选择/发送/接收/接受/拒绝/取消），不启动 `TransferCoordinator`/`TransferApi`、不连 8766、无文件凭据/pin/任务存储；设备页「文件传输未启用」；与旧端/未就绪端/未授权文案区分（§5.6）。分享非文字/图片文件时提示占位，不传输。
- **前台限制**：首版不承诺后台常驻、不做 Android 通知/前台 Service；真正退后台/进程被回收时停止轮询、中止在途，任务标「已中断」；回前台可从头重试，不虚报「已保存」、不长期显示「传输中」。系统选择器/权限弹窗属**暂时切出**：用 `hold` 保持会话并保留待处理邀请/选择；返回时已超时则显示可重试，不丢服务端邀请；待处理邀请在打开保存位置选择器期间保留，切换保存位置不重置接受状态。
- **SAF / 存储 / 峰值**：`targetSdk 36` 分区存储，只用 SAF/MediaStore 公共 API，不申请广泛存储权限（manifest 仅 INTERNET/CAMERA；读取相册缩略图仍走系统选择器/现有 `ImageProcessor`）；保存位置用 SAF 目录树/文档；复制期间暂存与最终并存（峰值 S+S），逐文件删除暂存，按 §6.6/6.7 计算与预检；目标卷空间读不到时 best-effort + 失败即失败不伪成功；失败残留只删本次创建的暂存/未完成文档；「**预计需预留空间**」显示在接收确认/队列 UI（A4/A5；具体数值由 UI 文档给）。
- **分享 Intent 与网络**：URI 授权是临时性的：应用不在前台/进程被杀后不能假设可读；文件分享未配对/未启用时提示先设置后重新分享（大文件不做无界暂存）；图片分享必须在 UI 明确选"发原文件"或"发送到剪贴板"。明文仅用于 v1 剪贴板（保留 `usesCleartextTraffic=true` 或等价仅旧路由策略）；文件只走 TLS 8766；新客户端禁用重定向跟随，防降级；文件 401 不清剪贴板。

### 6.9 Windows 线程、双宿主与资源
- **宿主独立生命周期**：`AppHost` 不假设任一宿主成功；`HostSupervisor` 分别 Start（各自 try/catch + CancellationToken；并行或先后皆可，互不 await 依赖）、分别 Stop（各自短超时，互不取消）、分别 Restart（用于端口变更/恢复默认/故障重试）；健康状态与 lastError 供设置/设备页/托盘/日志读取；一个宿主 `Failed`/卡住/重启中不影响另一宿主继续服务，也不阻塞退出。启动顺序不要求 legacy 先成功；若 8766 被占用→安全宿主 Failed、8765 剪贴板正常；若 8765 被占用→legacy Failed、`SecureTransferHost` 仍可独立启动并服务已绑定文件请求（独立健康可用 `/api/transfer/v1/health` 或宿主状态验证）。
- **Kestrel 独立配置**：两宿主各自的 `WebApplication`/DI/日志/限额/超时/中间件实例；legacy 保留 16 MiB/请求头 32 KiB/KeepAlive 3 分钟，安全宿主用流式限额与空闲/整体超时；两宿主各自装配 `NetworkGuard`（同样拒绝公网来源）。不得通过全局静态/共享 Kestrel 配置串线。
- **端口变更/重置/回滚/防火墙**：改 legacy 端口只重启 legacy（失败回滚旧端口）；改安全端口只重启安全宿主（失败回滚旧端口）；各自「恢复默认」（8765/8766）；不连带另一宿主。8765 变化手机需改地址/重扫码（既有）；8766 变化手机通过 v1 hint 取新端口并校验同一 `fp`，pin 不匹配则硬失败。防火墙 8765+8766（07 仅 8765）；任一端口未放行时对应能力连接失败，UI 给明确提示但不阻断另一能力。
- **UI 线程**：文件 I/O、哈希、网络读写、目录枚举、可用空间检查全在后台/异步；UI 线程只做对话框、选择器、展示；禁止 UI 线程 `.Result`/`.Wait()`（退出 1 s 等待仅限停机）；进度合并节流（≤4–5 次/秒）`BeginInvoke`，不逐块 `Invoke`。Kestrel 全程 async 流式；每批状态锁只保护内存迁移；每批/文件有 `CancellationToken`；窗口隐藏不影响后台传输；真正退出时中止未完成任务并记录（首版不续传）；保留 Phase 05 的 1 s 停机策略。
- **默认/建议项 vs 需评审项**：`§6` 所列均可在 08 细化（双宿主、TLS/pin/DPAPI、重扫启用、凭据分离、401 边界、不降级、撤销/隔离、默认保存位置、状态机/幂等、10 min TTL、离线规则、单电脑、无离线历史、流式落盘、峰值公式、**源版本检查（属性+身份，best-effort）/整批预检/每文件读取前复验/传输完整性**语义、占位文案、限额起点）；需用户拍板的是 §8 六项 + 第 7 项源文件变更处理（06-R3 修正），08 前未确认的不得写成最终行为。

## 7. Phase 07–12 路线、接口与数据模型

### 7.1 阶段表（映射 `06-12-checklist.md`，含 06-R/06-R2 约定）
| 阶段 | 主要改动 | 主要风险 | 测试门 / 证据 | 本阶段不做 / 明确延后 |
|---|---|---|---|---|
| **07** 先容纳第二个模块 | Windows：`AppHost`、`HostSupervisor`+`LegacyClipboardHost`（从 `ClipServer` 抽取；**不创建 `SecureTransferHost`、不监听 8766**）、`ShellForm`+侧栏三页+设置/日志；共享层提取（DeviceDirectory/Pairing/AppPaths/Logs）；Clipboard 模块抽取；Transfer 页占位、**传输默认关闭**（无文件路由/凭据/安全宿主/数据目录）。Android：`MainActivity` 外壳+底部三 tab（文件页统一占位；**底栏固定屏幕底部、操作栏固定底部安全区、内容独立滚动**，A3/A4 隐藏底栏+底部固定操作栏）、`ForegroundSession`、`ClipboardSync`、`ShareRouter` 雏形；设备页承载配对入口（文案「文件传输未启用」）；包/URI/数据不变；单电脑；不新增离线正文历史；角标只统计本机作为接收方的待确认邀请（发送方等待不占） | 拆分导致剪贴板/托盘/关闭/同步回归；双击/自启/托盘恢复；Android 重复轮询、tab 切换/语言重建；二维码搬家；占位页误暴露操作；离线历史/`files/media` 清理回归 | 现有矩阵复跑：RID 27、build 23、安装迁移 50、托盘 40，Android JVM 38/38；v1 脚本（`qa_protocol.py`、`e2e_smoke.py`）不改仍通过；UIA 检查首次打开=剪贴板、切页不重启服务、托盘四项/关闭框/最小化恢复；**占位页**：不监听 8766、无 `SecureTransferHost`、`/api/transfer/*` 不存在、`/api/info` 无文件 hint、无 `data\security`/`data\transfers` 新建，文件页无发送/接收/选择操作且文案统一；旧端/未就绪端与占位文案区分；旧 APK 0.1.4 ↔ 新 Windows、新 APK ↔ 旧 Windows 0.1.4 剪贴板互通；老数据目录复制后启动；Android 断开/切换/清空历史清 `files/media` 的单测/手工检查；**Android 固定底栏/底部安全区/A3·A4 固定操作栏**截图与旋转/手势条/三键导航核对，中间内容独立滚动不顶出底栏；占位无角标/无收件箱条；角标只统计待确认邀请（占位时为 0） | 不启用任何传输路由/凭据/安全宿主；不改数据 schema；不改图标/包名/签名/安装路径；不碰真实安装；不开始 08 |
| **08** 协议与传输安全 | 写定 `docs/PROTOCOL.md` 增量能力+文件协议 v1（端点/字段/状态码/常量/限额/10 min TTL（创建起算）/离线/**源版本检查（文件属性+身份，best-effort）/正式传输前整批预检/每文件读取前复验/读取失败与传输完整性失败（三类失败原因分开）与重试拒绝语义**）；`ServerIdentity`、`SecureSessionService`、安全会话端点、**`SecureTransferHost` 独立宿主（8766）**、启用二维码、静态 hint；`TransferService/Store` 状态机骨架与鉴权；`allow-firewall.ps1` 支持 8766；模拟客户端与状态机测试；**隔离模式（隔离/回环）**，不向真实用户开放 | 双宿主绑定/状态未隔离；TLS/证书/DPAPI/pin 引导漏洞；旧 token 越权；文件 401 误清剪贴板；明文/密文串线；第二端口占用/防火墙；`/api/info` 兼容；TTL/离线状态 | Python 模拟客户端（真 TLS）**+ 端口占用**：①先占住 8766→启动：8765 `/api/ping`+剪贴板正常、安全宿主 Failed 但 `/api/info` 仍带 hint、手机得「文件服务暂不可用」；②先占住 8765→安全宿主仍独立启动/健康（health 或文件路由可用）、legacy Failed；③停止/重启一个宿主不影响另一个；④两宿主独立 Kestrel 配置/限额/日志 `host=`（测试端口如 18765/18766）；正确 pin、错 pin/改证书拒绝；无凭据/旧 token/跨设备拒绝且不泄露元数据；8765 文件路由 404/无信息；明文打 8766 握手失败；**file 401 + clipboard still valid → 剪贴板仍可用、仅文件侧清理**；v1 401 → 既有断开；PC 撤销文件授权 vs 完整撤销；**源版本检查（属性+身份，best-effort）、读取失败（读错/URI 失效/授权丢失）与完整性检查的失败原因分离（三者不混报）；正式传输前预检失败 0 字节；正式传输中每文件读取前复验/多文件后续源文件变化（文件 1 saved 保留、文件 2 失败、剩余未发送、部分失败）；重试复验/指纹变化后旧重试拒绝**（模拟客户端 + 状态机；字段与错误码 08 定；**原地覆盖且属性/身份不变的替换不承诺检测，不作为失败条件**）；邀请/接受/拒绝/取消/过期（10 min，自创建起算）/重复/乱序/回执丢失/幂等；PC→手机离线邀请、手机→PC PC 离线不能发送；角标只统计本机作为接收方的待确认邀请（incoming pending；发送方等待不占；状态推导单测）；A/B 隔离；日志/产物无令牌/票据/文件名/路径；`openssl s_client` 核对 TLS；旧 v1 回归 | 未完成安全会话与设备验证前仅限隔离/回环，不向真实用户开放；不要求真机（真实 SAF/TLS 09/10 验）；不写 UI 细节定稿；07 已交付的占位页保持到 09 才替换 |
| **09** 手机 → 电脑 | Android 文件页（SAF 单文件/`ACTION_OPEN_DOCUMENT`）+ `TransferApi`(TLS)+提交元数据/轮询/上传；**PC 离线不能发送**；Windows 待接收邀请 UI（来源/文件名/数量/总大小/保存位置可改/`预计需预留空间`/接受/拒绝）、`TransferSaver` 流式落盘/校验/原子改名/防重名、进度/取消、结果；**Android 发送方源版本检查（属性+身份，best-effort）/正式传输前整批预检/每文件读取前复验/重试复验（06-R3）**；文件页由占位切真实（PC 在线） | 未知长度、SAF 授权、整文件入内存、覆盖/穿越、磁盘满/校验失败残留、UI 线程卡顿、拒绝仍发正文、伪成功、**file 401 误清剪贴板**、**Windows 峰值双计**、**源文件在邀请后变更/删除/替换、旧重试误用、完整性失败与源版本失败混淆、把后续失败误称整批 0 字节** | 模拟客户端+首次真机：拒绝时 0 正文、取消/断网/断点、无覆盖、无重名、哈希双向一致、`.part` 可追踪清理、剪贴板同时可用；>16 MiB 普通文件实传并记录大小/耗时/峰值内存/源与目标 SHA-256；Windows 接收临时 `.part` 同目标目录 + 改名，峰值 ≈ ΣS+64 MiB（不双份）；**file 401 后剪贴板仍同步**；PC 离线时手机提示「电脑不在线」且无任务/无队列；TTL 10 min（自创建起算）过期不可接受可重发；**源文件变化（06-R3）**：正式传输前预检——删除/改大小/改 mtime/替换身份 → 整批 0 字节、旧邀请失效、无临时/成品残留、无旧重试，提示「源文件已变更或不存在，请重新选择文件并发送新邀请」；正式传输中每文件读取前复验；**多文件（协议级模拟客户端/状态机；UI 多选 11 开放）**：文件 1 已 saved，文件 2 在读取前/读取中被改/替换/删除 → 文件 1 保留且已 saved、不追溯/不回滚/不重传；文件 2 失败、剩余未发送不落盘、部分失败、文件 2 旧重试不可用；**完整性失败（长度/SHA-256 不符）单独断言，不当作源版本检测、不与源版本失败混报；读取失败（读错/URI 授权失效）按读取/传输失败单独错误码/文案，不复用源文件文案、不称完整性失败**；原地覆盖且属性/身份不变可能漏检、不承诺、不作验收失败；重试前复验指纹，变化后仅可重新选择文件/新邀请；**运行时只显示当前单态**（等待接受/正在发送/等待对方保存）；Windows UI 自动化不冻结；复制文字/切页/最小化不受影响 | 不做 PC→手机、多选、批量、分享文件（11）；不承诺后台/续传；不承诺离线历史 |
| **10** 电脑 → 手机 | Windows 选文件/拖入→选择并确认目标手机（**离线已配对手机可选，等待/离线等待**）→创建邀请（10 min）；Android 前台轮询本设备邀请→接受并选保存位置（显示「预计需预留空间」，A4 数值由 UI 文档给）→下载→暂存校验→SAF 写入→`saved`；**逐文件删暂存、按峰值公式预检**；**PC 发送方源版本检查（属性+身份，best-effort）/正式传输前整批预检/每文件读取前复验/重试复验（06-R3）**；离线等待/超时/取消；PC 托盘隐藏时收到手机请求恢复窗口；**单电脑/切换**；手机 B 隔离；**file 401 不清剪贴板**；Android 冷启动离线/进程内离线历史与 `files/media` 清理 | Android 后台/选择器切出、邀请游标/重复、未知长度、SAF 写入失败残留、**峰值空间不足/伪成功**、设备隔离、通知失效仍可应用内处理、单电脑切换残留旧凭据、离线历史误持久化、**PC 源文件在邀请后变更/删除/替换与旧重试误用、完整性失败与源版本失败混淆、后续失败误称整批 0 字节** | 模拟双手机+真机：A 可见可接受、B 不可见/不可下载/不可取消；离线 A 在 10 min 内上线可见可接受、超时不可接受可重发；保存位置选择器期间邀请保留；切后台无假送达；PC 托盘隐藏收到请求可恢复；重名/空文件/中文 emoji/原图字节一致；超时/取消/断网状态一致；**Android 峰值**：复制期间暂存+最终并存、逐文件删暂存，应用私有 ≥Smax+64 MiB、目标 ≥ΣS+Smax+64 MiB（或明确不可读时 best-effort 且写失败不伪成功），A4 `预计需预留约 77 MB`/A5 `预留约 77 MB`（UI 数值，公式以 §6.6/6.7 为准）；**PC 源文件变化（06-R3）**：正式传输前预检——删除/改大小/改 mtime/替换身份 → 整批 0 字节、旧邀请失效、无临时/成品残留、无旧重试，提示「源文件已变更或不存在，请重新选择文件并发送新邀请」；**多文件（PC 发送方）**：文件 1 已 saved，文件 2 在读取前/读取中被改/替换/删除 → 文件 1 保留且已 saved、不追溯/不回滚/不重传；文件 2 失败、剩余未发送不落盘、部分失败、文件 2 旧重试不可用；每文件读取前复验；**完整性失败（长度/SHA-256 不符）单独断言，不当作源版本检测；读取失败（读错/URI 授权失效）按读取/传输失败单独错误码/文案，不复用源文件文案、不称完整性失败**；原地覆盖且属性/身份不变可能漏检、不承诺、不作验收失败；重试前复验指纹，变化后仅可重新选择文件/新邀请；**W7/A7 设计三态对照但运行时只显示当前单态**（三者都不是成功）；**角标只统计本机作为接收方的待确认邀请**（incoming pending；发送等待/传输中/已保存/失败不占）；**单电脑切换**清旧凭据/旧任务与 `files/media`；**冷启动离线无历史**、进程内离线列表标注「仅本次打开期间」；file 401 后剪贴板仍可用；剪贴板无文件记录 | 不做多选/批量/分享（11）；不做后台推送/通知服务、断点续传、多电脑、离线历史 |
| **11** 日常体验与正式图标 | 多选/批次队列、逐文件结果、总进度、取消、仅重试失败（从头）；最近传输/打开所在位置/清理记录；Android 清空历史/缓存清理与 `files/media` 清理规则落地；Android 分享单/多文件、图片"原文件/剪贴板"选择、保留文本分享；Windows 拖放仅确认不静默；按用户选定的 **A–F 六套候选**（F 为当前推荐、待确认；不再新增候选）之一产图标（矢量源、Windows 多尺寸 ICO/简化托盘图标、Android 自适应前景背景/单色/兼容资源）；zh/en 文案同步（含占位/离线/预计需预留空间/源文件变更/401 文案） | 批次复杂化与重试重复写入；多文件峰值 ΣS+Smax+64 MiB 预检错误；**多文件源变更后失败项重试/旧邀请失效、把后续失败误称整批 0 字节、完整性失败与源版本失败混淆**；分享 URI 权限/重复 Intent；图标多尺寸/托盘可读性；文案缺 key；Android "打开所在位置"受 SAF 限制；离线缓存清理误删已保存文件 | 矩阵行 1/4/5/6 组合：多文件逐项哈希、部分失败只重试失败且已完成不重复；**多文件源变更（06-R3）：预检任一变化整批 0 字节；正式传输中文件 1 已 saved 后文件 2 读取前/读取中变化/删除/替换 → 文件 1 保留不追溯/不回滚/不重传、文件 2 失败、剩余未发送不落盘、部分失败、文件 2 旧重试不可用；已保存不重传；完整性失败（长度/SHA-256）与源版本失败分开断言；原地覆盖且属性/身份不变不承诺检测、不作验收失败**；批峰值预检与逐文件删暂存；重复分享 Intent 不重复发送；图标预览（Windows 16/24/32 实际尺寸、深浅任务栏、Android 圆形/圆角方形/单色；F 当前推荐入界面）；`LocaleFilesTest` 等文案测试；真实安装截图核对；Android 打开/定位失败有明确说明；清空历史/断开/切换/清缓存后 `files/media` 清空且 SAF 已保存文件仍在 | 不做文件夹、PC↔PC、手机↔手机、多电脑、公网、后台常驻、离线正文历史；不改变包名/签名/URI/安装目录/数据路径；旧图标资源到定稿前保留 |
| **12** 验收、升级、回滚 | 全矩阵实跑；0.1.3/0.1.4→新版升级与回滚；确认 `data\transfers`、`data\security`、`Downloads\LanClip` 接收文件全程保留；更新 PROTOCOL/README/CHANGELOG/QA 报告；版本与产物；防火墙/安装脚本最终核对；**post-12 剪贴板 HTTPS 不在本轮范围** | 脚本触碰用户数据/接收文件；旧安装被覆盖；升级丢配对/历史/语言；回滚删已收文件；双宿主端口/防火墙回归；证据未脱敏/未标未验证 | 执行 transfer-contract 全矩阵 + 06-R 新增矩阵行（双宿主故障隔离、file 401 保留剪贴板、TTL/离线/单电脑/离线历史/峰值空间/占位态）+ **06-R2 新增矩阵行（源文件在邀请后变更/删除/替换、角标仅本机作为接收方的待确认邀请、运行时三态单态、Android 固定底栏/安全区）** + **06-R3 修正/新增：多文件传输期间后续源文件变化（文件 1 saved 保留、文件 2 失败、剩余未发送、部分失败、旧重试不可用）、源版本失败 vs 完整性失败分开、原地覆盖属性不变不承诺检测且不作验收失败**；至少一轮真实 Android↔Windows 双向哈希校验；升级/回滚哨兵（历史、设备、设置、`history.json`/`media`/`devices.json`/`settings.json`/`seq.txt`、`data\transfers`、`Downloads\LanClip` 文件逐字节/哈希不变）；既有剪贴板/自启/托盘/安装回滚套件不删；最终 EXE/APK 绝对路径、版本、SHA-256；日志/截图脱敏检查；未验证项明确列出 | 不承诺动态插件、微服务、全量重写、跨重启续传、后台常驻、公网中转、PC/手机互传、文件夹、远程发现、自动更新服务；不做剪贴板 HTTPS（post-12）；不做 Android 多电脑/离线历史 |

### 7.2 接口草图（C#，拟定，非生产代码）
```csharp
// windows/App/AppModule.cs + Shared/...（拟定；07 定形，08 细化传输接口）
public interface IAppModule { string Id { get; } /* "clipboard"|"transfer"|未来模块 */ Task StartAsync(ModuleContext ctx, CancellationToken ct); Task StopAsync(CancellationToken ct); }
public interface IHttpModule { void MapRoutes(IEndpointRouteBuilder routes, EndpointKind kind); } // LegacyV1Http 只由 LegacyClipboardHost 调用；SecureHttps 只由 SecureTransferHost 调用
public sealed class ModuleContext { public required AppPaths Paths { get; init; } public required SettingsStore Settings { get; init; } public required IDeviceDirectory Devices { get; init; } public required IShellInbox Inbox { get; init; } }
public interface IDeviceDirectory {
    IReadOnlyList<DeviceView> GetViews(TimeSpan onlineWindow);
    DeviceRecord? AuthenticateLegacyToken(string token);                  // 只用于 8765 v1 路由
    bool TryGetSecureBinding(string deviceId, out SecureBinding binding); // 文件能力门槛
    event Action<string>? DeviceRevoked;                                  // 模块自清理任务/Inbox
    bool Revoke(string deviceId);                                         // 删 v1 哈希 + 安全绑定 + 未完成任务（剪贴板也失效）
    bool ResetFileAuthorization(string deviceId);                         // 只删安全绑定/文件授权；保留 v1 配对
}
public interface IShellInbox { IReadOnlyList<InboxItem> GetItems(); void Publish(InboxItem item); event Action? Changed; } // PendingInvite/ReceivedFile/FailedTransfer；剪贴板页/侧栏/托盘只订阅
// windows/Modules/Transfer/ITransferService.cs（本机 UI 与端点共用；08 定稿）
public interface ITransferService {
    event Action<TransferBatch>? BatchChanged;
    Task<TransferBatch> CreateOfferAsync(string receiverDeviceId, IReadOnlyList<SourceFile> files, CancellationToken ct); // 离线已配对手机也可
    Task<TransferBatch> AcceptIncomingAsync(string batchId, string? newSaveDirectory, CancellationToken ct); // PC 本机
    Task RejectIncomingAsync(string batchId, CancellationToken ct);
    Task CancelAsync(string batchId, CancellationToken ct);
    Task<IReadOnlyList<TransferBatch>> GetRecentAsync(int limit);
    Task RetryFailedAsync(string batchId, CancellationToken ct);          // 仅从头重传失败文件；重试前复验源指纹，指纹变化则拒绝（06-R2）
    Task ClearRecordsAsync();                                             // 只删元数据/临时物，不删成品
}
// App/HostSupervisor（拟定，非生产代码）：分别持有 LegacyClipboardHost / SecureTransferHost（各自 WebApplication/Kestrel），
// 提供逐宿主 Start/Stop/Restart、端口变更回滚、HostHealth（Stopped/Starting/Running/Failed、port、lastError）与 HostChanged 事件；一宿主失败不抛出到另一宿主。
```
`EndpointKind` 决定宿主：`LegacyV1Http` 只在 `LegacyClipboardHost`（8765）注册，`SecureHttps` 只在 `SecureTransferHost`（8766）注册；**不是同一 Kestrel 的两个监听**。`TransferModule` 不实现 `LegacyV1Http`；`ClipboardModule` 首版不实现 `SecureHttps`（剪贴板不迁 TLS，见 §7.6）。`HostSupervisor` 的启动/停止/重启与健康状态按 §3.2/6.9 隔离，任一宿主失败不阻断另一宿主或应用退出。

### 7.3 接口草图（Java，拟定，非生产代码）
```java
// shell/ForegroundSession.java（拟定；LanClipApp 懒创建并持有，进程内唯一）
public final class ForegroundSession {
    void onShellStarted(); void onShellStopped(); // MainActivity.onStart / onStop（无活动 hold 才停；有 hold 延迟）
    Hold hold(String reason, long maxMs);         // SAF/权限弹窗的受控宽限，超时自动释放
    void addListener(Listener l);                 // 连接态、401、Inbox 变化；页面只订阅
    ApiClient clipboardApi();                     // v1 明文，仅剪贴板（HTTP 8765）
    TransferApi transferApi();                    // 仅已固定证书的 TLS（8766）+ 文件凭据；07 不存在
}
```
其余组件：`ClipboardSync`（原 `SyncController` 的轮询/退避/401/协议处理，由 Session 启停，不持有 Activity；收到 v1 401 才触发既有清配对/回配对页）；`TransferCoordinator`（邀请轮询、状态机、上传/下载队列、重试、Inbox、10 min TTL（创建起算）/离线等待、单电脑约束、峰值预检、**发送方源版本检查（文件属性+身份，best-effort）/正式传输前整批预检/每文件读取前复验/传输中变更/重试复验（06-R3）**；不依赖 Fragment；**07 不启动**）；`TransferApi`（流式 `HttpsURLConnection`、SPKI pin、文件凭据、禁重定向，不复用整包缓冲的 `ApiClient`；**文件 401/403 只回调文件侧清理，不通知 `ForegroundSession` 清 v1 配对**）；`SaveTarget` 接口（`createTarget → openOutput → commit/abort`，Android 用 SAF 实现）；`DeviceBindingStore`（Keystore 包装的 pin/凭据存储，与 `lanclip_prefs` 旧键隔离；**断开/切换清 pin+凭据；文件 401/403 只清文件凭据、保留 pin**）；`ClipboardHistory`（内存，不持久化；当前进程离线可显示，标注「仅本次打开期间」）。

### 7.4 数据模型草图（高层，字段名 08 定）
```jsonc
// data\transfers\tasks.json（拟定；仅本机；原子替换；不进日志；文件能力启用后才创建）
{ "version": 1, "eventSeq": 42, "batches": [{
    "batchId": "b_…", "requestKey": "…", "direction": "phone_to_pc", // 或 pc_to_phone
    "senderId": "d_…", "receiverId": "pc",                           // 或手机 deviceId
    "state": "saved", "createdAt": 0, "expiresAt": 0, "updatedAt": 0, "eventSeq": 41, "seen": true, // expiresAt = createdAt + 10 min
    "files": [{ "fileId": "f_…", "displayName": "…", "sizeBytes": 123, "mime": "…", "sha256": "…",
        "state": "saved", "bytesTransferred": 123, "attempt": 1, "errorCode": null,
        "savedName": "…", "savedLocation": "…", // 本机保存路径/Android content URI；仅本地元数据，不写日志
        "sourceFingerprint": { "pathOrUri": "…", "sizeBytes": 123, "mtimeMs": 0, "stableId": "…" } // 文件属性+身份（非内容哈希）；仅发送方本地；不随协议发给接收端；不写日志
    }]
}] }
// data\transfers\cursors.json: { "d_<deviceId>": 41 }   // 每设备独立文件事件游标，与剪贴板 seq.txt 无关
// data\security\secure-devices.json: { "d_<deviceId>": { "credentialHash": "…", "scopes": ["transfer"], "createdAt": 0, "revokedAt": null } }
```
- 09/10 首版可先单文件，模型保留 `files[]` 与逐文件状态，11 起开放多选；任务历史保留上限（建议 200 条已完成）在 08/11 定，超出只裁元数据、绝不删成品。`eventSeq` 为传输专用计数器（独立于 `seq.txt`），服务端按设备维护游标，手机只看到自己的批次变化。**Android 不新增离线剪贴板历史文件/数据库**；`files/transfers` 只存传输任务，不存正文历史；`files/media` 仍为剪贴板图片缓存。`requestKey` 仅幂等去重；邀请有效期由 `expiresAt`（创建时间 + 10 min）表达。**`sourceFingerprint` 为 06-R3 发送方本地字段（文件属性+身份，非内容哈希；best-effort）**（PC 发送方写 `tasks.json`；Android 发送方写本机 `TransferStore`；接收端不存/不需要）；稳定身份用 Windows 卷序列+文件 ID / Android document URI+提供方元数据；字段名、失败原因（源版本失败如 `source_changed_or_missing` vs 完整性失败如 `integrity_mismatch`，08 定）、预检/重试拒绝错误码 08 定。`sha256` 字段仅用于传输完整性/保存校验，**不作为源版本依据**。

### 7.5 明确不做 / 不承诺（首版）
- 不做动态插件/插件市场/运行时热插拔；不做微服务/多进程/全量重写/更换技术栈。
- 不做文件夹传输、PC↔PC、手机↔手机、多电脑互传/发现、陌生设备发现（mDNS 等）、公网中继/云盘、自动更新服务；不做跨重启续传、按字节断点续传、后台常驻下载（Android 必须前台）、Android 通知推送、自动保存/打开/执行、源文件预览/转码/压缩、文件内容进剪贴板。
- **不做源文件内容快照/版本库/持续文件系统监控/预读全文 hash**；源文件版本检查仅“文件属性+身份”的 best-effort 检测，不保证识别全部内容变化（尤其原地覆盖且 size/mtime/身份不变），也不以此作为验收失败项；更强保证（源文件快照、预读全文 hash、文件系统 watch 等）只能留待未来版本，不在首版/本轮。**传输完整性（SHA-256/长度）只证明本次发送/接收/落盘字节一致，不用于证明源文件自邀请以来未变。**
- Android 首版不做：多电脑列表/并行连接/自动切换、离线正文历史持久化、离线发送（电脑不在线时无队列）、后台收发；`files/media` 不是离线正文历史。剪贴板迁 HTTPS 不纳入 07–12（post-12，见 §7.6），不保证旧明文剪贴板的机密性，不承诺旧设备能用文件能力；图标定稿前保留旧资源，不改包名、签名、URI scheme、安装目录、数据路径；产品名暂用 LanClip。
- 文件能力未启用的 07 不提供任何发送/接收/文件操作、无 8766 监听/文件路由/凭据；用户可见只显示统一占位文案（不暴露技术流程）。

### 7.6 Post-12 / 后续安全升级：剪贴板迁移到 HTTPS（本轮不实现，不纳入 07–12）
> 说明：以下只是后续方向存档，**不纳入 07–12 首版，不改变本轮协议/PROTOCOL v1、不变更 07–12 阶段表与测试门**；需 12 之后单独立项、评审与协议版本规划。
- **目标**：将剪贴板同步（及长轮询/图片下载等）从明文 HTTP 逐步迁到已验证对端身份的 TLS 通道（可复用 `SecureTransferHost` 的 TLS/pin/设备凭据/身份体系，或设统一安全通道），最终减少 v1 明文 token/正文/图片在局域网内被嗅探的风险；不改变剪贴板数据模型、`seq` 语义与历史数据。
- **兼容过渡**：保留 v1 HTTP 端点作为兼容期（旧端、旧配对、旧二维码仍可用）；新增能力协商/双栈：旧端只走 v1；新端在已固定/已验证的安全通道可用时优先走安全通道，不静默降级；安全通道不可用时按后续评审决定「仅本地/提示」还是显式回退 v1（默认不能把安全降级隐藏在后台）；可能引入新的协议版本/端点前缀与 `protocol` 协商（细节后续定）。
- **旧设备/旧配对升级**：沿用「旧设备保留剪贴板配对，首次启用安全通道需重扫二维码 + 一次性票据」的模式（复用/扩展 §6.2 的 TLS/pin/设备凭据/撤销；文件凭据与剪贴板安全凭据的 scope 分开）；旧版与新版的交叉矩阵、v1 token 与安全凭据并存/撤销/降级策略在后续单独设计；旧版继续明文 v1 的风险须在 README/UI 明示。
- **不在本轮**：不迁移任何剪贴板请求、不改 v1 行为/端口/截图/文案承诺、不新增剪贴板安全端点/凭据/存储、不把剪贴板纳入 08 的文件协议、不改变 09/10 的拓扑与验收；本轮只说「明文 HTTP 仅用于 v1 剪贴板兼容」，不在 07–12 承诺剪贴板机密性。后续需评估：长轮询/大图/性能、移动端 TLS/pin 维护、旧端淘汰与 v1 下线条件、协议升级与回滚。

## 8. 待用户评审的决策（6 项 + 源文件变更处理；06-R3 修正）

| # | 决策 | 选项 | 建议 | 影响 / 未决时 |
|---|---|---|---|---|
| 1 | TLS 端口、证书与双宿主/旧设备启用流程 | A：**两个独立宿主**——`LegacyClipboardHost` 保留 HTTP 8765 v1；新增 `SecureTransferHost`（独立 `WebApplication`+TLS，HTTPS 8766，仅文件/安全会话），故障隔离；自签 P-256+DPAPI；QR 加 `fp/安全端口`，旧设备**重扫二维码**启用（票据一次性）。B：8766 留旧 HTTP、8765 升 TLS（不推荐：破坏旧端默认端口/双宿主复杂度）。C：同一端口 ALPN/探测（不推荐：复杂无收益、违背独立宿主隔离） | **A**；旧设备首用文件重扫二维码仍保留（不是仅 6 位码/旧 token）；防火墙放行 8765+8766；07 不启动安全宿主 | 影响防火墙/安装脚本、二维码与配对页/设备页交互；选 B/C 会改变 07–10 工作量与旧端兼容；阻塞 07 占位/08 开工 |
| 2 | 默认保存位置、确认方式与「预计需预留空间」 | Windows：Downloads\LanClip（可改）vs 每次重选 vs 记住上次；Android：SAF 目录树（记住授权）vs 每次逐文件保存；是否允许默认位置不询问直接接受；空间预检展示 | Windows 默认 Downloads\LanClip（Known Folder，可重定向），每批可改；Android 首次选择并记住目录树，可更改；每批接受前显示保存位置与「**预计需预留空间**」（Android：目标卷 `ΣS+Smax+64 MiB`、应用私有卷 `Smax+64 MiB`，A4 例 `预计需预留约 77 MB` / 应用私有约 71.3 MB、A5 `预留约 77 MB`；Windows ≈`ΣS+64 MiB`，W4 例 `预计需预留约 90 MB（含 64 MiB 余量）`；具体数值由 UI 文档给）；不自动接受 | 影响接收邀请 UI、原型、Android 权限、空间不足提示与"打开所在位置"；也是卸载/回滚不删的边界 |
| 3 | 目标选择 UX（发给谁、怎么确认）与离线/单电脑 | A：先选文件→确认框/面板选目标并核对文件/大小→发送。B：先选设备→再选文件。C：拖入/分享直接发默认设备（**不采用**：易误发）。**06-R 固定**：PC→手机可选离线已配对手机（等待/离线等待，10 min 内上线可见可接受）；手机→PC 电脑离线不能发送（提示电脑不在线）；Android 首版单电脑；图片分享的"原文件/剪贴板"选择位置 | **A**：Windows 选文件/拖入→确认框（目标设备+文件列表+总大小）；离线已配对手机可选并显示等待；Android 文件页/分享→确认面板；单电脑切换=断开+重扫；绝不静默发送、不默认群发 | 影响原型与 09/10/11 交互实现；选 B 需调整文件传输页信息层级；**06-R2 固定 UI 行为**：角标只统计本机作为接收方的待确认邀请（incoming pending；发送方等待不占）；发送等待三态仅设计对照可同屏、运行时单态；Android 底栏固定屏幕底部、操作栏固定底部安全区、内容独立滚动 |
| 4 | 图标方向与风格（A–F 六候选；F 当前推荐） | **保留 A–F 六套原创候选，不再新增候选**（概念、并排对比、推荐与取舍**以 `docs/roadmap/06-icon-candidates.md` 最新版和 `docs/design/phase-06/icons/` 为准**）；**F「双屏一线 / Screen Link」为当前推荐**（A–F 已在 `icon-in-context.png` 同环境对比；F 屏幕语义更清晰、无耳机/挂锁联想）；风格（线性/面性等）以图标文档为准；要求不依赖剪贴板、文件夹、字母细节或既有品牌标志；16/24/32、深浅任务栏、Android 圆形/圆角方形/单色预览见图标文档 | **F 为当前推荐，待用户确认**；**暂不替换正式应用图标/资源**（不生成/替换 `.ico`、mipmap、adaptive XML、托盘资源）；阶段 11 才定稿/落地；旧资源保留 | 决定 11 的图标资源替换与 README/安装器截图；不改包名/签名/URI/安装目录/数据路径；未决前不替换正式资源；**不新增图标相关决策/结构**；产品名保持 LanClip |
| 5 | 产品名 | 保持 **LanClip**；备选名仅记录、未采用（如 LanFlow、邻传、LANDeck） | **保持 LanClip**（暂用并延续到 12）；未来更名须单独立项评估包名、签名、`lanclip://` URI、安装目录与数据路径兼容 | 改名牵动旧安装/配对二维码/数据目录与用户认知成本；本阶段不建议，不影响功能设计 |
| 6 | 首版限额与过期默认值 | 建议：单文件 4 GiB / 批 20 文件 / 批 8 GiB / 每设备同时 1 批 1 文件 / **邀请 TTL 两方向均 10 min（从邀请创建时间起算，不因预检/重试延长）** / 接受后 10 min 内开始 / 空闲 30 s / 余量 64 MiB / Android 峰值 `ΣS+Smax+64 MiB`（应用私有 ≥`Smax+64 MiB`、目标保守 ≥`ΣS+Smax+64 MiB`）/ Windows 峰值 ≈`ΣS+64 MiB`；UI「预计需预留空间」；源版本检查（属性+身份，best-effort）/预检/重试按 §6.5 与第 7 项（06-R3 修正） | 接受上述起点，08 写定时按实测微调；如常传大视频可评估提高单文件上限；TTL 不再区分方向，均 10 min；PC→手机离线邀请同受 10 min；手机→PC PC 离线不能发送；正式传输前预检失败整批 0 字节、重试复验源指纹；正式传输中后续文件变化按 §6.5 部分失败/已保存保留 | 影响 08 协议常量、09/10/11 限额/超时/空间用例、接收前空间检查与 UI 文案（"超过上限"/"预计需预留空间"/"等待对方接受"/"电脑不在线"/"源文件已变更或不存在，请重新选择文件并发送新邀请"）；未定前 08 以建议值实现并标明可调 |
| 7 | 源文件在邀请发出后变更/删除/替换的处理（06-R2 提出，06-R3 修正） | A（推荐，当前稿）：邀请时记录**文件属性+身份**（解析路径/URI、size、mtime、稳定身份；Windows 卷序列+文件 ID；Android document URI+元数据；**不是内容哈希**）；不预读全文 hash、不做快照/版本库/持续监控；**尽力（best-effort）检测常见变更**（不存在/删除/移动/重命名/身份/size/mtime 变化等），**不能保证识别所有内容变化**（原地覆盖且属性/身份不变可能漏检，不承诺检测、不作为验收失败）。接受后、正式传输前做**整批预检**：任一变化→**整批 0 字节失败**、旧邀请失效不可再接受、不保存/不残留/无旧重试，提示「源文件已变更或不存在，请重新选择文件并发送新邀请」；**正式传输中每个文件开始读取前再次 revalidate**；后续文件读取前/读取中变化→停止该文件及剩余未发送文件，**已 saved 保留且不追溯/不回滚/不重传**，结果部分失败或失败且无文件（不称整批 0 字节）；重试前复验，变化则旧重试不可用，只能重新选择文件/新邀请。**SHA-256/长度仅用于传输完整性**（证明本次发送/接收/落盘字节一致，不证明源版本，不兜底检测内容替换）；源版本失败与完整性失败分开报错；**读取失败（读错/URI 失效/授权丢失）单独按读取/传输失败处理**（08 定；不复用源文件文案、不称完整性失败）。B：只让变更文件失败、其余文件继续（不采用）。若需更强源版本保证（源文件快照/预读全文 hash/文件系统 watch 等）只能未来版本，**不在首版/不在本轮** | **A**；不新增架构重构；源版本检查为 best-effort，不承诺检测所有内容变化，不以漏检作为验收失败；检测到变化时不静默改用替换内容；已 saved 不回滚；SHA-256 仅完整性、不是源版本依据 | 影响 08 协议字段（`sourceFingerprint` 仅发送方本地、`source_changed_or_missing`/`integrity_mismatch` 等失败原因与重试拒绝错误码，08 定）、09/10/11/12 测试门与 W6/A6 文案；选 B 需重写预检/批次语义与「不保存任何文件」承诺；更强保证为未来版本 |

> 建议评审顺序：1（双宿主/安全/端口，阻塞 07 占位与 08 开工）→ 2、3（交互原型/离线/单电脑）→ 4、5（A–F 图标/品牌，F 当前推荐）→ 6（协议常量，08 定稿前给结论即可）→ 7（源文件变更处理，06-R3 修正；按推荐即不改已通过方案）。**已由 06-R 固定、不再作为开放项**：模块化单体；双宿主独立启停与故障隔离；`HostSupervisor`；托盘实现；07 占位与 07–12 阶段拆分；数据/端口/路径兼容；邀请 TTL 10 min（创建起算）/离线规则；Android 单电脑；不新增离线历史；文件 401 不清剪贴板；Android 峰值空间公式；剪贴板 HTTPS 推迟到 post-12。**06-R2 已统一、不再开放**：角标只统计本机作为接收方的待确认邀请（发送方等待不占）；发送等待三态设计对照/运行时单态；Android 固定底栏/操作栏底部安全区/内容独立滚动；「预计需预留空间」；图标保留 A–F 不新增候选、F 当前推荐、暂不替换正式应用图标；产品名 LanClip。**06-R3 已修正、不再开放**：源文件版本检查=文件属性+身份（best-effort、非内容哈希，不保证全部内容变化）；正式传输前整批预检/整批 0 字节；正式传输中每文件读取前复验；后续文件变化→部分失败/失败且无文件、已 saved 保留不追溯；SHA-256 仅传输完整性、不兜底源版本；原地覆盖且属性/身份不变不承诺检测、不作验收失败；更强保证留待未来版本；**不新增架构重构**。**同步状态（本文不改这些文档）**：`06-ui-prototypes.md` 与 16 屏已由 ui-designer 按 06-R3 完稿（§8.5 A–F：属性+身份 best-effort / 正式传输前整批预检 / 每文件读取前复验 / 读取失败单独归类 / 完整性仅完整性 / 重试复验；多文件后续变化与盲区；A4/A5/W4/W5 数值、固定底栏/安全区、运行时单态、角标 incoming pending 保持；`verify.py` 全过，旧“hash 兜底/传输中变更·读错·hash 不符混写”表述已移除；负向控制/总览图按 ui-designer 报告）；`06-design-review.md`/`06-12-checklist.md` 仍需 root 收录 06-R2/06-R3 增量（源文件版本检查 best-effort、读取失败单独归类、完整性仅完整性、多文件后续变化、角标 incoming pending、运行时单态、固定底栏/安全区、F 当前推荐）；`06-icon-candidates.md` 已为 A–F + F 推荐，无需新增候选；`transfer-contract.md` 已最小加一句哈希范围澄清（完整性哈希不证明源版本；源文件变化检测见架构 §6.5）。

## 9. 验证与验收策略

### 9.1 测试分层
| 层 | 内容 | 运行方式 / 现有基础 | 不能证明什么 |
|---|---|---|---|
| L1 单元（纯逻辑） | 文件名清洗/保留名/重名后缀；状态机迁移与竞争；10 min TTL（创建起算）/过期/接受后开始/空闲 30 s；离线邀请状态；幂等/回执丢失；字节计数/哈希流；SPKI 指纹/pin 比较；**空间公式（Windows ΣS+64 MiB、Android ΣS+Smax+64 MiB、应用私有 Smax+64 MiB）**；**file 401 只清文件侧 vs v1 401 清配对的分流逻辑**；限额/授权矩阵；单电脑切换/缓存清理状态；**源版本检查仅比较文件属性+身份（非内容哈希；best-effort）；正式传输前整批预检失败→整批 0 字节/旧邀请失效/无旧重试；正式传输中每文件读取前复验+多文件后续变化→已 saved 保留不追溯/不回滚/不重传、当前与剩余未发送失败、部分失败或失败且无文件；重试前复验/源指纹变化拒绝；**SHA-256/长度→完整性失败，独立于源版本失败（不做源版本兜底）；读取失败（读错/URI 失效/授权丢失）单独归类（读取/传输失败，08 定；不复用源文件文案、不称完整性失败）**；不承诺检测属性/身份不变的原地覆盖；角标仅本机作为接收方的待确认邀请（incoming pending invitations 计数；发送方等待不占）；三态→运行时单态映射** | Windows 现有 `tests/windows/IntegrityRidTests` 控制台单测风格（可加 `TransferUnitTests`）；Android JVM JUnit（已有 8 个测试类：`ClipTest`、`ImageMathTest`、`LimitedReaderTest`、`LocaleFilesTest` 等） | 系统 TLS、SAF、真实 HTTP 栈、双宿主端口占用、UI 线程/托盘、冷启动/进程重建 |
| L2 模拟客户端（无需真机） | Python 假手机 A/B：真实 TLS（`ssl`）+ 真实 HTTP 8765/8766；旧 v1/新安全配对；能力查询/静态 hint；邀请/接受/拒绝/取消/过期（10 min）/离线（PC→手机离线邀请；手机→PC 停掉服务器=PC 离线不能发送）；上传/下载（流式、>16 MiB、chunked 未知长度、慢流/断流、错哈希、超限）；回执丢失/重复；跨设备访问；错 pin/改证书/旧 token；**file 401/403 + 剪贴板仍有效 → 剪贴板继续；v1 401 → 断开**；**端口占用下双宿主独立启动/健康/停止/重启**；占位/未就绪 hint 状态；**源文件在邀请后变更/删除/替换（假手机/测试文件：删文件、改大小、改 mtime、替换身份；正式传输前预检→整批 0 字节/旧邀请失效；正式传输中多文件：文件 1 已 saved 后文件 2 读取前/读取中被改/替换/删除→文件 1 保留且已 saved、不追溯/不回滚/不重传，文件 2 失败、剩余未发送不落盘、部分失败、文件 2 旧重试不可用；每文件读取前复验；完整性失败（错哈希/长度不符）与源版本失败分别断言、不互为兜底；读取失败（读错/URI 失效/授权丢失）按读取/传输失败单独断言；属性/身份不变的原地覆盖不作为失败条件）；角标仅本机作为接收方的待确认邀请（incoming pending；发送方等待不占；accept/reject/cancel/expire/transfer 后递减）** | 新建 `tests/transfer/`（复用 `qa_protocol.py` 的 HTTP/配对经验但不改旧脚本）；可脚本化断网/半途断开；端口占用测试用空闲隔离端口（如 18765/18766）；独立数据目录/端口；源文件变更用测试目录合成文件副本 | Android Conscrypt/Keystore、SAF 权限/URI、真实空间不足、Activity 生命周期/冷启动/切后台、分享 Intent、单电脑切换 UI、真实底栏/安全区/多屏尺寸/字体缩放 |
| L3 Windows 系统集成 | 真实剪贴板、托盘注册/恢复/关闭框/`--minimized`、拖放、文件/保存对话框、最小化到托盘时传输、UIA 可读的进度/取消/条幅、通知失效路径、**占位页 UIA**、**端口占用下的宿主健康/日志（`host=legacy/secure`）/设置页错误/回滚**、Windows 空间不足/峰值；**Windows 发送方源文件在邀请后删除/改大小/改 mtime/替换 → 正式传输前预检 0 字节；多文件：文件 1 已 saved 后文件 2 读取前/读取中变化→文件 1 保留、文件 2 与剩余未发送失败、部分失败、旧重试不可用、已保存不重传；每文件读取前复验；完整性失败（长度/SHA-256）与源版本失败分开断言/UIA 文案；属性/身份不变的原地覆盖不作为验收失败；角标只统计本机作为接收方的待确认邀请（发送方等待不占）；发送等待运行时仅当前单态（W7 设计三态对照不入运行时）；`预计需预留约 90 MB` 等空间提示** | 现有 `test-tray-registration.ps1`（UIA+PostMessage）、`test-install-migration.ps1`、`test-build-safety.ps1` 与新增 UIA 脚本；真实 Windows 桌面、隔离实例/端口；可真实占用 18766/18765；源文件变更用隔离测试副本 | Android 行为；真实跨设备网络性能；真实手机空间/SAF；Android 底栏/安全区 |
| L4 真机/模拟器（Android+Windows） | Android 平台 TLS/pin、Keystore、SAF（OpenDocument/Tree、persistable grant、云端/未知长度、输出失败/残留、**低空间/满盘/峰值并存**）、分享单/多文件、图片选择、前台→选择器→后台/重建、**冷启动离线无历史/进程内离线列表「仅本次打开期间」、断开/切换电脑清凭据与 `files/media`、file 401 后剪贴板继续**、真实 Wi-Fi/热点、两手机 A/B；**Android 源文件变更（SAF 文件被修改/删除/替换 → 正式传输前预检整批 0 字节失败；URI/授权失效/读错另按读取/传输失败；正式传输中多文件：文件 1 saved 后文件 2 读取前/读取中变化→文件 1 保留、文件 2 与剩余未发送失败、部分失败、重试不可用；每文件读取前复验）；完整性失败（长度/SHA-256）与源版本失败分开；读取失败（读错/URI 授权丢失）按读取/传输失败单独归类、不套源文件文案；属性/身份不变原地覆盖不承诺检测/不作验收失败；固定底栏与底部安全区操作栏（手势条/三键导航/360×640、393×852、412×915、130% 字体；中间内容独立滚动不顶出底栏）；运行时发送等待单态；角标只统计本机作为接收方的待确认邀请（本机发送等待不占）；A4 `预计需预留约 77 MB`/A5 `预留约 77 MB` 展示**；最终至少一轮真实 Android↔Windows 双向哈希校验 | 仓库记录此前无手机/模拟器；09 前准备真机或 AVD；测试配对与隔离数据 | —（最终验收必须包含） |
| L5 升级/回滚/安装 | 0.1.3/0.1.4→新版→回滚的数据/配对/自启/接收文件保留；脚本对含 `data\transfers`、`data\security`、`Downloads\LanClip` 哨兵的处理；07 无新目录/无 8766；防火墙两端口 | 复用/扩展 `test-install-migration.ps1`、`test-build-safety.ps1`，全部隔离目录/端口/数据副本 | 不覆盖用户当前安装/数据；接收文件用哨兵与哈希核对 |

### 9.2 最低验收矩阵映射（对 `transfer-contract.md` + 06-R/06-R2/06-R3 新增行）
| 验收用例 | 模拟/自动覆盖（无需真机） | 需要真实 Windows / Android（或模拟器） |
|---|---|---|
| 双向普通文件、空文件、中文及 emoji 文件名、同名、多文件、原图 | L1 文件名/重名/空文件；L2 假手机双方向完整传输并逐文件比对源/目标 SHA-256，部分失败重试、原文件不被覆盖；批峰值预检/逐文件删暂存纯逻辑 | 真机 SAF 源/目标、原图按字节（不经压缩/裁剪）、Android 与 Windows 实际哈希、多选系统选择器 |
| >16 MiB、接近上限、超限、未知长度 | L2 生成 20–64 MiB 及近上限合成文件流式传；chunked 无长度；服务端/客户端实际字节上限；采样 Windows 进程工作集峰值，Android 记录内存曲线；记录至少两种体量的大小/耗时/峰值内存/双向哈希；**Windows 峰值≈ΣS+64 MiB（.part 同目标目录、改名不双份）**；**Android 峰值=暂存 S+最终 S 并存，顺序逐文件、每文件后删暂存；应用私有 ≥Smax+64 MiB、目标保守 ≥ΣS+Smax+64 MiB；SAF 无法读余量时 best-effort、写失败不伪成功** | Android 真实内容提供方（云端/未知长度）与大文件读写、SAF 写入耗时/可用空间；真机低空间/满盘、暂存+最终并存、UI「预计需预留空间」（A4 `预计需预留约 77 MB`/A5 `预留约 77 MB`；具体数值由 UI 文档给） |
| 未配对、旧令牌、错误设备、变更证书、撤销配对 | L2：无凭据/错误凭据/仅 v1 token 访问文件（401/404 且无任务元数据）；错 pin/替换证书（握手失败）；手机 B 列表/详情/下载/接受/取消全拒绝；撤销后旧凭据失效；8765 文件路径无信息；**file 401/403 + 剪贴板仍有效 → 仅清文件侧、剪贴板继续；v1 401 → 既有断开流程；PC 重置文件授权 vs 完整撤销（后者 v1 也失效）** | Android 文件 401 后 UI 提示/剪贴板继续同步；完整撤销后 v1 401 断开；Keystore 中 pin 实际行为；真实扫码更换证书后的 UI |
| 拒绝、取消、断网、磁盘不足、校验失败、回执丢失 | L2+L1：拒绝后无正文；取消/断流终态与临时文件清理；磁盘不足用限容目录/注入写失败（仅测试目录/测试实现）；**错哈希/截断/长度不符→完整性失败，不落成品；完整性失败、源版本失败、读取失败三者分开断言（SHA-256 不用于检测源文件内容替换、不做源指纹兜底；读取失败不复用源文件文案、不称完整性失败）**；回执丢失后重复请求不产生第二份、查询恢复 | 真实断网（飞行模式/Wi-Fi 断开）、真实满盘/权限失败、Windows 目标目录不可写/占用、Android SAF 输出流关闭失败与残留说明；完整性失败与源版本失败文案/错误码分开的 UI 核对 |
| 两台手机同时配对，电脑点名发其中一台 | L2 两个假客户端 A/B（独立凭据与游标）：B 看不到/不能接受/不能取消/不能下载 A 的任务；剪贴板历史、`seq.txt` 与文件事件互不影响（传输期间复制文字仍同步）；**Windows 可配多台手机；Android 单电脑范围由 `Prefs`/ForegroundSession 约束（切换=断开+重扫）** | 两台真实手机（或 1 真机+1 模拟器）联调：各自只收自己的邀请；角标不串；剪贴板仍双向可用；Android 切换电脑/断开清旧文件凭据与缓存 |
| 传文件时复制文字、切页、打开系统文件选择器、Windows 最小化 | Windows：L3 UIA 检查最小化到托盘/恢复、传文件时剪贴板不冻结、进度/取消可用；Android 生命周期用模拟器/真机；L1/L2 验证两循环独立、切页不重复启动（日志/测试钩子断言） | 真机打开 SAF 期间邀请保留；切后台不虚报送达；返回重试；不重复轮询；Windows 真实最小化/托盘与拖放；**Android 离线：当前进程列表标注「仅本次打开期间」、冷启动离线无历史显示「离线，连接电脑后查看」；断连/切换清 `files/media` 不影响已保存文件** |
| 新旧两端交叉、升级及回滚 | L2 旧 v1 客户端对新 Windows；新客户端旧端降级路径用旧版 exe/旧 APK 在隔离环境验证；**07 占位：无 8766/无文件路由/无文件凭据/无新数据目录，旧端/未就绪端/占位文案区分**；L5 升级/回滚副本 | 真实旧版安装/旧 APK 与新版交叉（剪贴板可用、旧端无文件 UI、新端提示升级/占位）；升级/回滚后接收文件与数据不丢；旧版无法使用文件能力 |
| **（06-R 新增）双宿主端口故障隔离** | L2/L3：先占住 8766 再启动→8765 `/api/ping`+剪贴板正常、安全宿主 Failed、`/api/info` 仍带 hint、手机显示「文件服务暂不可用」；先占住 8765→`SecureTransferHost` 仍独立启动/health/文件路由可用（legacy Failed）；停/重启一个宿主不影响另一个；两宿主独立 Kestrel 限额/日志 `host=legacy/secure`；分别改端口/恢复默认只重启对应宿主并只回滚该宿主；`/api/transfer/v1/health`（或宿主状态）独立健康验证 | 真实 Windows 端口占用（隔离端口 18765/18766）与 UIA 设置/设备页状态；不需要手机；真实防火墙两端口放行/单端口不可用提示 |
| **（06-R 新增）邀请 TTL 10 min 与离线规则** | L2：两方向邀请 `expiresAt=createdAt+10min`；PC→手机：手机离线时 PC 可创建邀请并显示等待；手机在 10 min 内上线可见/可接受；超时不可接受、可重发、可取消、不虚报送达；接受后 10 min 内未开始→过期；空闲 30 s→失败；手机→PC：PC（服务端）离线时手机不创建任务/本地队列，提示「电脑不在线」，不显示已发送/已排队；手机 B 不可见 A 邀请 | 真机/桌面 UI：Windows 离线目标可选与等待/超时/取消文案；Android PC 离线「电脑不在线」；两手机 A/B；倒计时与过期提示 |
| **（06-R 新增）Android 单电脑/离线历史/缓存清理/占位/401 UI** | JVM/L2：单电脑状态与切换清理；`file 401 + clipboard valid` 分流；缓存清理逻辑（清空历史/断开/切换/清缓存）；占位态无网络/无文件操作（07 测试）；Android 无离线历史持久化（进程重启无历史） | 真机/AVD：配对电脑 A 后断开切换电脑 B 清旧文件凭据/任务/`files/media`；冷启动离线与进程内离线标注；A2 文案；file 401 后剪贴板继续；07 占位页与设备页「文件传输未启用」；单电脑无多电脑列表 |
| **（06-R2 新增，06-R3 修正）源文件在邀请后变更/删除/替换（正式传输前预检；best-effort）** | L1/L2/L3：创建邀请记录**文件属性+身份**（解析路径/URI、大小、mtime、稳定身份；非内容哈希；不预读全文/无快照）；正式传输前逐文件 revalidate——删除、改大小、改 mtime、替换为同路径新文件（身份变化）、移动/重命名各用例 → **整批 0 字节正文、旧邀请失效且不可再接受、接收端不保存任何文件、无临时文件残留、无旧重试、提示「源文件已变更或不存在，请重新选择文件并发送新邀请」**；多文件预检任一变化整批失败（不跳过坏文件）；**不承诺识别所有内容变化**：原地覆盖且 size/mtime/身份不变可能漏检→不作为失败条件；SHA-256/长度不符按完整性失败单独断言，**不用于检测源版本/不兜底** | 真机 Windows 源文件在邀请后删除/改大小/改 mtime/替换（资源管理器/脚本）；真机 Android 发送方通过 SAF/文件提供方修改/删除/撤销 URI 授权；W6/A6 失败文案「源文件已变更或不存在，未保存」/发送端完整提示；真实哈希与临时目录核对；**不要求检测属性/身份不变的内容替换（不作验收失败）** |
| **（06-R3 新增）多文件正式传输期间后续源文件变化** | L1/L2/L3：文件 1 已完全传输并 saved；文件 2 在**读取前/读取中**被修改/替换/删除 → 文件 1 保留且已 saved、不追溯/不回滚/不重传；文件 2 失败、剩余未发送文件不发送/不落盘；结果**部分失败**（若无已保存项则失败且无文件）；**不称整批 0 字节**（该规则仅正式传输前预检）；文件 2 旧重试不可用（重新选择文件/新邀请），已保存不重传；每文件开始读取前 revalidate；已完整发送并校验/已进入保存阶段的文件不追溯；**完整性失败（长度/SHA-256 不符）与源版本失败分别断言；读取失败（读错/URI 失效/授权丢失）按读取/传输失败单独断言（不复用源文件文案、不称完整性失败）**；原地覆盖且属性/身份不变可能漏检、不承诺、不作验收失败 | 真机 Windows（多文件发送）/Android（多文件接收）：文件 1 已保存后修改/替换/删除文件 2，观察文件 1 保留、文件 2 失败、剩余未发送不落盘、无伪造已保存、旧重试不可用与文案；真机 Android 发送方（多文件，11 开放 UI；09/10 可用协议级模拟/测试钩子）同样验证；临时目录核对无文件 2/剩余文件残留 |
| **（06-R2 新增）角标只统计待确认邀请（本机作为接收方）** | L1/L2/L3：角标计数 = 本机作为接收方的 incoming pending invitations（发送方等待 W7/A7 不占）；新邀请 +1；accept/reject/cancel/expire 后立即 -1；进入 transferring/verifying/saved 后不计；失败/已接收/历史/占位不计；多邀请计数；>9 显示 9+；W7/A7 三态中不显示角标；07 占位无角标；UIA/假客户端状态断言 | 真机/桌面 UIA：Windows 侧栏「文件传输」与 Android「文件」tab 角标逐状态截图；A1/A4 有角标、A5–A8/W5–W8 无角标；处理/过期后减一；与收件箱条/最近文件不混淆 |
| **（06-R2 新增）发送等待三态：设计对照可同屏 / 运行时仅当前单态** | L1/L3/L4：状态映射单测（pending_accept→等待接受；accepted/transferring→正在发送；全部字节发完待 saved→等待对方保存）；UIA/真机逐态进入，确认运行时页面仅显示当前单态（不同时出现三卡/三状态标签），三者均无「已保存/成功」，仅 saved 回执后显示已保存；W7/A7 三态对照仅设计稿/评审 | 真机/桌面：W7/A7 设计稿三态同屏可评审；真实运行分别截取等待接受/正在发送/等待对方保存的单一状态 UI；回执丢失保持等待保存并查询原任务；「已发送」仅否定句/字节级「已传完」；PC→手机离线等待 vs 手机→电脑电脑离线不能发送（A7 不写离线等待） |
| **（06-R2 新增）Android 固定底栏、底部安全区操作栏与内容独立滚动；预计需预留空间展示** | 静态/自动化：底栏固定底部（内容滚动时位置不变、不被顶出、下方无重复空白）；A3/A4 隐藏底栏、底部固定操作栏；A4 `预计需预留约 77 MB` + 说明 `暂存与最终文件短暂并存，另含 64 MiB 余量`、A5 `预留约 77 MB`；W4 `预计需预留约 90 MB（含 64 MiB 余量）`/W5 `需预留约 90 MB`（公式以 §6.6/6.7 为准，数值由 UI 文档给） | 真机/AVD：360×640、393×852、412×915，手势导航/三键导航 WindowInsets，130% 字体；滚动长列表/收件箱到底部验证底栏固定、操作栏贴底安全区、内容不被遮挡；A4/A5、W4/W5 截图核对数值与文案 |

### 9.3 无真机时怎么测、什么必须真机/模拟器
- 无真机可完成并作为证据：全部 Windows 服务端逻辑与真实 HTTP/TLS 交互（假手机）、双宿主端口占用/独立启停/健康/回滚（本机真实 socket + 隔离端口，无需手机）、状态机/幂等/越权/隔离、**10 min TTL（创建起算）/离线邀请/手机→PC PC 离线不能发送**（假客户端 + 停/启服务端或客户端模拟）、**file 401 保留剪贴板**（假客户端）、流式大文件（合成文件）、Windows UI/托盘/剪贴板/最小化/占位页自动化、安装/回滚脚本、旧 Windows 隔离副本对模拟客户端的 v1 回归；**源版本检查（文件属性+身份，best-effort）：正式传输前预检失败 0 字节；多文件正式传输中后续文件读取前/读取中变化→已 saved 保留不追溯/不回滚/不重传、该文件与剩余未发送失败、部分失败、旧重试不可用；每文件读取前复验；重试复验；完整性失败（长度/SHA-256）与源版本失败分开断言；属性/身份不变的原地覆盖不承诺检测、不作验收失败**（JVM/Windows 单测 + 假手机模拟 + 真实 Windows 测试文件副本）、**角标仅本机作为接收方的待确认邀请（incoming pending invitations）计数与三态→运行时单态映射**（纯逻辑 + UIA）；Android 纯 Java 逻辑（文件名/状态机/TTL/限额/`PairLink` 新参数/JSON/pin 纯逻辑/**空间公式/401 分流/缓存清理/源版本检查/完整性失败分类/角标/三态映射**）用 JVM 单测。Windows 源文件变更用真实 Windows 本地文件副本即可验证，不需要手机。
- 必须真机或 Android 模拟器（AVD）：平台 TLS/证书校验实际行为、Keystore/加密存储、SAF 选择器/目录树/授权持久化/输出流关闭失败/云端文档未知长度、**低空间/满盘与暂存+最终并存峰值**、**冷启动离线与进程内离线列表**、**断开/切换电脑清旧凭据与 `files/media`**、**file 401 后剪贴板继续的 UI 流程**、分享单/多文件与图片选择、Activity 生命周期/切后台/进程重建/语言重建、真实 Wi-Fi/热点吞吐/耗电、单电脑切换 UI；**Android 源文件在邀请后变更/删除/替换（SAF/文档提供方修改、删除 → 正式传输前预检整批 0 字节；URI 授权失效/读错另按读取/传输失败；多文件正式传输中文件 1 saved 后文件 2 读取前/读取中变化→文件 1 保留、文件 2 与剩余未发送失败、部分失败、旧重试不可用；每文件读取前复验；真实内容提供方元数据行为；属性/身份不变原地覆盖不承诺检测/不作验收失败）；完整性失败与源版本失败分开；固定底栏与底部安全区操作栏（手势/三键导航/多尺寸/130% 字体/内容滚动不顶出）；运行时发送等待单态与角标仅本机作为接收方的待确认邀请（本机发送等待不占）；A4 `预计需预留约 77 MB`/A5 `预留约 77 MB` 展示**。**当前无真机，09 前需准备一台真机或可运行 AVD；仅 JVM 单测不算真机验收。**
- 必须真实 Windows 桌面：托盘图标确认与真实鼠标（Phase 05 仍有物理交互待验）、拖放、系统文件/文件夹选择器、最小化到托盘后的传输、系统通知/气泡、防火墙两端口规则、真实端口占用下的宿主健康/设置回滚；**Windows 发送方源文件在邀请后删除/改大小/改 mtime/替换（真实文件系统）→ 正式传输前预检整批 0 字节；多文件正式传输中文件 1 saved 后文件 2 读取前/读取中变化→文件 1 保留、文件 2 与剩余未发送失败、部分失败、旧重试不可用；完整性失败与源版本失败分开；属性/身份不变的原地覆盖不承诺检测/不作验收失败；W6/W7 运行时单态、角标仅本机作为接收方的待确认邀请（W7 发送等待不占）、`预计需预留约 90 MB` 等 UIA 文案**；可在隔离实例做，不碰生产实例。双宿主故障隔离主要由真实 Windows 本机 socket/端口占用验证，不需要真机。
- 无法用模拟替代的最终判据：至少一轮真实 Android+Windows 双向文件哈希校验（transfer-contract 要求），记录设备/系统/版本/真实网络类型；模拟结果单独标注"模拟"；剪贴板 HTTPS（post-12）不在本轮验收。

### 9.4 测试环境与安全
- 隔离：独立 `--data-dir`（如 `%LOCALAPPDATA%\LanClipTrayAB\phaseNN\...` 或临时目录）、空闲端口（如 18765/18766；端口占用测试用隔离端口，不用生产 8765/8766）、独立测试配对/设备名、专用测试接收目录；**不读写真实 `%LOCALAPPDATA%\LanClip\data`、已安装 0.1.3、用户真实 Downloads 与真实配对**。测试数据用合成文件；剪贴板测试前备份、结束后恢复；只清理本轮创建并核实身份的进程/目录/端口，不按进程名批量结束。**源文件变更测试只用隔离目录中的合成文件副本，绝不修改用户真实文件；记录初始大小/mtime/哈希，测试后清理副本并核对原文件未变。多文件后续变化用例先记录文件 1/2 的哈希与预期状态；原地覆盖且属性/身份不变的替换不得作为验收失败条件（只记录为已知限制）；不得以 SHA-256 不一致推断源文件内容在邀请后被替换（那是完整性失败，不是源版本变化）。**
- 脱敏：日志/报告/截图不含令牌、票据、二维码内容、完整路径、敏感文件名（报告用 fileId/哈希前缀/扩展名或合成名）、凭据；错误信息不进日志原文；不提交用户数据/证书 PFX/凭据/日志。真实设备测试前征得同意并只用测试配对。故障注入（大文件/断点/磁盘不足/证书错误/端口占用/401 模拟）只在测试环境/测试目录，不得留生产后门；如加环境变量须默认关闭、文档注明（沿用 Phase 05）。测试结束核对端口释放、进程退出、临时文件清理或明确保留路径、用户原文件哈希不变。

### 9.5 每阶段证据要求
- 每阶段单独提交：提交号、修改文件清单、命令与通过数、失败/跳过项；真实设备/模拟/单元分别标注；不能只说"编译通过"。08 记录双宿主端口占用/独立健康/重启日志；09/10 记录实际文件大小、耗时、Windows 峰值内存（采样方法）、Android 内存/存储观测、**暂存与最终并存/峰值空间实测**、源与目标 SHA-256、网络类型、设备型号/Android 版本/Windows 版本；超限/故障/401 记录实际错误码与 UI 状态。**06-R3 增补证据**：源文件版本检查用例（正式传输前预检删除/改大小/改 mtime/替换身份→整批 0 字节、无残留、旧邀请失效；多文件正式传输中文件 1 saved 后文件 2 读取前/读取中变化→文件 1 保留且已 saved、文件 2 与剩余未发送失败、部分失败、旧重试不可用、已保存不重传；每文件读取前复验；重试复验/变化拒绝；完整性失败（长度/SHA-256）与源版本失败分别记录错误码/文案、不混报；读取失败（读错/URI 失效/授权丢失）也单独记录错误码/文案，不复用源文件文案、不称完整性失败）；源/目标字节与哈希、临时目录前后对比；明确记录“属性/身份不变的原地覆盖可能漏检、不承诺、不作验收失败”；角标逐状态计数（仅本机作为接收方的待确认邀请）；发送等待运行时单态截图/录屏（W7/A7 三态仅设计对照）；Android 固定底栏/底部安全区/多尺寸/字体缩放截图与内容滚动录屏；A4/A5、W4/W5 预计需预留空间文案截图。
- 12 记录：升级前/后数据清单与哈希（历史、设备、设置、seq、接收文件哨兵）；回滚后同上、接收文件仍存在；旧功能回归（剪贴板、自启、托盘恢复、安装回滚）；最终 EXE/APK 绝对路径、版本、SHA-256 与未验证项。阶段门禁：07 无 8766 监听/无文件路由/占位态通过；08 未通过模拟安全测试前不向真实设备开放；09/10 任一验收行失败即不得进入下一阶段（除非明确记录为已知问题并获同意）；post-12 不在本轮门禁内。

### 9.6 本设计稿（Phase 06-R3）的验收
- 交付物：本文件 `docs/roadmap/06-architecture.md`（06-R3 第三轮定向复审修订，基线 `d1db9cb`；`transfer-contract.md` 仅加一句哈希范围澄清）；并行交付的 16 屏界面原型与 A–F 图标候选在 `docs/design/phase-06/`（以最新版为准；本轮不改它们）。**06-R3 仍为设计稿：未改生产代码、资源/图标/托盘实现/模块化架构，未部署、未提交/推送、未开始 07；仍待复审/用户批准 07**；评审后可再按决策结果微调本文。
- 评审通过标准：§8 六项有明确选择或"按建议"（1 双宿主/TLS、2 保存位置/预计需预留空间、3 目标选择/离线/单电脑、4 A–F 图标/F 当前推荐、5 产品名、6 限额/TTL 10 min/峰值公式）+ 第 7 项源文件变更处理按 06-R3 修正后的推荐确认；§1 现状与基线 `d1db9cb` 代码一致（本轮未改生产）；06-R/06-R2 已通过项保持不变（模块拆分、双宿主/`HostSupervisor`/故障隔离、托盘实现、07 占位与 07–12 结构、数据/端口/路径兼容、角标/三态/固定底栏/预计需预留空间/A–F 与 F 当前推荐/产品名）；06-R3 修正均已落入 §0/§2/§4/§6/§7/§8/§9：**源文件版本检查（文件属性+身份，best-effort，不保证识别全部内容变化）与传输完整性检查（SHA-256/长度，仅证明本次发送/接收/落盘字节一致，不证明源版本、不能检测内容替换）明确区分**；“整批 0 字节失败”仅适用于正式传输前整批预检；正式传输中每文件读取前再次 revalidate，后续文件变化→已 saved 保留不追溯/不回滚/不重传、该文件与剩余未发送失败、部分失败或失败且无文件（不称整批 0 字节）；重试前复验源指纹、变化后旧重试不可用；属性/身份不变的原地覆盖可能漏检、不承诺检测、不作验收失败；删除“hash 兜底/以 SHA-256 作为源版本依据”的不准确表述；更强保证（快照/预读全文 hash/文件系统 watch）留待未来版本，不在首版/本轮，不新增架构重构。评审后 07 首先实施外壳/模块抽取与占位（不启用文件能力，不是 08），08 把最终协议写入 `docs/PROTOCOL.md` 并开始安全会话/`SecureTransferHost` 实现；本文与 08 协议冲突时以 08 协议文档为准，本文相应修订并注明。
