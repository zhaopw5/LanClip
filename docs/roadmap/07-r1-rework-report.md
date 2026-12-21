# Phase 07-R1 返工报告（针对 `docs/LanClip-07-R1-review-plan.md`）

> 2026-12-19 · 分支 `feature/phase07-app-shell`；基线 `e12309e`；**不合并 main、不部署、不进入 08**。执行计划见 [`07-r1-rework-plan.md`](07-r1-rework-plan.md)。本报告与更新后的 [`07-regression-matrix.md`](07-regression-matrix.md)、[`07-implementation-report.md`](07-implementation-report.md)、[`HANDOFF.md`](../../HANDOFF.md) 共同作为 07-R1 复审材料。
>
> **构建源码 SHA `0f33a5a83d47cb9a16287b6f4161a89e508a8d41`**（preview.2 版本提交）。Windows ZIP 与 Android APK 均由该提交工作树构建；本报告/矩阵/截图等文档提交晚于构建，最终交付 HEAD 见交付回复与 HANDOFF（文档提交只改文档/证据，不改代码）。最终产物哈希见 §6。

> **后续追加（2026-12-21）**：用户要求“剪贴板上的图片我需要能双击打开”→ 见 [`07-r1-image-open.md`](07-r1-image-open.md)（preview.3，构建代码 `914c46b`）：双击图片卡 → Windows 默认查看器；单击/复制仍复制；缺失/外部安全拒绝；单测 63/63、最终包 `verify-image-open` 5/5；W1/W8 新截图在 `evidence/phase07-r1-image-open/`。物理鼠标双击未自动化（opt-in handler seam + 真实查看器窗口，如实记录）；本报告其余 R1 证据仍对应 preview.2 构建，未在 preview.3 重跑。

## 0. 状态总览（状态限：通过 / 失败 / 未测 / 部分通过）

| 编号 | 状态 | 一句话结论 |
|---|---|---|
| 1 剪贴板隔离 | **通过（默认测试隔离）；真实隔离运行未测** | 默认 `tests/phase07` 入口全部 SKIP/不启动程序/0 次 OS 剪贴板调用/无快照；替身与负向对照通过（runner 30/30）；真实端到端只在独立会话/VM 才允许，当前无 → **未测**；旧 0.1.4 真实基线/旧→新升级/旧×旧等均 SKIP。 |
| 2 Android 配对隔离 | **通过（JVM/假服务）；真机未测** | 修复前 JVM 复现 12 失败（旧文字/图片发到 B 等）；修复后 16 类 113 例全过；A→B 切换后 B 收到 A 旧文字/图片均 0、A 迟到回调无效、旧 pending 不自动发送、首次分享/主动向 B 新发只发一次；无设备/模拟器 → 真机 UI/弹窗/SAF/前后台/互通仍**未测**。 |
| 3 Windows 响应 | **通过（安全替身测量）；原 6890ms 未精确复现** | 安全 seam（不触 OS 剪贴板）下 100 条×3 轮：修复前 max gap 797/562/531ms（25ms 突发探针 4500ms 且 `UI timer stalled for 4500ms`）→ 修复后 500/500/500ms、0 告警、突发 500ms；100/100 有序无丢无重无回显；滚动/选中保留；未放慢输入/未改 1500ms 阈值。原始 6890ms 来自非安全 real-clipboard 运行（含 OS 写/回显成本），未声称精确复现；OS 剪贴板写/回显成本在安全模式排除、未测。 |
| 4 安装器 | **通过（PS 5.1 外层全量 + PS 5.1/7 实际子进程）** | T0–T22 共 **157 passed (T0–T22 + T22c/d)**（+ 预期 T0 负向 FAIL 1 行）；marker A→B/损坏/独占锁不可读均拒绝并保留；合法旧标记可升级；测试写盘注入全部移到夹具；回滚目标被重建（目录/文件）时拒绝嵌套/覆盖、保留并报告真实 moved/backup/destination 路径；T22a–d 实际子进程 PS 5.1 与 pwsh 7 成功/失败路径均有 runtime+exit 记录。外层 pwsh7 全量套件未完成（测试夹具在 PS7 外层的模块路径/helper 限制；已加桥接但未重跑完整；T22 已直接证明内部运行版本）。 |
| 5 导航/互通/证据 | **通过（安全 seam；最终 preview.2 冒烟 18 PASS/0 FAIL；真实 Android 互通未测）** | 修 UIA：不依赖 Button 类型；0/1/115 历史定位 3/3×3；**100 次真实页面往返 = 200/200 切换**（前 50 往返剪贴板↔文件、后 50 剪贴板↔设备；每步页面独有控件断言、始末=剪贴板、0 失败；278s）；导航中 20 条同步 seq 连续/无重/无回显；S4 断连 10/10、S5 托盘隐藏恢复 30/30、S6 启停 10/10；新×旧协议级 9/9；protocol-polls 100/100、texts 100/100、reconnect 10/10；服务/监听/消息窗独立计数并验证单端口、无 8766、无文件存储。**旧×旧/旧×新真实运行 SKIP（旧程序只能独立会话）；新×新真机未测（无设备/AVD）；旧→新真实升级本轮未复测（SKIP，历史 §8 保留为历史）。** 最终 preview.2 冒烟见 §5。 |

## 1. R1-1 系统剪贴板测试隔离（提交 `243016d`）

- **审计**：逐一追踪 `tests/phase07/**` PowerShell/Python 入口；会启动旧 0.1.4 的 `baseline-windows.ps1`（原 L333 文本快照/L345 恢复/L725 finally/R3 POST 写剪贴板）、`verify-07f-new-windows.ps1`（原 L198 快照 / L71–95 restore / L466–472 恢复 / P1a 旧程序）、`run-07f-baseline.ps1`、旧 probes → 默认 **SKIP**；会 POST `/api/clips` 触发程序回写的 `stress-protocol.py`、`interop-matrix.py`、`verify-07f` → 默认 **SKIP**；新 0.2.0 启动入口 → 默认 **SKIP**，需安全 seam；详见 `tests/phase07/README.md` R1-1 表与矩阵 §9。
- **默认安全**：14 个入口在启动/复制/建 runRoot/读 token/联网/剪贴板调用之前判定并输出 `SKIP` + `CLIPBOARD_GUARD: safeMode=True; osClipboardCalls=0; snapshots=0; deniedAttempts=0`，exit 0；不启动任何程序。runner `pwsh -NoProfile -File tests\phase07\verify-r1-1-safe-defaults.ps1`：**30/30 PASS**（runId `r1-1-safe-defaults-20261219-172555`），runner 自身 OS 调用 0。
- **删除真实快照/恢复**：文本快照、`clipboard-snapshot.b64`、`Restore-ClipboardText`、三重回退、`--no-clipboard-restore` 全部删除；`tests/phase07` 无 snapshot writer/`.b64`；证据白名单只有 entry/status/reason/guard；无 history/devices/tokens/base64/snapshot/image、无 Bearer、无原始正文。保留 657 字符事故说明（历史事实，不改写）。
- **替身/负向**：
  - PS `clipboard-safety.ps1` 唯一 raw OS 模块，默认 deny；默认 read/write/restore 全 `CLIPBOARD_GUARD_DENIED`，fake backend 调用 0、denied=3；未加 guard 的意外调用抛异常使测试 FAIL；`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` 仅授权程序安全 seam，不授权测试进程访问；isolation 需同时 `LANCLIP_CLIPBOARD_ISOLATION=independent-session` + `LANCLIP_CLIPBOARD_VM=1`，单独 seam/无 VM 仍拒。
  - Python `clipboard_gateway.py` + `test_clipboard_safety.py` **18 用例 PASS**：无文本/仅图片/文件列表/多格式/读取异常/测试中用户复制新内容→拒绝恢复且保留用户内容/恢复失败→不写/子进程退出→不写/不支持格式→不盲写/无快照→不写/仅文本未变→可恢复；evidence_view 无 raw/base64；`fixtures/negative-control/rogue-clipboard.ps1`（永不执行）被 tripwire 命中 5 个模式，证明意外 raw API 能被捕获。
- **SKIP 列表**：旧 0.1.4 全部真实运行（旧基线/旧→新升级/old-old）；独立测试会话/VM E2E（当前无）；真实剪贴板格式保留（不再承诺）；新程序真实运行在 seam 落地后由 R1-5 安全模式执行。**本报告不把 SKIP 填成通过。**

## 2. R1-2 Android 配对会话绑定（提交 `18a6f46`）

- **修复前失败证据**：将 e12309e 旧发送/pending 语义抽到 seam（未先改行为），用两个 127.0.0.1 假协议服务 + 手动 UI 队列 + 图片 prepare 门 + HTTP 响应门运行：**16 tests / 12 failed**；4 条正向旧语义即通过。失败例（原文见 `android/PHASE07-R1-2-EVIDENCE.md` §2）：text/image pending 401→重配 B 时 B 各收到 1；超时后切 B 收到 1；legacy pending 自动发送；图片处理中切 B 仍 POST 到 B；A 迟到成功/401 回调影响当前；同目标重试 clientId 变化。不是真机事故。
- **修复设计**：`PairingBinding{receiverId=规范化 host:port, sessionId='p_'+32hex}`；`Prefs.savePairing` 每次配对轮换 sessionId（同地址也轮换）、`clearPairing` 清除、旧安装懒生成稳定 session；pending 存 `origin=FIRST_SHARE|BOUND|LEGACY_UNKNOWN`、binding、attempt `IDLE|IN_FLIGHT`、clientId；**token 不在 binding/pending、无持久化副本**（仍只在 `lanclip_prefs.token`；`DeliveryCredentials` 仅任务提交时从 Prefs 读入内存、toString 掩码、不落盘/不日志）。`PairActivity.savePairing` 成功后只把 `FIRST_SHARE+IDLE` 绑定到本次配对；旧/旧绑定不重绑；旧 pending → `LEGACY_UNKNOWN` 永不自动发送。`ShareDeliveryEngine` 提交时固定 binding + 凭据快照；worker 不再读当前/B 凭据；读取前/图片读后/prepare 后/POST 前/成功/失败/401 回调均核对 active+cancelled+binding+claim；401 用 `ForegroundSession.reportUnauthorized(binding)`，不匹配即忽略；`onPairingInvalidated` 取消 engine/重置；同目标重试复用 clientId 幂等；可重试失败恢复 IDLE 同旧目标自动重试；**显式确认**（“发送到当前电脑”）才会把 stale/legacy/unfinished 发给当前，且只发一次；提示对话框（`android.share.*` 7 key，424/424 parity）；`MediaFileCache` 用代际+attempt+对象身份：旧 A 下载 clearAll 后返回不重建 A 缓存/不移除 B 同 id 回调/不污染 B 历史；clearAll 只取消自有 fetcher、只删本应用 media 目录直接普通文件；pending 图清理校验归属/路径穿越/外部/嵌套/名称。
- **测试（JVM，无设备）**：16 类 **113 例** 全过（原 12 类 66 + 新 4 类 47：`PendingShareDeliveryTest` 22、`MediaFileCacheTest` 5、`PendingSharePolicyTest` 10、`PendingSharePrefsTest` 10）；`assembleDebug` 成功；`lintDebug` 0 Error / 62 Warning（与 R1 前同数量；新增 ApplySharedPref 5 为绑定/claim 有意同步 commit）。R1 隔离 APK（preview.1/code6 中间构建）SHA `FF2A4EFF…`（非最终）；最终 preview.2/code7 APK 见 §6（`F2D3D123…`，7,280,189 B）。
- **未测/风险**：仅 JVM；实际 dialog 排版/点击、真实 SharedPreferences 文件、MediaStore Bitmap/LruCache 真实解码、真实 Fragment/Activity 重建、进程被杀、真实系统分享/相机/SAF/真实剪贴板、与 Windows 真机端到端均**未测**；幂等重试依赖服务端进程内幂等表（服务端重启后极端“已成功未确认”的显式重试可能重复）；回退旧 APK 前须清 pending（旧版不识别新绑定字段）。

## 3. R1-3 Windows 连续同步响应（提交 `4dee790`；证据 `docs/roadmap/evidence/phase07/win-r1-3/`）

- **安全测量条件**：新增 `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1`（不注册监听、不调用 `Clipboard.*`；POST/history/controller/UI 仍走；copy/send-current 变 no-op；远程 apply 仍经 UI 编排后返回成功）与 `LANCLIP_TEST_UI_TELEMETRY=1`（无正文：tick/clip_ui/history_reload/list_set/list_update/list_relayout/scroll/select/navigate/notice）。measurement harness `tests/phase07/win-ui-stress.ps1` 通过合成 `POST /api/clips` 驱动；**不读/写/恢复系统剪贴板、无快照**；seam 仅 `==1` 生效，正常环境行为不变。
- **分段计时/根因**：`ClipboardPage.OnHistoryChanged` 原来每条消息立即 `Refresh`（重取列表、重建/重排、滚回顶部）；现改为标记 dirty，由既有 500ms shell timer 合并刷新（≤2/s；`OnActivated` 仍立即；语言切换全量重建）；`ClipboardHistoryView.UpdateClips` 识别 prepend/MaxClips 截尾，复用未变卡片布局/换行/缩略图，只测量新卡；保留阅读锚点（顶部→顶部；滚动→同一 clip 同屏位置）与按 id 选中；不适用才回退 `SetClips`。**未改** HTTP 处理/顺序/去重/幂等/持久化、`HistoryStore`、1500ms 告警阈值/文本、`navigate:` 日志格式、托盘/激活；未放慢输入。
- **修复前/后可比数据**（同一 harness、70ms 调度 ≈14.3 msg/s，3 轮×100；R3 穿插切页/滚动/选择；`artifact-before` DLL `25BF8709…`，`artifact-after` DLL `F8E23D86…`）：

| 指标 | before R1 / R2 / R3-INT | after R1 / R2 / R3-INT |
|---|---|---|
| 发送时长→速率 | 7039ms→14.21/s · 7008→14.27 · 9606→10.41 | 6971→14.35 · 6948→14.39 · 9383→10.66 |
| 历史/顺序/sha256 | 100/100/100 全轮 | 100/100/100 全轮 |
| 最大 tick gap | 797 / 562 / 531 ms | **500 / 500 / 500 ms** |
| `UI timer stalled` 告警 | 0 | 0 |
| history_reload 次数 | 101 / 101 / 103 | 16 / 16 / 21 |
| list_set 全量重建 | 101 次（均 27.9ms，max 60ms） | **2 次**（均 1.5ms，max 2ms） |
| list_update 增量 | 0 | 14 / 14 / 19（均 5.5ms，max 13ms） |
| nav 次数 / max handler | 0 / — · 0 / — · 5 / 53ms | 0 / — · 0 / — · 5 / 65ms |
| scroll resets / preserved / selection lost | 0/0/0 · 0/0/0 · **3 / 0** / 0 | 0/0/0 · 0/0/0 · **0 / 17** / 0 |
| 验收 | pass / pass / **FAIL（滚动保留）** | **pass / pass / pass** |

- **25ms 突发探针（安全复现同类饥饿）**：before R1 100 条/4646ms（21.5/s），max gap **4500ms** + `[WARN] UI timer stalled for 4500ms`（17:10:53.270），101 次全量重建；after R1 100 条/2654ms（37.7/s，更快），max gap **500ms**，0 告警，7 reload + 5 增量；穿插轮 before 1157ms→after 500ms。
- **诚实限制**：原始 6890ms 来自非安全运行（真实 OS 剪贴板写+回显）——安全 pattern 下同速未精确复现（unfixed max 797ms），但 25ms 突发复现了同一类 4500ms 饥饿并在 only-UI 改动后消失；OS 剪贴板写/回显成本排除、未测；正常模式下剪贴板行为未重新跑（seam 仅测试环境生效；历史 preview.1 真实剪贴板证据保留但非本轮重测）。选中项在 MaxClips=200 被截尾时回退最新——已实现未专门测；合并刷新引入 ≤0.5s 视觉延迟（有意）；Devices 首次激活一次 295ms 调试观察未深究（final runs max 65ms）。
- **UIA 稳定**：`NavItem`/`LinkButton` 改为 owner-drawn Button 子类（修历史列表可滚动时翻成 Pane 的问题），稳定 `AutomationId`（`nav-clipboard/files/devices/settings/logs`、`link-clear-history/manage-devices/pair-devices`、`btn-send-current/...`、`page-clipboard/devices/files` 等）、本地化 Name/AccessibleName、非零 HWND；QA 选择器优先 AutomationId、不依赖 Button 类型。

## 4. R1-4 安装器目录归属与回滚（提交 `8a1aa95` + T22c/d 跟进）

- **归属 = 可验证 marker 内容**：`Get-InstallDirOwnership` 仅在 marker 为可读、合法 LanClip marker（format 1/2 或 Legacy）时 `Marked`；捕获 marker SHA-256/长度/Status/Format/DataDir（Legacy 兼容）。提交前暂停点后重读并核对：合法 marker A 被换成另一合法 B → 拒绝（内容 hash/status/format/dataDir 变化）；损坏（Malformed）→ 拒绝；独占锁不可读 → 拒绝；均保留目录/marker 字节/旧文件、无 backup/staging/failed。合法不变 marker（含 Legacy）正常升级（T20d/e）。
- **测试写盘注入全部移到夹具**：installer 不再有任何 `LANCLIP_TEST_RACE_*` 目标写入/删除；新增显式 pause 点（`before-revalidate`、`after-backup`、`after-empty-install`、`before-app-move`、`before-data-commit`、`after-data-empty-check`、`after-empty-data`、`rollback-after-current-moved`）；外部 fixture 写目标后发 go。**所有** race/fail 钩子都必须有 `LANCLIP_TEST_FIXTURE_ROOT` 才生效；T20f 单独继承全部 race+fail 环境变量但无 fixture root，正常升级成功、无外部哨兵/无篡改。
- **回滚**：`Invoke-Rollback` 全部 `[IO.Directory]::Move`（不再 Move-Item）；目的目录/文件突然出现时在 Move 前拒绝并报告；恢复失败 catch 输出 **moved current install tree、backup tree、current destination（类型：dir/file，未覆盖/嵌套/删除）** 的真实路径；仅在目标不存在时才尝试移回当前树，并报告成功/失败；不删未知内容。T21a（目录重建）与 T21b（文件重建）解析输出路径并验证真实树 v1/v2 marker + 外部 sentinel/文件原样、无嵌套。
- **T19a–i 迁移**：原有并发场景全部改为 fixture 驱动（普通/隐藏/空子目录/空目录、空目录新增、marker 移除外来、重校验读失败、备份后重建、app move 前重建、数据空目录后重建、数据目标出现、空数据目标新增 normal/hidden/emptydir），断言暂停点、非交互/无超时、外部哨兵原位、无嵌套/无假成功、备份/暂存可定位。
- **运行版本**：installer 启动打印 `Runtime: PowerShell <版本> (<Edition>)`；T22a/b 实际 child `powershell.exe` 5.1.26100 → exit 0 安装成功；实际 child `pwsh` 7 → exit 0 安装成功；T22c/d 畸形 marker 失败路径 → 两运行时均非零退出、报告 runtime+错误、目标保留（已实测 PASS）。**外层套件**用 Windows PowerShell 5.1 运行 **157 passed (T0–T22 + T22c/d)**（T0–T22 + 预期 T0 负向 FAIL 1 行）；外层 pwsh7 全量套件本轮**未完成**（夹具 helper 在 PS7 外层受 PSModulePath/进程 helper 限制；已补桥接但未重跑完整），不声称外层 pwsh7 全量通过；T22 已直接记录内部实际运行版本。
- **未测/限制**：T19/T20/T21 的并发/独占锁由隔离夹具注入（不改 ACL/不启外部恶意进程）；真实安装目录、真实自启/防火墙/ACL 未触碰；PS7 外层全量未测（如上）。

## 5. R1-5 导航、互通与证据

- **导航脚本**：`verify-r1-5-new-windows.ps1` 基于 `AutomationId` + 本地化 Name + 侧栏几何 + hwnd（RootElement 全树、不依赖 Button 类型）；每步用目标页独有可访问控件（`发送当前剪贴板` / `返回剪贴板` / `配对二维码`）断言页面变化；点击前后当前页相同不算切换；0 切换即失败。空/1/115 历史各定位 3/3×3 通过（修复前 115 条时原脚本选 Button 全超时）。
- **100 次真实页面往返 = 200 次实际切换**：前 50 往返=剪贴板↔文件传输，后 50=剪贴板↔设备；200/200、0 失败、telemetry `navigate` delta=200、始末=剪贴板、用时 278s；每 5 轮 POST 1 条（共 20 条）seq 2..21 连续、全 phone、无重、无 PC 回显；独立计数 service-listening=1、clipboard-msg-window=1、tray-msg-window=1、listener-skip=1、仅 1 监听端口、PID 22536 不变；telemetry tick gap 最大 516ms（564 样本）。
- **稳定性**：S4 断连/恢复 **10/10**；S5 托盘隐藏/显示 **30/30**（同 PID 4864、tray HWND 0x14E07F0 不变、GetRect S_OK；handles 664→784/30 轮、threads 36→32）；S6 启停 **10/10**；S7 协议矩阵：interop 新 Windows×旧 Android 协议角色 **9/9**（第 10 项剪贴板回读故意省略，因不触系统剪贴板）、protocol-polls **100/100**、texts **100/100**（seq 5..104 连续/无重/无回显，1.38s）、reconnect **10/10**；errors=0；全程 0 OS 剪贴板调用。
- **S5 handles 观察 A/B（不称泄漏）**：在 artifact-before（仅 seam+telemetry）用同脚本 tray-only 30 轮：handles 661→794（+133，~4.4/轮），与 after 664→784（+120，~4/轮）同量级 → 既有行为（每轮关闭对话框 + `ShowInTaskbar` 切换导致 HWND 重建），**不是 R1-3 引入**；未继续归因、不称泄漏。
- **四组合（安全模式下，不冒充实机）**：
  - 旧 Windows × 旧 Android：本轮 **SKIP/未测**（旧程序只能在独立会话/VM 真实运行；旧 Android 无设备仅 JVM/构建）；R1 前历史旧基线 72 PASS、旧×旧协议 10/10 仅作历史，不当作本轮真实复验。
  - 旧 Windows × 新 Android：**未测**（旧 Windows 真实运行 SKIP；新 Android 无真机/模拟器）。
  - 新 Windows × 旧 Android：**协议级 9/9**（模拟旧 Android 角色，**不是真实旧 Android 运行**）；旧→新升级本轮 **SKIP**（旧程序真实运行禁止；preview.1 时 §8 的升级证据保留为历史）。
  - 新 Windows × 新 Android：**未测**（无 Android 设备/模拟器/AVD）；新 Android 仅 JVM/假服务/构建。
- **文件功能关闭**：安全 seam 下仍单剪贴板端口、无 8766；`/api/transfer/v1/health`、`/api/files`、`POST /api/transfer/v1/sessions` 404；数据目录无 transfers/security/transfer.log/.part；Android FilesPlaceholderStateTest 4 例；无文件操作/角标。R1 改动未触碰协议/文件占位。
- **最终 preview.2 冒烟（QA，run `r1-5-final-1730`，18 PASS / 0 FAIL，424.3s）**：在最终 delivery 解压目录（EXE `7E4B0867…`/DLL `98A2F02C…`/FileVersion 0.2.0.2）上、安全 seam 模式：S1 空/1/115 各 3/3 定位；S2 **100 往返=200/200 切换**（telemetry navigate delta=200，始末=剪贴板，288s）；S3 20 条手机文本 seq 2..21 连续/无重/无回显、seam suppressed 20/20、单 service/listener/window、PID 10336 不变（tick gap 582 样本 max 516ms、history_reload 120 观察）；S4 断连 10/10；S5 托盘 30/30（HWND 0x5506B2 不变+GetRect S_OK；handles 715→817、threads 31→31，既有行为同量级）；S6 启停 10/10；S7 端口释放/无 transfers/security/.part/文件路由 404/无 8766；0 OS 剪贴板调用。**未在最终包复跑**：interop 新×旧 9/9、stress 100/100/100/10（已在同修复代码 artifact-after 通过；见 `07-regression-matrix.md` §10）；旧程序/旧→新升级 SKIP；真机未测；真实鼠标托盘/`--minimized` 未在最终包复跑（artifact-after tray suites 33/33、41/41）。证据 `.tmp/phase07/logs/run-r1-5-final-1730/`（本地）；矩阵 §11。
- **最终 preview.2 实际截图**（安全 seam + 合成数据；最终 delivery 解压副本；PrintWindow 真实窗口；无 OS 剪贴板/无快照）：`docs/roadmap/evidence/phase07-r1/windows/w1-clipboard-preview2.png`（1718×995；101,124 B；SHA-256 `1DBDF04F…`；4 条合成历史/中文/emoji/合成图/预览版 0.2.0-preview.2）与 `w8-files-preview2.png`（1718×995；71,752 B；SHA-256 `4D47262E…`；文件占位）；已由 QA 与 root 目视核对。**只重拍 W1/W8 两张最终包截图；W2/设置/日志/缩放/英文沿用 R1-0 的 21 张 preview.1 新界面真实截图（R1 未改视觉设计；W2 已脱敏）；Android 无真机无截图。** 见 `evidence/phase07-r1/README.md`、`07-visual-comparison.md`。

## 6. 最终预览产物（preview.2；同代码提交 `0f33a5a`；本地隔离交付，不提交仓库/不部署）

| 产物 | 路径 | 大小 | 版本/身份 | SHA-256 |
|---|---|---|---|---|
| **Windows ZIP** | `C:\Users\zpw\AppData\Local\LanClipTrayAB\phase07-r1\delivery\windows\LanClip-0.2.0-preview.2-win-x64.zip` | 61,868,167 B | 解压含 `LanClip-0.2.0-preview.2-win-x64\`；361 文件 | `63FC1CC1B8BCBFBC287C4D768AB36FBE31829B30703EB99FFD13DB55881BA255` |
| Windows EXE | `...\phase07-r1\delivery\windows\LanClip-0.2.0-preview.2-win-x64\LanClip.exe` | 230,400 B | FileVersion `0.2.0.2`；ProductVersion `0.2.0-preview.2+0f33a5a83d47cb9a16287b6f4161a89e508a8d41` | `7E4B0867343E354CB2911BA913D00605587A052CA7B96AD9922341A09353856B` |
| Windows DLL | 同目录 `LanClip.dll` | 507,392 B | 同源 | `98A2F02C7674CB8693F2EF1103877CC3EBCFCEB87D369236888C6E6CFAE94B7B` |
| **Android APK** | `C:\Users\zpw\AppData\Local\LanClipTrayAB\phase07-r1\delivery\android\LanClip-android-0.2.0-preview.2.apk`（= `android\build\outputs\LanClip-android.apk`） | 7,280,189 B | versionCode **7** / versionName `0.2.0-preview.2`；`com.lanclip.app`；debug 签名（同旧） | `F2D3D1235196D6B716288CC08E2D5D07A455901AF32A6A198EDF7D679DCB117C` |

- 构建：Windows `scripts\build-windows.ps1 -OutputDir ...`（self-contained win-x64；0 warnings/0 errors；361 文件）；ZIP 解压后 exe 哈希与 ZIP 内一致；Android `android\scripts\build-android.ps1`（BUILD SUCCESSFUL；JVM 16 类 113 例；APK `aapt2` 核对 versionCode 7/versionName preview.2/package；assets `zh.json` 29,746 B `2be2f471…`、`en.json` 29,800 B `069ac8bf…` 与根 locale **逐字节一致**；424/424 keys）。
- 旧 preview.1 包/旧 R1 中间包（`phase07\delivery`、`phase07-r1\android\...preview.1-r1.apk` 等）保留但不作为最终交付；最终只用上表 preview.2。**正式生产/旧 dist 未动、未安装、未部署。**
- 截图：入库存量 21 张为 preview.1 R1-0 新界面（`docs/roadmap/evidence/phase07/windows/`）；最终 preview.2 新增实际截图（若 QA 完成）在 `docs/roadmap/evidence/phase07-r1/windows/`；R1-3 仅内部刷新/UIA 行为变化，无视觉设计改版；截图对应关系与限制见 `07-visual-comparison.md`。

## 7. 限制与未测（不冒充）

- **真实系统剪贴板 E2E**：需要独立测试会话/VM 且关闭宿主/来宾共享；当前无 → 所有旧真实基线/旧→新升级/旧×旧/真实剪贴板格式保留均 SKIP，不重跑原风险脚本；不通过覆盖日常剪贴板验证。旧 657 字符事故保留说明；本轮未读/写/恢复真实剪贴板、无快照、无新事故。旧→新升级仅保留 preview.1 时真实结果（§8 历史），本轮未复验。
- **Android**：无真机/模拟器/AVD → 真实 UI/弹窗/相机/SAF/系统分享/前后台/旋转/进程被杀/真实升级/互通/截图均未测；仅 JVM 113 + 假服务 + 构建/Lint/静态。真机项须后续设备验证。
- **Windows**：真实 Explorer 重启/真实鼠标左键托盘/跨屏 DPI/系统级 100/125/150%（应用内缩放接缝）/真实系统剪贴板写回成本未测；原 6890ms 未精确复现（同类 4500ms 突发在安全模式复现并修复）；托盘 handles 增长既有行为未归因；选中项在 MaxClips 截尾未专测；外层 pwsh7 全量安装套件未完成（T22 实际子进程已证）。
- **范围**：不合并 main、不部署正式版、不安装预览、不改真实数据/自启/防火墙/ACL/证书、不进入 08；阶段 07 文件页仍占位，不启用 8766/文件凭据/任务/存储。
- 既有已知限制沿用：Android 与新 Windows 的真实互通未验证；旧 APK 降级前须清 pending；预览版本非正式发布。
