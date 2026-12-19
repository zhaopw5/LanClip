# Phase 05-R4：Windows 可靠性修复（0.1.4 源码，未部署）

> 第四轮复审修复（`docs/LanClip-05-R4-07-Agent.md` §2）。**范围控制**：只改 Windows 安装器/回滚、便携版可写性探测与对应测试、以及两处设计勘误（单独提交）；不改已通过的托盘实现/模块化架构；不安装/替换正式程序，不改真实数据/自启/防火墙/ACL；不升正式版本、不发布安装包。本文件在 Phase 07 开发分支 `feature/phase07-app-shell` 上；05-R4 的提交先于 07 实现提交。
>
> 基线：`d1887e4`（Phase 06-R3 收尾）→ 05-R4 提交（本文件所在代码提交）→ R4-05 文档勘误提交（仅 `06-architecture.md`/`06-ui-prototypes.md`；UI verify/负向对照复跑）→ 07 实现（`docs/roadmap/07-implementation-report.md` 等）。

## 1. R4-01｜自定义安装目录的回滚命令（T17）

`scripts/install-windows.ps1`：

- 备份定位 `Get-RollbackBackup` 改用**字面量前缀** `Name.StartsWith($installLeaf + '.rollback-', OrdinalIgnoreCase)`，不再用 `-like`（`[A]` 等会被当通配符；相近目录名可能误选）。
- 成功摘要只在**实测有效**时输出可复制命令；否则输出 `Rollback: not available - <原因>` 且**不输出** `Rollback command:`：
  - 本次升级确有旧程序备份（`$oldInstallMoved` 且备份存在）；
  - `Test-ValidRollbackBackup` 检查备份目录存在、`LanClip.exe` 存在、`Read-InstalledMarker` 可解析且非 Missing、真实 `Get-RollbackBackup` 返回的路径就是该备份；
  - 首次安装、空目录接管（无伪旧版本/无备份）、旧安装无 exe（无效备份）、marker 缺失/损坏等均不提示可回滚命令并说明限制。
- 命令格式（一行、可复制、任意 cwd 可执行）：
  `Rollback command: & '<安装脚本绝对路径>' -Rollback -InstallDir '<最终安装目录绝对路径>'`
  先 `[IO.Path]::GetFullPath($PSCommandPath)`；路径用单引号字面量，内部单引号翻倍（`''`）；中文、空格、`[` `]`、`'` 均按 PowerShell 字面量规则处理。
- 保留程序/数据分离：回滚仍只移动程序文件；数据目录由旧版本 marker 决定，前后变化显式披露，不搬移/不覆盖数据（T14/T15 保持）。

**T17（`tests/windows/test-install-migration.ps1`，142 项安装套件的一部分）**：
- 在 `%LOCALAPPDATA%\LanClipTrayAB\migtest\case17` 下建立 A/B 两个独立副本，各自 V1→V2，数据目录各自独立；`LOCALAPPDATA` 隔离到 `case17\LocalAppData`，并放置默认路径诱饵 `LocalAppData\Programs\LanClip\DECOY-default-install.txt`（若命令漏 `-InstallDir` 可能触及；测试前快照、比较不变）。
- **特殊字符 + 相近名**：A = `Programs\LanClip [A] O'Brien 中文 副本`，B = `Programs\LanClip A O'Brien 中文 副本`（A 含空格、中文、单引号、方括号；B 是旧 `-like` 模式 `[A]` 会误匹配的相近名）。两边均成功 V1→V2，各 1 个备份。
- **解析后先断言再执行**：`Get-RollbackCommandFromOutput` 严格匹配 `^Rollback command: & '((?:[^'\r\n]|'')*)' -Rollback -InstallDir '((?:[^'\r\n]|'')*)'$`；断言脚本=实际安装脚本绝对路径、目标=A、仅允许的两个参数、无 `;|`/变量/Invoke-Expression 等；断言旧式缺 `-InstallDir` 输出（`Rollback program files: .\scripts\install-windows.ps1 -Rollback`）被解析器拒绝；从**另一个工作目录** `case17\Elsewhere`、隔离 `LOCALAPPDATA`、非交互 + 超时子进程执行已校验的命令文本（不使用 `Invoke-Expression`）。
- 结果：A 恢复 V1（`v1-marker.txt` 在、`v2-marker.txt` 无、marker 指向数据 A）；B 仍 V2、B 备份仍在；A/B 数据清单与 SHA-256 安装/回滚前后逐字节一致；诱饵默认安装结构不变；A 回滚后实际不带 `--data-dir` 启动使用数据 A。
- 额外：首次安装成功且无回滚命令/无伪备份；空目录首次安装成功且无回滚命令/无伪备份；旧 marker-only 目录（有有效 marker、无 exe）升级后备份无效 → 成功摘要明确 `not available` + `missing LanClip.exe`，无回滚命令且备份保留。

## 2. R4-02｜便携版可写性探测（安全探测 + 运行时验证）

`windows/Core/AppPaths.cs`：

- 提取 `ProbeWritableDirectory(string directory, out string error, WritableProbeHooks? hooks = null)`：
  - 随机文件名 `.lanclip-write-probe-<guid>-<pid>-<attempt>`；`FileMode.CreateNew`（**绝不覆盖既有文件**，包括既有 `.write-test` 哨兵）；
  - 名称冲突（`IOException` 且文件已存在）→ 不删除/不触碰既有文件，换名重试（最多 8 次）；重试耗尽明确失败；
  - 只清理**本次成功创建**的探针路径；创建失败不调用清理/不删除同名既有文件；
  - 正常/异常均释放句柄（`using`/`Dispose`），错误分类：`directory cannot be created` / `cannot create probe file` / `probe write failed` / `probe handle release failed` / `probe cleanup failed` / `could not create a unique probe file ...`；
  - `WritableProbeHooks` 仅测试注入（`FileNameFactory`/`CreateFile`/`Write`/`Delete`）。
- `DefaultDataDir`：优先级不变（显式 `--data-dir` 优先；安装版按 marker；便携版优先 `<exe>\data`，探测失败回退）。失败时记录 `PortableDataDirProbeError`（分类原因与路径）并回退到 `InstalledDataDir`（便携无 marker → `%LOCALAPPDATA%\LanClip\data`）；`Program` 在 `Logs.Init` 后以 WARN 写入 app.log（保留既有 marker 错误 WARN）。测试专用 `LANCLIP_TEST_FALLBACK_LOCALAPPDATA` 仅用于隔离回退根，不改变正常逻辑。
- 单测（`tests/windows/IntegrityRidTests`，**52/52**）：正常探测/无残留；既有 `.write-test` 哨兵内容+SHA-256 不变；名称碰撞重试成功且哨兵不动；全部碰撞失败不删既有；目录被文件占据（无法创建）；创建失败不删同名既有且不调用 delete 钩子；写入异常后清理自有探针；清理失败分类且句柄已释放（文件可删除）；成功后可重新 `CreateNew` 同路径（句柄释放）；连续 20 次；并发 16 次全部成功无残留。

**运行时 `tests/windows/test-portable-probe.ps1`（隔离，新）**：复制 05-R4 artifact 到 `%LOCALAPPDATA%\LanClipTrayAB\portableprobe\...`，**不传 `--data-dir`** 启动：
- 正常便携：预置 `data\.write-test` 哨兵；日志 `dataDir=<exe>\data`、无 probe-failed 警告；哨兵内容/哈希不变；无 `.lanclip-write-probe-*` 残留。
- 回退：在便携目录放一个名为 `data` 的普通文件（无法创建目录；不改 ACL）；设测试隔离回退根；日志出现 `portable data directory probe failed ... directory cannot be created`，`using dataDir=<隔离回退根>\LanClip\data`；阻断文件仍是文件且哈希不变；回退数据目录生效、无探针残留；真实用户数据不被触及。

## 3. R4-03｜安装成功报告的最终标记路径（T18）

- 程序移动后从**最终 `$installFull`** 重建 `$finalMarker = Join-Path $installFull 'lanclip-installed.flag'`；在 app commit 的 try 内重读 `Read-InstalledMarker`，必须 `Status=Ok` 且 `DataDir == $dataFull`；失败抛错 → 进入既有 app 回滚/隔离恢复（不报告成功）。成功前再复读一次；摘要输出最终 `Program` / `Data`（尚不存在时标 `(will be created on first launch)`）/ `Marker`，不再用暂存 `$marker` 路径。
- **T18**：自定义 `InstallDir=case18\Programs\Install 中文 [T18]`、`DataDir=case18\Local\Data 中文 [T18]`；解析最终摘要：Program/Marker 为最终绝对路径且文件存在；**成功摘要段**无 `.staging-`；Data 行含目标路径与 `will be created on first launch`（安装后数据目录尚不存在）；marker 指向隔离自定义 DataDir；实际不带 `--data-dir` 启动后日志 `dataDir=` 为该路径、目录创建、安装目录旁无 `data`、marker 仍有效、无回滚命令（首次安装）。
- 说明：`Staged app: ...` 进度行仍显示当时暂存路径（允许）；成功摘要不包含。

## 4. R4-04｜预检后目标目录并发变化（T19）

`scripts/install-windows.ps1`：

- 归属分类 `Get-InstallDirOwnership`（直接子项，含隐藏；`Preflight`/`Revalidate` 两阶段；读取失败抛错）。初始状态：`Missing` / `EmptyUnmarked` / `Marked` / `Foreign`（Foreign 拒绝）。
- **正式替换前重新核实**：`LANCLIP_TEST_RACE_INSTALL`（测试注入）后重新分类；`Missing` 必须仍 Missing、`EmptyUnmarked` 必须仍 EmptyUnmarked、`Marked` 必须仍 Marked，否则在移动前拒绝，保留原目录/外部内容。新增 `LANCLIP_TEST_FAIL_REVALIDATE_ENUM` 模拟重校验读取失败。
- **三种初始状态处理**：
  - `Missing`：不移动任何旧目录；`[IO.Directory]::Move($appStage,$installFull)` 要求目标不存在；若并发出现目录/文件 → 不覆盖、不嵌套 staging；
  - `EmptyUnmarked`：**只** `[IO.Directory]::Delete($installFull,$false)`（非递归；有内容即失败），随后 no-overwrite `Directory.Move`；**不**移入备份、不产生伪旧版本/伪回滚备份；出现新增内容时拒绝并保留外部内容；
  - `Marked`：重校验通过后用 `Directory.Move` 移到唯一备份名；若原处被外部重新占用，no-overwrite move 失败，**保留备份并在错误输出报告准确路径**，不覆盖/不删除外部目录；不回滚覆盖。
- 所有放置/隔离/恢复移动改为 `[IO.Directory]::Move`（目标存在即失败，绝不嵌套/覆盖）；`$appMoved`/`$oldInstallMoved`/`$dataMoved` 只在成功移动后置位；catch/finally 不隔离/移动/删除不属于本轮的外部目标。
- **数据提交**：记录 `$dataTargetInitiallyExisted`；原本不存在但提交前出现 → 视为外部内容，拒绝且不删除/不隔离；原本空目录 → 重新核实仍空、`Directory.Delete(false)`、`Directory.Move($dataStage,$dataFull)`（目标存在即失败）；新增 `LANCLIP_TEST_RACE_DATA_TARGET` 与 `LANCLIP_TEST_RACE_DATA_AFTER_EMPTY`（测试注入）；`$dataMoved` 仅在成功移动后置位；失败时仅隔离本轮 dataStage（`.staging-failed-*`）与已移动的本轮数据，保留外部目标并报告路径。
- 所有 T19 流程用 `Run-InstallerNonInteractive`（`-NonInteractive`、stdin 关闭、45–60s 上限）；断言非零退出、无超时、外部哨兵原位/内容不变、无嵌套、无假成功、备份/暂存可定位。

**T19 用例**（`case19`）：
- T19a：初始 Missing；预检后注入普通文件/隐藏文件/空子目录/空目标目录（`LANCLIP_TEST_RACE_INSTALL=normal|hidden|emptydir|dir`）→ 全部拒绝；外部文件/隐藏属性/空子目录/空目录保留；无 `LanClip.exe`、无 staging 嵌套、无 rollback/failed/staging 残留。
- T19b：初始空未标记目录 + 预检后新增普通文件 → 拒绝；仅 `external-sentinel.txt` 保留；无伪备份/失败残留。
- T19c：初始有效 LanClip 安装 + 预检后 marker 被移除并写外部文件（`foreign`）→ 拒绝；旧目录/旧 exe/v1 marker 保留；无 v2、无备份/失败残留。
- T19d：重校验读取失败注入 → 拒绝；旧安装保留；无备份/staging/failed。
- T19e：旧安装已移入备份后原处被外部重建 → 拒绝；外部目录仅 `external-sentinel.txt`（无 v2/无嵌套）；从输出解析到的备份路径真实存在且含旧 exe/v1 marker；无 failed/staging 残留。
- T19f：初始 Missing、app move 前原处被重建（`LANCLIP_TEST_RACE_BEFORE_APP_MOVE`）→ 拒绝；外部目录保留、无备份/嵌套。
- T19g：数据空目录已处理后目标被重建（`LANCLIP_TEST_RACE_DATA_AFTER_EMPTY`）→ 拒绝；外部数据目标仅 `external-data-sentinel.txt`（无 history/media/staging）；app 回滚（安装目录不在）；legacy 数据不变；输出/bad `Data staging copy preserved at:` 路径存在且含完整合成数据（可定位）。
- T19h：数据目标原本不存在、预检后出现外部内容（`LANCLIP_TEST_RACE_DATA_TARGET=normal`）→ 拒绝且**不删除/不隔离外部数据目录**；仅保留了外部 sentinel；app 回滚；staging 可定位。
- T19i：原本空数据目标 + 预检后新增普通文件/隐藏文件/空子目录 → 全部拒绝；外部内容保留；无 history/staging 嵌套；app 回滚；staging 可定位。

## 5. R4-05｜两处设计勘误（单独提交）

- `docs/roadmap/06-architecture.md`：Android 元数据字段名勘误为 `OpenableColumns.DISPLAY_NAME`、`OpenableColumns.SIZE`、`DocumentsContract.Document.COLUMN_LAST_MODIFIED`（按提供方能力读取、兼容缺失/空值、缺失不臆造）；源文件属性 best-effort、传输完整性不能证明源版本（R3 已定，保留）；角标验收示例统一（W1/W4/A1 为示例；A4 隐藏底部导航并固定接收/拒绝操作；真实角标仅 incoming pending；阶段 07 无真实邀请角标为零且不显示）。
- `docs/roadmap/06-ui-prototypes.md`：同步字段名与角标/A4 验收文案（不改图文原型/图标）；复跑 `docs/design/phase-06/ui/verify.py` 正常与 `--negative-control` 全通过（原 390 项检查口径保持）。
- 未重新设计图标/原型；A–F/F 推荐不变。

## 6. R4-06｜验证汇总

- 解释器：Windows PowerShell **5.1.26100**（安装/迁移/构建/托盘测试脚本，`Run-Installer`/非交互助手均用 `powershell.exe`）；PowerShell **7.6.11**（部分托盘 UIA/HWND 脚本与构建入口）；.NET SDK 10.0.404；JDK 21.0.13.1（Android，另见 07 报告）。未用 pwsh 运行安装器子进程（明确记录；如需 PS7 兼容须另跑 `pwsh -File install-windows.ps1`）。
- 结果（以实际日志为准）：`IntegrityRidTests` **52/52**；安装套件 **142 passed**（T0–T19，另有 T0 预期的 `FAIL T0 negative control` 1 行，不计入失败数）；便携探测运行时脚本 **9/9**（见执行日志）；回归 `test-build-safety.ps1`、`test-tray-hwnd.ps1`、`test-tray-registration.ps1`、`test-marker-parser.ps1` 结果见 07 实现报告（05-R4 构建上复跑）。旧版 97 项/390 项仅历史参考，不硬编码。
- 隔离验证构建（**仅测试/基线，不是部署/交付**）：见 07 报告中的 `%LOCALAPPDATA%\LanClipTrayAB\phase05r4\artifact` 与基线副本；未写 `dist/`、未安装、未替换生产 0.1.3、未动真实数据/自启/防火墙/ACL。
- 未验证/限制：真实 Explorer 重启、真实鼠标托盘（沿用之前未验证项）；T19 的并发注入由环境变量测试钩子构造（不通过改 ACL/权限/外部未知进程）；测试脚本 `test-install-migration.ps1` 使用 UTF-8 BOM 以在 PS5.1 中正确读写含中文路径的 marker/日志（此前无 BOM 的 PS5.1 ANSI 解码会误判，已修）。


## 7. Phase 07-R1 增补（2026-12-19；安装器目录归属与回滚，提交 `8a1aa95` + T22c/d 跟进）

- **归属核对升级**：`Get-InstallDirOwnership` 仅把可读且合法的 LanClip marker（format 1/2 或 Legacy）判为 `Marked`；预检记录 marker SHA-256/长度/Status/Format/DataDir，移动前重读并核对。预检后 marker 被改成另一合法 B、损坏（Malformed）或独占锁不可读 → 拒绝并保留目标全部内容（无 backup/staging/failed）；合法不变 marker 与旧 Legacy 正常升级。实测 T20a–e。
- **测试写盘注入迁移**：installer 不再写/删/创建任何目标内容作为测试钩子；并发由夹具在显式 pause 点（`before-revalidate`/`after-backup`/`after-empty-install`/`before-app-move`/`before-data-commit`/`after-data-empty-check`/`after-empty-data`/`rollback-after-current-moved`）执行。所有 race/fail 钩子（`LANCLIP_TEST_*`）仅在 `LANCLIP_TEST_FIXTURE_ROOT` 存在时生效；单独继承全部测试变量不改变/不失败普通升级（T20f）。
- **回滚**：`Invoke-Rollback` 使用 `[IO.Directory]::Move`（非覆盖）；回滚期间目标重建为目录或文件时恢复失败，保留并报告 moved-current 树、backup 树、当前 destination 类型与位置，不嵌套、不覆盖、不删除未知内容；仅当目标不存在时才尝试移回当前树，并报告成功/失败。T21a/T21b 解析并验证真实路径与树内容。
- **实际子进程版本**：installer 输出 `Runtime: PowerShell <版本> (<Edition>)`；T22a/b 实际 child Windows PowerShell 5.1.26100 与 pwsh 7 安装成功 exit 0；T22c/d 畸形 marker 失败路径两运行时均非零退出并报告错误、目标保留。**外层安装套件使用 Windows PowerShell 5.1 运行 155 passed（T0–T22 + 预期 T0 负向 1 行）**；外层 pwsh7 全量套件未完成（夹具 helper/PSModulePath 限制；已加桥接但未重跑完整），不声称外层 pwsh7 全量通过。
- **回归**：T17–T19 全部保留（T19 改为夹具驱动），T20a–f、T21a–b、T22a–d 新增；未触碰正式安装/真实数据/自启/ACL/防火墙；只改 `scripts/install-windows.ps1` 与 `tests/windows/test-install-migration.ps1`（见 R1-4 提交与 `07-r1-rework-report.md` §4）。
