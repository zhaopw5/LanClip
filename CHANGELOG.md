# LanClip 更新记录

## 0.2.0-preview.3（剪贴板图片双击打开；开发分支，未发布/未部署）

- **Windows**：双击剪贴板历史图片卡（缩略图/标题/信息区，排除“复制”芯片）→ 用 Windows 默认图片查看器打开完整缓存原图；单击/复制芯片仍复制、不打开；文字卡/复制芯片双击不打开；图片卡信息行提示“双击打开”；Ctrl+Enter 打开选中图片；缺失/外部/非图片/启动失败安全拒绝并给出本地化错误，app 不崩；不读写系统剪贴板、不改协议/历史/排序/去重/监听/配对/文件占位。
- **测试**：`IntegrityRidTests` 63/63（+11 ImageOpenTarget 路径/类型校验）；`verify-image-open.ps1` 最终 preview.3 包 5/5（single/image/text/copy/missing；真实默认查看器窗口打开 `c_…png`；安全 seam 先确认、默认 SKIP、0 OS 剪贴板/无快照）；物理鼠标双击未自动化（宿主限制；opt-in handler seam），如实记录；最终包 W1/W8 截图 `evidence/phase07-r1-image-open/`。
- **Android**：代码/UI 未改；共享 locale +4 Windows 键（428/428）→ preview.3/versionCode 8 重打包；JVM 16 类 113 例通过；assets 与根 locale 逐字节一致；无设备真机项仍未测。
- **产物**：Windows ZIP 61,872,894 B SHA `CD1C7AC5…`（EXE `1692E0D7…`/DLL `B9FEC408…`/FileVersion 0.2.0.3）；Android APK 7,280,445 B SHA `7A021764…`（code 8）；**未部署、未合并 main、未进入 08**。详见 `docs/roadmap/07-r1-image-open.md`。

## 0.2.0-preview.2（Phase 07-R1 返工；开发分支，未发布/未部署）

- **测试隔离**：`tests/phase07` 默认入口全部 SKIP、0 次系统剪贴板读写/无快照；删除全部真实快照/恢复；新增 deny-by-default guard、内存 gateway（18 用例）、负向 fixture/tripwire、safe-defaults runner（30/30）；`protocol_polls` 命名修正；真实 E2E/旧真实运行仅独立会话或 VM（当前无 → SKIP）。旧 657 字符剪贴板事故说明保留；本轮无真实剪贴板访问/新事故。
- **Android 配对隔离**：pending 分享绑定 receiver + 每配对 session；切换/401/解除/迟到回调不把 A 旧文字/图片发给 B（B 收到 0）；旧来源不明 pending 不自动发送，须重新分享或显式确认当前目标；旧任务不重读 B 凭据、不污染 B 缓存/历史；无额外令牌副本；JVM 16 类 113 例；无设备真机 UI/弹窗/互通仍标未测；降级旧 APK 前须清 pending。
- **Windows 响应**：合并 500ms UI 刷新 + 增量列表复用（保留滚动/选中）+ 稳定 UIA AutomationId/Button 子类；安全 seam 不触 OS 剪贴板；100 条×3 轮 max gap 797/562/531→500/500/500ms，25ms 突发 4500→500ms（0 告警），100/100 有序无丢无重无回显；原 6890ms 含真实 OS 写入/回显，未声称精确复现；阈值/输入速率/持久化语义未改；托盘 handles 增长为既有行为（before/after 同量级，未归因、不称泄漏）。
- **安装器**：marker 必须可读且合法，预检记录内容/已验证信息、移动前重读核对（A→B/损坏/不可读拒绝并保留；Legacy 兼容）；所有写盘注入移至夹具、无 fixture root 时全部钩子失效；回滚非覆盖移动、失败报告 moved/backup/destination 真实位置、不删未知；T0–T22 157 passed（含 T22c/d）；T22 实际 PS5.1/pwsh7 子进程成功/失败路径记录；外层 pwsh7 全量未完成（已桥接未重跑）。
- **导航/互通/证据**：100 次真实页面往返=200/200 切换（0/1/115 历史定位 3/3）；断连 10/10、托盘 30/30、启停 10/10；新×旧协议级 9/9（模拟角色）；protocol-polls 100/100、texts 100/100、reconnect 10/10；旧真实运行/旧→新升级/真机互通未测/SKIP；最终 preview.2 ZIP/APK 同代码提交 `0f33a5a` 构建（见报告 §6）；21 张 R1-0 截图保留 + 最终 preview.2 实际截图（见 07-visual-comparison）；最终 preview.2 冒烟 18 PASS/0 FAIL（S1/S2=200 切换/断连 10/托盘 30/启停 10；interop/stress 在 artifact-after 通过、最终包未复跑；矩阵 §11）；最终包 W1/W8 实际截图 `docs/roadmap/evidence/phase07-r1/windows/`；**不部署、不合并 main、不进入 08**。

## 0.2.0-preview.1（Phase 07 预览版；开发分支 `feature/phase07-app-shell`，未发布/未部署）

- **05-R4 先提交**：见下 `0.1.4-R4`（安装/回滚、便携探测、并发保护、T17–T19、文档勘误）。
- **07-B/C Windows**：`AppHost` 组合根、`ShellForm` 单窗口 + Signal Paper 侧栏/三页/设置/日志；`HostSupervisor` + `LegacyClipboardHost` 管理唯一 v1 剪贴板 Kestrel 服务（端口 8765/现有设置，端口变更回滚）；`SharedServices`/`SettingsController`；`ClipboardController` + 独立 `ClipboardMessageWindow`（页面切换不重建监听/服务/订阅）；`TransferModule` 关闭（无 8766/文件路由/凭据/任务，仅 W8 占位）；保留 `TrayIconHost`/关闭框/`--minimized`/单实例恢复/托盘菜单；W1 真实历史/同步/复制/清空、W2 真实配对 QR/设备/解除配对、W8 占位、设置/日志（保留能力）。
- **07-D/E Android**：单 `MainActivity` shell + 固定底栏（剪贴板/文件/设备）+ `ForegroundSession` 统一前台生命周期/唯一同步；`ClipboardFragment`/`DeviceFragment`/`FilesFragment`（关闭占位，无角标/无文件操作）；`ForegroundPolicy`/`ShellNavigation`/`ClipboardHistory`/`FilesPlaceholderState` 纯逻辑单测；保留配对/分享/Provider/旧 prefs/协议/权限，无新增权限；A1/A2/A8 与设备/设置/日志/配对 Signal Paper 重绘。
- **版本与兼容**：Windows/Android 预览标识 `0.2.0-preview.1`（Android versionCode 6；Windows FileVersion 0.2.0.1）；协议仍 v1，旧配对/历史/设置/路径兼容；无文件功能；正式 0.1.3/旧 0.1.4 产物不动。
- **验证**：见 `docs/roadmap/07-implementation-report.md`、`07-regression-matrix.md`、`07-visual-comparison.md`、`evidence/phase07/`（Windows 真实截图 21 张，已脱敏；Android 无设备/模拟器无截图；不伪造）。**未部署、未合并 main、未进入 08。**
- **已知事故**：QA 一次旧基线脚本恢复剪贴板瞬态异常导致原系统剪贴板 657 字符文本丢失（未入日志/仓库；脚本已加固）；详见实现报告。

## 0.1.4-R4（Phase 05-R4：安装/回滚可靠性、便携探测、并发保护；源码未部署）

- **R4-01 回滚命令**：`Get-RollbackBackup` 用字面量前缀（修复 `[A]` 通配误选相近目录）；成功摘要仅在备份含 `LanClip.exe`、有效安装 marker 且实际回滚查找命中该备份时输出 `Rollback command: & '<脚本绝对路径>' -Rollback -InstallDir '<最终绝对路径>'`（中文/空格/单引号/方括号安全）；首次安装/空目录接管/无效备份明确不可回滚、不提示。T17（A/B 特殊相近路径、V1→V2、解析断言后另一 cwd 受控执行、A 回 V1/B 仍 V2、数据不变、诱饵默认安装不动、旧式命令被拒）。
- **R4-02 便携探测**：`AppPaths.ProbeWritableDirectory` 随机名 + `FileMode.CreateNew`；不覆盖既有 `.write-test`/不删同名既有文件/释放句柄/区分目录不可建、创建失败、写失败、句柄释放失败、清理失败；`PortableDataDirProbeError` 写 WARN。单测 52/52；隔离运行时 `test-portable-probe.ps1` 9/9（便携 data 正常分支 + 文件阻断回退分支，真实数据不动）。
- **R4-03 标记路径**：移动后从最终安装目录重建/复读校验 marker+DataDir（失败回滚）；摘要输出最终 Program/Data/Marker，数据未创建时注明首次启动创建，无失效暂存路径；T18 实际不带 `--data-dir` 启动验证。
- **R4-04 并发保护**：Missing/EmptyUnmarked/Marked 分类 + 提交前重校验；空目录仅非递归删除且不伪备份；`[IO.Directory]::Move` 不覆盖/不嵌套；数据目标同理；旧安装已备份后原处被占保留备份并报告路径；T19a–i（普通/隐藏/空子目录/空目录、空目录新增、marker 替换、重校验读失败、备份后重建、app move 前重建、数据空目录后重建、外部数据目标）全部拒绝且哨兵原位、无嵌套、无假成功、暂存可定位。
- **R4-05 文档勘误**（单独提交）：`06-architecture.md`/`06-ui-prototypes.md` 统一 Android 元数据 API（`OpenableColumns.DISPLAY_NAME`/`SIZE`、`DocumentsContract.Document.COLUMN_LAST_MODIFIED`，按提供方能力读取、缺失/空值兼容）；角标示例 W1/W4/A1、A4 固定接收/拒绝、阶段 07 角标为零且隐藏；UI verify + 负向对照复跑全绿。
- **范围**：仅 Windows 安装器/回滚、便携探测、测试与文档；未改托盘/模块架构/协议/数据路径；未升正式版本、未生成正式安装包、未部署；生产 0.1.3 未动。详见 `docs/windows-tray-phase05r4.md` 与 `docs/roadmap/07-implementation-report.md`。

## 设计评审修订（Phase 06-R3，第三轮定向；0.1.4 设计稿，未实施、未发布）

> 仅定向设计/原型/验证修订；不改已通过审查的模块化架构/双宿主/`HostSupervisor`/托盘实现；不改生产代码/资源/图标/版本；不生成/部署 EXE/APK；不新增图标候选；未开始 07。

- **总览板布局修复**：`frames.css` 第 753 行 `.b-frame-wrap>.win-frame,.b-frame-wrap>.and-frame` 的 `display:block`（覆盖了 flex 布局，导致总览板 Windows 侧栏不到底、Android 底栏/操作栏不贴底，与单屏不一致）改为 `display:flex`；三份内嵌 CSS 的 HTML（`ui-prototype.html`/`capture.html`/`overview.html`）由 `build.py` 重建并逐字内联同步；重导 **Windows 2880×4539、Android 1840×2389** 总览板；16 张单屏未改（原本正确）；逐张目检+像素核对（Windows 每格侧栏底部暗色占比 0.966–0.987；Android 最后深色行 828–829、footer 边线 772/776/777、y843–851 无文字、底边 footer 米白）。
- **verify.py 真正验证板图**：正常 **390 PASS / 0 FAIL**；新增 100 项板图检查（定位/裁切、每格 vs 单屏 1:1 块均值容差、Windows 侧栏底部/Android footer/导航行/底边像素、页脚/网格/哈希/内联 CSS 同源）。负向控制：`--negative-control` 对 `negative-control/*-display-block.png`（`d1db9cb` 缺陷板原样副本，非交付）运行同一套检查 → Windows **16/34 FAIL**、Android **40/66 FAIL**（`cell-vs-single` 等），`NEGATIVE CONTROL: PASS`。
- **源文件检测承诺修正**：区分源版本检查（属性+身份；不是内容哈希；best-effort；不能保证识别所有内容变化；原地覆盖且 size/mtime/身份不变可能漏检、不承诺/不作验收失败）与传输完整性（SHA-256/长度仅证明本次收发/落盘字节一致，不证明源版本、不能检测源内容替换、不做源指纹兜底）；保留正式传输前整批预检（整批 0 字节仅此阶段）；正式传输中每文件开始读取前再次 revalidate；后续文件变化 → 保留已 saved、停该文件与剩余未发送（不称整批 0 字节）；重试前复验；多文件后续变化进测试清单；架构/transfer-contract/UI 同步，删除旧“hash 兜底”表述。
- **范围**：A–F 保留、不新增候选、F 仍推荐但暂不替换正式图标；不升版本、不生成/部署新 EXE/APK/安装包；生产 0.1.3 未动；05-R3（`9066175`）独立提交——安装目录归属直接子项检查 + T16 空子目录/隐藏项负向测试，安装 97/97。

## 0.1.4-R3（Phase 05-R3：安装目录归属判断定向修正；源码未部署）

- **问题**：归属预检用 `Get-ChildItem -Recurse -File` 只数文件，会把仅含空子目录/隐藏目录的非 LanClip 安装目录误判为空目录并允许替换。
- **修正**：改用直接子项 `Get-ChildItem -LiteralPath $installFull -Force -ErrorAction Stop`（去 `-File`、去 `-Recurse`；含隐藏文件/隐藏目录）；无合法 marker 时只有零子项（Count=0）才允许替换；枚举失败直接拒绝（`-ErrorAction Stop` + `LANCLIP_TEST_FAIL_INSTALL_ENUM` 钩子）。
- **T16 负向测试**：T16a 仅空子目录、T16b 仅隐藏文件、T16c 仅隐藏空子目录 → 全部拒绝；递归结构快照（路径/类型/属性/SHA-256）前后一致；空/隐藏子项保留；无 `LanClip.exe`/staging/rollback/failed/backups 残留。安装套件 **97/97**（T0–T16），原有安装迁移测试回归通过。
- **范围**：只改安装器归属预检与安装测试；托盘/模块架构/应用源码未动；未升版本（仍 0.1.4）、未生成/部署新 EXE/APK/安装包；生产 0.1.3 与真实数据未动。详见 `docs/windows-tray-phase05r3.md`。

## 设计评审修订（Phase 06-R2，第二轮复审；0.1.4 设计稿，未实施、未发布）

> 仅设计文档/原型修订；不改已通过审查的模块化架构/双宿主/`HostSupervisor`/托盘实现；不改生产代码/资源/图标/版本；不生成/部署 EXE/APK；不新增图标候选；未开始 Phase 07。评审入口：`docs/roadmap/06-design-review.md`。

- **Android 固定布局**：底栏固定屏幕底部；发送/接收/拒绝操作栏固定底部安全区；中间独立滚动；短内容居中，底栏下方不再大面积留白（A3/A4 步骤页隐藏底栏、固定操作栏）。
- **统一口径**：邀请 TTL 自创建时间起算 10 分钟（不因预检/重试延长）；PC→手机离线可发并等待/手机→PC 电脑离线不能发起、无队列（A7 不写离线等待）；文件角标只统计 incoming pending invitations（W1/W4/A1=1，其余 13 屏无；历史/已接收/进行中/失败/占位不计）。
- **A4 预留空间**：目标卷 `ΣS+Smax+64 MiB` → A4 约 77 MB（6.0+4.2+67.108864=77.308864；应用私有约 71.3 MB 见文档）、A5 约 77 MB；W4 ≈90 MB、W5 ≈90 MB；verify 重算校验。
- **源文件变更规则**（架构 §6.5/§6.6、UI §8.5）：邀请时记源指纹（路径/URI、大小、mtime、稳定身份）；接受后传输前逐文件 revalidate；任一坏文件 → 整批 0 字节失败、旧邀请失效不可再接受、无旧重试、不自动新建邀请；发送端提示重新选文件并发送新邀请，接收端「源文件已变更或不存在，未保存」；传输中失败删暂存/不落盘；已完整校验/进入保存阶段不追溯；重试前复验指纹，变了旧重试不可用（推荐 A，待确认）。
- **发送等待三态**：W7/A7 三态并排仅为设计对照；真实运行时只显示当前单态；三者都不是成功，仅保存回执后显示「已保存」。
- **图标**：A–F 六套保留、不再新增候选；F「双屏一线」仍为当前推荐并用于 16 屏，暂不替换正式应用图标/资源（阶段 11 定稿）；图标文件未改；`icon-candidates-comparison-6.png` / `icon-in-context.png` 引用不变。
- **验证**：UI `verify.py` 255 PASS / 0 FAIL（R2 当时；R3 修复板布局后为 390 PASS）；icons verify 全绿；仍 16 屏；R3 修复后总览板 Windows 2880×4539、Android 1840×2389。**未升版本、未生成/部署 EXE/APK、未改生产代码/资源/数据；07 未开始。**

## 0.1.4-R2（Phase 05-R2：安装器/回滚复审修复；源码未部署）

- **空目录删除**：`Remove-Item`（无 `-Recurse` 仍可能触发子项确认）改为 `[System.IO.Directory]::Delete($dataFull, $false)`；非递归、无提示；任何内容/并发写入立即 IOException 并保留。新增 T11e 非交互（`-NonInteractive`、关闭 stdin、45 秒上限）+ 并发写入测试：不挂起、退出非 0、sentinel 保留；T11a–d 仍通过。
- **安装目录归属**：移除第 198 行 `Get-ChildItem ... -ErrorAction SilentlyContinue`，改 `-ErrorAction Stop`（读失败不再被当 0 文件）；测试钩子 `LANCLIP_TEST_FAIL_INSTALL_ENUM` + T13：非 LanClip 目录哨兵不变、无 staging/failed 产物、非交互快速拒绝。
- **回滚数据目录**：回滚前同时解析当前 marker 与备份 marker（备份/当前缺失或损坏均拒绝，不猜默认）；V1 目录 A → V2 显式 `-DataDir B` → 不传 `-DataDir` 回滚时明确披露 ACTIVE 数据目录 B→A、不移动/覆盖数据；回滚后重读恢复的 marker 并断言报告=实际启动目录（实际不带 `--data-dir` 启动用 A）；A/B 数据逐字节不变（T14）；malformed 备份 marker 移动前拒绝（T15）；同目录回滚保留 `Data directory was not changed`（T10）。
- **托盘 HWND 测试**：每次 hide/restore 单独断言窗口可见性、tray HWND 一致且存活、外部 GetRect S_OK、日志无失败/恢复；10/10 hide + 10/10 restore 全确认（33/33）；托盘实现未改。
- 验证：安装 91/91；托盘 HWND 33/33；回归单测 38/38、marker 17/17、build 23/23、托盘 41/41。**未改托盘/模块架构/应用源码/版本；未生成/部署 EXE/APK；生产 0.1.3 未动。** 详见 `docs/windows-tray-phase05r2.md`。

## 设计评审修订（Phase 06-R，0.1.4 设计稿；未实施、未发布）

> 仅设计文档/原型/图标候选；不改生产代码/资源/图标/包名/路径；未生成或部署 EXE/APK；未开始 Phase 07。评审入口：`docs/roadmap/06-design-review.md`。

- **架构**：保留模块化单体；8765 与 8766 改为**两个独立宿主**（`LegacyClipboardHost` HTTP 8765 v1 剪贴板 / `SecureTransferHost` HTTPS 8766 文件；`HostSupervisor` 分别启停/健康/重启/端口回滚；一个绑定失败不拖垮另一个）；Android 峰值磁盘 `暂存 S + 最终 S`，目标卷 `ΣS + Smax + 64 MiB` / 应用卷 `Smax + 64 MiB`，UI 显示「需预留空间」；剪贴板迁 HTTPS 列为 post-12 后续路线；TTL 两方向 10min、PC→手机离线可发等待/手机→PC 离线不可发无队列、Android 单电脑、不新增离线历史持久化、文件 401 只清文件凭据不清剪贴板、Phase 07 文件占位；五态口径与测试门更新。
- **UI（16 屏）**：原 12 屏精简（总字数 −49.3%、小字 −57.8%；16 屏合计较旧 12 屏 −31.3%）+ **W7/A7 发送等待三态**（等待接受 / 正在发送 / 等待对方保存；都不是成功）+ **W8/A8 文件未启用占位**；删除解释性侧栏/步骤卡/嵌套卡片，放大主信息与主操作；总览板更新为 8 屏/板（Windows 2880×4519、Android 1840×2371）；全部界面使用推荐图标 F，另交付 A–F `icon-in-context.png`；`verify.py` 114 PASS / 0 FAIL（纯静态）。
- **图标（A–F）**：A 双屏牵桥/B 对流结/C 三叶集保留；新增 D 搭档（极简电脑+手机）、E 切流（负空间双向箭头）、F 双屏一线（改良 A：去拱桥、加屏幕特征、朱砂横线；**新推荐**）；72 SVG/90 PNG；六套对比图 1800×2180、in-context 1800×840；verify 全绿（六套 36/36 任务栏实像素 1:1）。图标最终待用户确认，阶段 11 才改生产资源。
- **未改**：生产源码/资源/安装目录/数据路径/签名；未部署；旧 EXE/APK 仍是旧界面，不作为新界面交付物。

## 0.1.4-R（Phase 05-R：复审修复，源码未部署、未发布）

- **P1-01 托盘 HWND**：复现 MainForm 句柄因 `ShowInTaskbar` 每次隐藏/恢复重建（10/10 次；旧句柄 `IsWindow=False`，`GetRect` 仍可能 S_OK 的陈旧注册）。`TrayIconHost` 改用独立隐藏顶层消息窗口 `TrayMessageWindow`（`WS_EX_TOOLWINDOW`，无任务栏/Alt+Tab），图标/回调/TaskbarCreated 全部绑定稳定 HWND；`MainForm` 不再以自身句柄处理托盘回调。10 次隐藏/恢复、`--minimized` 启动恢复、隐藏 TaskbarCreated 中托盘 HWND 不变且外部 `GetRect=S_OK`；隐藏后用真实托盘图标 UIA 激活恢复窗口、真实鼠标右键菜单退出；真实 Explorer 重启仍未验证。
- **P1-02 空目录删除**：安装器预检与提交阶段均用 `-ErrorAction Stop` 枚举所有条目；只有真正空目录才用**非递归** `Remove-Item`；空子目录、读失败、并发写入均拒绝/保留现场并走隔离回滚。新增测试注入 `LANCLIP_TEST_FAIL_DATA_ENUM`、`LANCLIP_TEST_RACE_DATA_WRITE`（T11a–d）。
- **P2-01 回滚路径**：新增 `scripts/installed-marker.ps1`（PS5.1/PS7 兼容）；`-Rollback` 先解析 marker，无 `-DataDir` 时报告真实启动数据目录与来源；malformed/读失败/相对/缺 data-dir/冲突等不再静默回退；`AppPaths` 对齐解析并记录 `InstalledDataDirError`，`Program.Main` 写 WARN 到 app.log。PS5.1/7 parser 17/17 一致；T10 升级/回滚不传 DataDir 的实际启动验证；T12 malformed marker 不动文件。
- 验证：构建 0 warnings；单测 38/38；marker 17/17；build 23/23；安装 74/74；托盘 HWND 11/11；托盘 41/41。**无版本号变化（仍 0.1.4）、无新 EXE/APK、未安装/未部署；生产仍 0.1.3，真实数据未动。** 详见 `docs/windows-tray-phase05r.md`。

## 0.1.4（Phase 05：复审发现的回滚安全、路径一致、托盘真实确认与测试修复）

> **待发布/未部署**：本轮只构建隔离验证产物与 Android APK；正式安装版/真实数据仍为 0.1.3，未读写、未替换。详见 `docs/windows-tray-phase05.md`。

### 修复

- **P1-01 build 回滚**：`build-windows.ps1` 在数据移回旧备份失败时不再递归删除仍含 `data` 的新树；改为改名为 `*.rollback-preserved-*`（改名失败则原地保留）、恢复旧程序，并输出 `USER DATA LOCATION` / `RECOVERY`。故障注入 B5 验证 `history.json` 与 `media` 哨兵未删。
- **P1-02 OutputDir 归属**：非空 `-OutputDir` 只有确认属 LanClip 构建（`LanClip.exe`+`LanClip.dll`+`deps/runtimeconfig`+README/CHANGELOG/allow-firewall 之一）才替换；无关目录/假 exe 目录在构建前拒绝，哨兵文件不动（B1/B2）。
- **P2-01 自定义 DataDir 一致**：`lanclip-installed.flag` format=2 写 `data-dir=<绝对路径>`；`AppPaths.ResolveInstalledDataDir` 读取（旧/无效/相对路径回退 `%LOCALAPPDATA%\LanClip\data`）；双击、快捷方式、自启、`-Rollback` 报告都一致；显式 `--data-dir` 最高优先。
- **P2-02 托盘真实注册确认**：新增原生 `TrayIconHost`（不再用 WinForms `NotifyIcon`）；`Shell_NotifyIconW(NIM_ADD)` + `Shell_NotifyIconGetRect`（S_OK + rect）确认注册。仅 `Confirmed` 才允许隐藏到托盘/关闭框托盘选项/`--minimized` 隐藏；失败或未确认时关闭框无托盘选项、`--minimized` 保留任务栏按钮、`HideToTray` 拒绝隐藏；TaskbarCreated 重建失败/未确认且窗口隐藏时自动恢复主窗口并提示。原生气球、左键恢复、右键菜单（打开/同步/日志/退出）实现。
- **P3-01 测试断言**：修复 `test-install-migration.ps1` 断言整体括号，检查全部复合 `Assert`；新增 T0 负向控制（故意哈希篡改被检出、故意 false 断言计入失败）；新增 T9 安装器数据保留注入、B5 build 注入。
- **附加审计**：安装器回滚不再递归删除用户数据/安装树，改为隔离保留（`data.failed-*`、`LanClip.failed-install-*`、staging 保留并报告）；新增自定义目录父子重叠拒绝（SourceDir/InstallDir/DataDir/LegacyDataDir/BackupRoot；允许便携 `SourceDir\data`），T7a–e 覆盖；用户级记忆 §8 回读确认。

### 验证（隔离目录/模拟数据/空闲端口）

- RID + marker 单测 **27/27**；build 安全 **23/23**（B0–B5）；安装/迁移/路径/回滚 **50/50**（T0–T9，另有 1 条预期 FAIL 负向控制）；原生托盘注册/恢复 **40/40**（T1–T6，含 TaskbarCreated 失败/未确认/成功、初始失败、`--minimized` 两种、左键恢复与右键菜单退出）。
- Windows 0.1.4（0.1.4.0）隔离产物：`%LOCALAPPDATA%\LanClipTrayAB\phase05\artifact\LanClip.exe`，SHA-256 `A0EE0F741464B3D066A77EEE78BC817B8E191B6589B0604D28F1061AE2408D6E`（未安装）。
- Android 0.1.4 / versionCode 5：38/38 JVM；APK **7,217,628 B**，SHA-256 `2FA693C8B03E2E065AE0487C190D1FFB2471532B571530C9A51F975581F4FCAC`，assets 286 key；位于 `android\build\outputs\LanClip-android.apk`，未复制到 `dist`。
- **待验证**：真实鼠标点击托盘/右键菜单（UIA 确认图标；回调与菜单通过 PostMessage+UIA 验证）、真实 Explorer 重启（只模拟 TaskbarCreated）、Android 真机、0.1.4 部署/安装版。

## 0.1.3（Windows 托盘根因修复：Low 标签继承，不是管理员问题）

### 根因（推翻 0.1.2 的错误解释）

- **Windows 完整性 RID：4096 = Low，8192 = Medium，12288 = High**。0.1.2 交接把 4096/8192 各高估一档，错误推出「Explorer 是管理员、必须提权」；已撤回。
- `C:\Users\zpw\Desktop\myApps` 显式 Low 标签；`lanclip`、`dist`、`LanClip.exe` 继承 Low → 启动的进程是 Low (4096)。任务栏 Explorer (10636) 是 Medium (8192)。Low 进程 `Shell_NotifyIcon(NIM_ADD)` 被拒绝；`standUp` 有托盘是因为它在 Medium 目录、进程 Medium。
- A/B（同一构建/同 SHA-256）：A 放回 Low 树 → 无托盘；B 放 `%LOCALAPPDATA%` 无标签目录 → 进程 Medium、UIA 溢出区出现 `LanClip · 局域网剪贴板`，关闭→最小化到托盘→再次启动恢复→退出通过。证据见 `docs/windows-tray-ab-results.md`。

### 修复与交付

- **不再用管理员/UAC**：删除 `0.1.2` 的启动提权提示、关闭框管理员入口、设置页提权按钮/UAC 文案；`Program.TryRelaunchElevated` / `RestartElevatedRequested` 移除。默认普通权限运行。
- **安装位置**：`%LOCALAPPDATA%\Programs\LanClip\LanClip.exe`（无 Low 标签 → Medium）；数据 `%LOCALAPPDATA%\LanClip\data`。安装器写入 `lanclip-installed.flag`，`AppPaths` 对安装版默认使用 LocalAppData 数据；便携版仍用 exe 旁 `data`；显式 `--data-dir` 最高优先。安装器/构建脚本不修改 ACL、myApps、自启动。
- **本机已执行安装与迁移**：安装 0.1.3.0（362 文件，exe SHA-256 `6B9D2073…2FC20226`，无 Mandatory Label）；数据 20 条历史/`nextSeq=21`/4 媒体/2 设备/seq 21；迁移前备份 `backups\data-20261217-215745-c6c185` 与旧数据逐文件一致；旧 `dist\...\data` 原样保留；0.1.2 便携程序归档 `backups\portable-app-0.1.2-20261217-215531`。
- **脚本**：`scripts\build-windows.ps1` 先 publish 到 staging，成功后才替换 dist（保留 `data`；拒绝覆盖已安装目录）；`scripts\install-windows.ps1`（staging+校验、拒绝非空目标、`-MigrateData`、`-Rollback`、不删旧数据）；`deploy.ps1` 只发布产物并指向安装器。
- **诊断/界面**：`TraySupport.Query()` 返回 self/taskbar 原始 RID、taskbar PID、查询状态（失败/缺失保留未知，不当作同级）；`IntegrityRid` 按区间解码；日志区分 `NotifyIcon object created` / `systemRegistration=unconfirmed` / `userVisibility=unverified`，不再写「registered」；启动/重建记录 `tray integrity ...`。X 关闭框：最小化到任务栏（默认）/ 最小化到托盘（仅 `PermissionSufficient`）/ 退出/取消；权限不足或未知时只有最小化到任务栏/退出/取消。`--minimized` 保留任务栏按钮，不再静默隐藏到未确认的托盘。
- **版本**：Windows 0.1.3（0.1.3.0）；Android 0.1.3 / versionCode 4（locale 285 key，删除管理员文案后重建）；协议 v1。

### 验证

- `tests/windows/IntegrityRidTests` **22/22**（4096 Low、8192 Medium、8448 按区间 Medium、12288 High、查询失败、相等）。
- `tests/windows/test-install-migration.ps1` **26/26**（T1 干净安装+迁移+校验；T2 重复迁移拒绝；T3 非空目标不覆盖；T4 文件占用失败；T5 写入失败路径；T6 程序回滚）。
- 安装版 0.1.3：无 UAC/无启动弹窗；进程 8192 Medium；`/api/ping`=0.1.3；UIA 溢出区确认托盘图标；模拟 `TaskbarCreated` 重建；关 X → 最小化到托盘 → 再次启动恢复 → 退出；端口 8765 释放。
- Android `assembleDebug + testDebugUnitTest` 38/38；APK **7,217,544 B**，SHA-256 `A2D4F5919D3EF65AB7F5CA0F0C295BB28752A79AF54319A5D78891C19F066FA0`；assets 各 285 key，与根 `locale/` 逐字节一致。
- **待验证**：托盘图标右键菜单像素/点击（UIA 已确认图标）；真实 Explorer 重启（仅模拟）；Android 扫码竖屏/红线与语言选择器真机；自启；安装版 `--minimized`。详见 `docs/windows-tray-resolution.md`。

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
