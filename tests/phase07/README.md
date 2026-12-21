# tests/phase07 — 07-A 基线与 07-F 验证脚本（qa-reviewer）

> 仅验证脚本/证据；不改应用源码、不 commit。写入范围：`tests/phase07/**`、`docs/roadmap/07-regression-matrix.md`、`docs/roadmap/07-visual-comparison.md`、`.tmp/phase07/**`。
> 回归矩阵与 07-F 计划：`docs/roadmap/07-regression-matrix.md`；视觉对照框架：`docs/roadmap/07-visual-comparison.md`。

> **⚠ R1-1（2026-12-19 16:50）起默认安全模式，覆盖下文旧说明：** 本目录所有会启动旧/新 LanClip 程序或 POST `/api/clips` 的入口，**默认调用在启动/联网/读任何文件之前即打印 `SKIP ...` + `CLIPBOARD_GUARD: ... osClipboardCalls=0; snapshots=0` 并以 0 退出**；绝不读/写/恢复日常桌面系统剪贴板，不生成任何文本/base64 快照。下文“会短暂改写并恢复剪贴板文本”的运行方式已废弃；旧/新真实程序运行只允许在独立测试会话/VM（`LANCLIP_CLIPBOARD_ISOLATION=independent-session` + `LANCLIP_CLIPBOARD_VM=1`），当前环境不可用 → SKIP。默认模式验证：`pwsh -NoProfile -File tests\phase07\verify-r1-1-safe-defaults.ps1`（**30/30**；系统剪贴板访问 0、快照 0、无 LanClip 启动）。详见文末「R1-1 剪贴板测试隔离」。

## 文件

| 文件 | 用途 | 状态 |
|---|---|---|
| `baseline-windows.ps1` | 旧 0.1.4 隔离基线：旧界面/版本、配对、中文+emoji、图片、history、同步当前剪贴板、清空历史、设置读写、语言切换、重复启动、关闭框→托盘→恢复、`--minimized`、退出；72 项断言 | 已通过（runId `baseline-windows-20261219-153353`；证据 `.tmp/phase07/baseline/logs/`） |
| `uia-invoke.ps1` | 子进程异步 UIA Invoke（清空历史 Hyperlink 等会打开模态框的控件；父脚本用 Win32 驱动对话框） | 已用 |
| `interop-matrix.py` | 07-F 协议级 Android 角色矩阵：pair/token、ping/protocol、info（记录是否带 capabilities/securePort）、中文+emoji 文本、幂等、图片/media、长轮询唤醒、2.6s 无回显、history 升序 | 已写好；old-old 已跑；其余三组合待新构建/新 APK |
| `stress-protocol.py` | 07-F 协议级压力：页面往返（默认 100）、连续文字（默认 100，seq 连续/无丢/无重/无回显）、断连重连（默认 10，关闭在途长轮询后验证健康）；采样 Windows 进程 WorkingSet/Private/Threads/Handles；剪贴板文本快照+恢复 | 已写好；old-baseline 已跑（见 `logs/run-07f-old-baseline-*`） |
| `run-07f-baseline.ps1` | 启动旧基线（seed 合成 devices/token，hash only；`--minimized`）+ 调上面两个脚本 + 只杀自建 PID + 清理自建 runRoot | 已跑（old/old 协议级） |
| `probe-uia.ps1` `probe-dialog.ps1` `probe-link.ps1` `probe-link2.ps1` `probe-settings.ps1` | 一次性探针（旧 UIA 树、Win32 子控件、清空历史真实确认框、设置 ValuePattern 编辑）；保留作证据/排障参考，不是回归套件 | 一次性 |

## 运行（隔离规则）

- 只使用本轮自建 runRoot：`%LOCALAPPDATA%\LanClipTrayAB\phase07\qa-<runId>`；已存在则拒绝，不清理未知目录；只结束自建且 `ExecutablePath` 精确匹配隔离副本的 PID；不按名杀进程；不碰正式安装/真实数据/Run 键/防火墙/ACL；不重启 Explorer。
- **剪贴板（R1-1 起）**：默认模式**不访问系统剪贴板、不快照、不恢复**（旧文本快照/base64 快照逻辑全部移除）。所有 OS 剪贴板访问集中在 `clipboard-safety.ps1` / `clipboard_gateway.py`，默认 `CLIPBOARD_GUARD_DENIED`；只有独立测试会话/VM 双环境变量 attestation 才允许，新程序的安全接缝（`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1`）由 win-dev 实现后再接入（当前未就绪 → SKIP）。事故记录仍保留在 `.tmp/phase07/baseline/clipboard-incident.md`。
- `pwsh` 7 用于 UIA；`powershell.exe` 5.1 仅作独立会话模式下的辅助子进程（默认模式不会启动）。

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip
# R1-1 默认安全模式验收入口（不启动程序、不访问/快照剪贴板；29 项断言）：
pwsh -NoProfile -File .\tests\phase07\verify-r1-1-safe-defaults.ps1
# 以下默认调用现在都是 SKIP（安全、无副作用）——不要期待旧行为：
pwsh -NoProfile -File .\tests\phase07\baseline-windows.ps1
pwsh -NoProfile -File .\tests\phase07\verify-07f-new-windows.ps1
pwsh -NoProfile -File .\tests\phase07\run-07f-baseline.ps1
python .\tests\phase07\stress-protocol.py --base-url http://127.0.0.1:PORT --token-file .tmp\phase07\run\token.txt --out .tmp\phase07\logs\stress-new.json
python .\tests\phase07\interop-matrix.py --label new-old --windows new --android-role old --base-url http://127.0.0.1:PORT --token-file .tmp\phase07\run\token.txt --out .tmp\phase07\logs\interop-new-old.json
# 真实运行仅限独立测试会话/VM（当前不可用，勿在日常桌面设置这些变量）：
#   $env:LANCLIP_CLIPBOARD_ISOLATION='independent-session'; $env:LANCLIP_CLIPBOARD_VM='1'
#   新程序安全接缝需 win-dev 落地（LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1），当前尚未集成/验证 → 仍 SKIP。
```

## 07-F 待新构建时怎么做（当前不可做项）

1. root/win-dev 提供**新 Windows 隔离构建**（路径、SHA-256、版本、源码 SHA、构建命令）与新参数行为；优先从交付 ZIP 解压到新隔离目录再启动（07-G）。用独立 runRoot、空闲端口、`--data-dir`；如用 `--port` 记住它只是临时覆盖（保存设置才落盘）。
2. 新构建下要新写的 UI 侧脚本（本轮框架未实现，等新界面/可访问名称确定）：
   - 托盘隐藏/恢复 30 轮 + `--minimized` + TaskbarCreated（可参照 `tests/windows/test-tray-hwnd.ps1` 的判定，但**不要**用其固定 `trayhwnd` 清理目录；复制改造到 `tests/phase07/`，使用 `qa-<runId>`）；
   - 启动/退出 10 轮（复用 `baseline-windows.ps1` R1/R10 断言与清理逻辑）；
   - 页面往返 100 次期间持续同步：需要新 UI 的可访问控件/自动化名；同时观察服务/监听/订阅数量与 seq 无重复；
   - 文件页关闭核对：切页前后监听集合、无 8766/`transfers`/`security`/文件凭据、`/api/info` 无 `capabilities`/`securePort`；
   - 设置改端口/回滚、敏感剪贴板标记、安全回归（`tests/e2e_smoke.py`、`tests/qa_protocol.py` 对隔离新实例复跑，均在 `tests/` 既有脚本，勿改原文件；如需适配放 `tests/phase07/`）。
3. 新 APK + 无设备：只能 `aapt2`/`apksigner`/assets 对比/JVM 单测/源码走查 + 协议级模拟客户端；**真机 UI/导航/前后台/旋转/分享/粘贴保持“未验证（无设备/模拟器）”**。若获得可用模拟器/设备，先告知 root 再按 `docs/roadmap/07-regression-matrix.md` §5 执行（不覆盖用户主力手机）。
4. 每个组合写独立结果：`--label`=old-old / new-old / old-new / new-new；`windows` 与 `android-role` 分开记录；`interop-matrix.py` 只证明协议行为，不能写成真实 Android 客户端结论。
5. 结果/日志放 `.tmp/phase07/logs/`（不提交）；脱敏后摘录入 `docs/roadmap/07-regression-matrix.md` §5；任何失败先定位再修，不把未测写成通过。

---

## 07-F 新 Windows 0.2.0-preview.1 实测（2026-12-19 16:13–16:25；qa-reviewer）

新增脚本：

| 文件 | 用途 | 状态 |
|---|---|---|
| `verify-07f-new-windows.ps1` | 新构建独立验证：P0 哈希/版本；P1 旧 0.1.4 配对+1 条历史 → 新 0.2.0 同 dataDir 升级（旧 token 免重扫/旧历史读回/旧数据布局/新 Signal Paper 侧栏/单端口）；P2 interop `new-old`；P3 stress（pages/texts/reconnect，采样内存/线程）；P4 端口/文件/文件功能关闭/单服务；P5 导航 N 次+持续同步；P6 关闭框→托盘→恢复+启停循环；P7 退出/清单/恢复剪贴板 | P0–P4 通过（40 PASS；P1.14 断言因 UIA 角色失败）；**P5 未完成**（见下）；P6/P7 未跑（为释放 root T6 的托盘冲突而中断） |
| `probe-new-ui.ps1` | fresh 数据新 UI UIA 树（发现侧栏为 Button / Hyperlink，`navigate:` 可触发） | 已用 |
| `probe-new-devices.ps1` | 新 UI 设备页 UIA（二维码/换一个/复制地址/ComboBox；配对码不暴露）+ 新关闭框（`关闭 LanClip`，按钮 `最小化到任务栏/最小化到托盘/退出程序/取消`） | 已用 |
| `probe-new-nav.ps1` | 115 clip 副本上测 UIA（侧栏五项变 Pane，14 元素，按 Button 找不到） | 已用 |

### 本次结果与证据

- 证据目录：`.tmp\phase07\logs\run-07f-new-20261219-161334\`：`transcript.log`（40 PASS / 1 FAIL（P1.14 UIA 角色）/ 无 FATAL）、`interop-new-old.json/.log`、`stress-new.json/.log`、`uia-snapshots.txt`、`applogs-final/`（抢救的 app.log/clipboard.log/server.log）、`history.json`（115 条）、`settings.json`、`diagnosis.md`；探针日志 `.tmp\phase07\logs\probe-new-ui.log`、`probe-new-devices.log`、`probe-new-nav*.log`。
- 通过：新 exe/dll 哈希/版本；旧→新升级（旧 token 200 同 deviceId/name、旧 text/sha 读回、devices tokenHash 与 seq.txt 保留、`/api/info` 无 capabilities/securePort、`/api/pair` 错码 400 invalid_code）；旧 token 升级后免重扫；`interop-matrix new-old` **10/10**；stress **pages 100/100（2.35s）、texts 100/100（seq 6..105 连续/读回100/有序/无重/无回显，6.78s）、reconnect 10/10（6.27s）**；内存 WS 112.9→126.7MB、线程 35→36（单次观察）；仅 1 个剪贴板端口/无 8766；3 条文件/传输路由 404；数据目录无 transfers/security/.part；新进程日志 1 service/1 listener/1 clipboard window/1 tray window；启动托盘 GetRect=S_OK、Medium。
- **P1.14 FAIL / P5 未完成**：同一最终 artifact 在 **fresh data（0 clip）** 下侧栏是 `[Button]`、PostClick 能导航（app.log `navigate: page=devices; ... services untouched`）；在**带旧数据（1 clip）** 的 P1 快照与 **115 clip 副本** 下侧栏同名项变成 **`[Pane]`**（仍有 hwnd），UIA 树 14 元素。`Click-UiaButton` 只找 Button → 100 次切换全部超时约 9 分钟，`navigate:` 0 条（未发生导航）；期间 10 条 `QA-07F-NAV-*`（seq 107..115）各处理一次。**不等于导航坏了**；需按名+任意类型+hwnd 重写点击或由 win-dev 确认 UIA 角色差异（fresh vs 带历史）。
- **新观察（待 win-dev 判断）**：`applogs-final\app.log` 16:14:04.883 `[WARN] UI timer stalled for 6890ms`，发生在 100 条连续手机文字（6.78 s，写剪贴板）窗口内（仅 1 次）。
- **`seq 106 source=pc`** 是 interop 结束时脚本恢复剪贴板（旧 23 字符文本）被新构建当作 PC 复制捕获，不是手机回环；旧 0.1.4 同语义。判回环时须排除测试脚本自身的外部恢复写。
- **未独立执行 P6**：关闭框→最小化托盘→恢复、10 次退出/重启、`--minimized` 复测——为配合 root 重跑 `test-tray-registration` T6，在 16:24 只停自建 PID 3112 并结束脚本（避免再占托盘图标）；替代：`probe-new-devices.log` 的新关闭框可访问、P1.16 托盘确认、win-dev 最终 artifact 的 33/33 与 41/41。建议后续用 fresh 数据补跑 `verify-07f-new-windows.ps1` 的 P6（脚本需把 `Click-UiaButton` 改为按名+任意类型+ hwnd）。
- 剪贴板：本轮开始快照 58 字符；中断后由 runRoot `clipboard-snapshot.b64` 手工恢复，回读 `equal=True`（无丢失）；快照/ runRoot 已清理，证据保留。运行大规模连续文字后，外部剪贴板恢复应放在实例退出后，避免额外 source=pc clip。
- Android 新 APK：`505E237A839E4CFCC9053EFE17F49F31993184F9B2B96230BA9443C5D71546D7`（8,603,620 B，code 6/0.2.0-preview.1，debug 签名同旧）静态复核通过；JVM 结果 **12 类 66 例全过**；`assets/zh.json` 与根一致，**`assets/en.json` 与根 locale 不一致（keys 417/417 相同，8 个 `windows.shell.devices.*` 英文值不同；根 en 15:51:54 晚于 APK 15:35:10）**——属 Windows 专用文案，Android 功能无影响，但需重建 APK 对齐或注明（P3）。
- 完整细节/待补见 `docs\roadmap\07-regression-matrix.md` §8 与 `diagnosis.md`。

---

## R1-1 剪贴板测试隔离（2026-12-19 16:50，qa-reviewer；P1 先行项）

> 依据：`docs/LanClip-07-R1-review-plan.md` §1、`docs/roadmap/07-r1-rework-plan.md` R1-1。**默认模式不访问日常桌面系统剪贴板；不快照；不恢复；不启动旧程序。**
> 验证入口：`pwsh -NoProfile -File tests\phase07\verify-r1-1-safe-defaults.ps1` → runId `r1-1-safe-defaults-20261219-170017`，**30 PASS / 0 FAIL**（`pass=29 failed=0`，guard line `safeMode=True; osClipboardCalls=0; ... snapshots=0; deniedAttempts=3`；runner 自身 osCalls=0）。证据 `.tmp\phase07\logs\r1-1-safe-defaults-20261219-170017\`（transcript.log / result.json / python-clipboard-selftest.log / skip-stress.json / skip-interop.json；均白名单内）。

### 审计清单（修复前 → 修复后默认行为；行号为修复前 e12309e 工作副本位置）

| 入口 | 启动 | 修复前的系统剪贴板路径 | 修复后默认模式 |
|---|---|---|---|
| `baseline-windows.ps1` | 旧 0.1.4 | L333–343 文本快照→`clipboard-snapshot.b64`；L76–93 `Get/Set-ClipboardText`/图片 STA 子进程；L345–356 三重回退恢复；L725–738 finally 恢复；R3 POST `/api/clips` 使旧服务写剪贴板 | **SKIP（启动/复制/建 runRoot 之前）**；快照/恢复/直接 clipboard 函数全部删除，改走 guard 包装（仅独立会话可达）；无哨兵写入默认路径 |
| `verify-07f-new-windows.ps1` | 旧 0.1.4 + 新 0.2.0 | L198–203 文本快照；L71–95 直接 clipboard helper + Restore（L87–95）；L466–472 finally 恢复；P1a 启动旧程序/旧 POST；P2/P3 调 interop/stress 写剪贴板；interop `--check-clipboard` 读剪贴板 | **SKIP（任何启动/复制前）**；删除快照/恢复/直接 helper；P3 改名 `--protocol-polls`/`protocol_poll`；旧 0.1.4 步骤（P1a）**只能独立会话** |
| `run-07f-baseline.ps1` | 旧 0.1.4 | 启动旧程序 + interop/stress POST `/api/clips`（旧服务写剪贴板） | **SKIP**；`--pages`→`--protocol-polls` |
| `stress-protocol.py` | 不启动（对运行中实例） | `clipboard_get_text`/`set_clipboard_text` 快照/恢复；POST `/api/clips` 触发服务端写剪贴板；`--pages` 命名误导 | **SKIP（不发请求不读 token）**；删除快照/恢复与 `--no-clipboard-restore`；`pages`→**`protocol_polls`/`--protocol-polls`**（`--pages` 仅保留废弃别名并提示“HTTP 轮询、非页面导航”）；POST 仅独立会话可达 |
| `interop-matrix.py` | 不启动 | `clipboard_get_text`/`set_clipboard_text` 快照/恢复；`--check-clipboard` 读系统剪贴板；POST `/api/clips` 触发回写 | **SKIP（不读码/token/不发请求）**；删除快照/恢复；`--check-clipboard` 仅独立会话；`--android-role` 明确只是协议角色模拟 |
| `probe-uia.ps1` / `probe-dialog.ps1` / `probe-link.ps1` / `probe-link2.ps1` / `probe-settings.ps1` | 旧 0.1.4 | 脚本本身无直接剪贴板调用；旧程序注册 `WM_CLIPBOARDUPDATE` 监听，事件时可读系统剪贴板 | **SKIP（启动前）**；独立会话才可运行 |
| `probe-new-ui.ps1` / `probe-new-devices.ps1` / `probe-new-nav.ps1` | 新 0.2.0 | 同上（新程序 listeners；`probe-new-nav` 复制旧数据副本） | **SKIP（启动前）**；待新程序安全接缝落地 + 验证后再用 |
| `uia-invoke.ps1` | 不启动 | 仅 UIA Invoke 子进程 helper；无剪贴板 | 不设 gate（helper，非入口；静态扫描包含，0 命中） |
| `clipboard-safety.ps1`（新） | — | 唯一允许 raw OS 剪贴板 API 的 PS 模块；默认 `Invoke-P7SystemClipboard` 抛 `CLIPBOARD_GUARD_DENIED` 并计数、**不调用任何 OS API**；仅 `LANCLIP_CLIPBOARD_ISOLATION=independent-session` + `LANCLIP_CLIPBOARD_VM=1` 才可达 backend | 默认 deny；负向对照 fake backend 调用=0 |
| `clipboard_gateway.py`（新） | — | 唯一允许 OS 剪贴板 backend 的 Python 模块（lazy `qa_protocol` helper，仅 isolated）；`SystemClipboardGateway` 默认 deny；`InMemoryClipboard` 替身 + `decide_restore` 永不盲写 | 默认 deny；18 selftest |
| `test_clipboard_safety.py`（新） | — | 不触 OS；18 用例 | `CLIPBOARD_GATEWAY_SELFTEST: PASS` |
| `verify-r1-1-safe-defaults.ps1`（新） | 不启动 | 不触 OS；静态 tripwire + 默认入口 SKIP 验证 + 负向对照 + 白名单扫描 | 30/30 PASS |
| `fixtures/negative-control/rogue-clipboard.ps1`（新） | — | 故意含 raw `Get-Clipboard`/`Set-Clipboard`/`[Windows.Forms.Clipboard]`；**永不执行**，仅给 tripwire 做负向对照 | 被扫描器命中 5 个模式（预期） |

### 修复内容（仅 `tests/phase07/**`；未改源码/截图/README/HANDOFF/CHANGELOG）

1. **默认安全模式 + SKIP 先行**：14 个真实/派生入口在参数解析后、任何启动/复制/建目录/读 token/联网/剪贴板调用之前 gate：
   - 旧程序（无法注入替身）→ 必须独立会话/VM；默认 `SKIP ...` + `CLIPBOARD_GUARD` 行、exit 0。
   - 新程序 → 目前同样 SKIP（`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` 安全接缝由 win-dev 实现；本轮检查源码尚无该接缝 → “替身未就绪 → SKIP”；接缝落地后只对**新程序**启用，并断言 app.log 接缝生效/无 OS 剪贴板调用，旧程序仍仅独立会话）。
   - `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` 单独设置**不会**授权测试进程访问 OS 剪贴板（S3.2 已断言）。
2. **删除全部真实快照/恢复**：移除文本快照、`clipboard-snapshot.b64`、`Restore-ClipboardText`、三重回退写回、`--no-clipboard-restore`；脚本中不再有 snapshot writer（S5.4/S5.5）。旧事故（657 字符丢失）的教训：不再读日常剪贴板、不恢复、不盲写。
3. **证据白名单**：默认/SKIP 证据只有 reason/guard counters/entry 状态；`result.json` 只含计数；R1-1 runner 断言证据目录无 history/devices/tokens/base64/snapshot/image 文件，日志无 Bearer token/快照引用/原始 text 字段（S5.2/S5.3）。
4. **命名修正**：`stress-protocol.py` `pages` → `protocol_polls`（JSON `scenarios.protocol_poll`、CLI `--protocol-polls`；`--pages` 保留为废弃别名并打印提示；`verify-07f` 同步 `-ProtocolPolls`）。
5. **新增负向对照与替身场景**（18 Python 用例 + PS 负向对照 + 静态 fixture）：
   - 默认 gateway：read/write/restore 全部 `CLIPBOARD_GUARD_DENIED`、spy backend 调用 0、denied=3、osCalls=0；**意外未加 guard 的调用会抛异常使该用例失败**；seam-only 仍拒绝；isolation 无 VM 仍拒绝。
   - 替身场景：无文本 / 仅图片 / 文件列表 / 多格式（text+rich）/ 读取异常必须失败 / 测试中用户复制新内容 → 恢复被拒且保留用户新内容（generation 校验）/ 恢复失败 → 失败且不写回 / 子进程已退出 → 不写 / 不支持格式 → 不盲写 / 无快照 → 不写；正向：仅文本且未变化 → 可恢复。
   - 证据视图白名单：raw 文本/base64 不进 evidence_view；非白名单 key 被拒。
   - 静态 tripwire：所有入口 0 raw OS 剪贴板 API 命中；负向 fixture 被命中 5 个模式（证明意外 raw 调用能被抓到）。

### 默认入口实测（安全模式；`r1-1-safe-defaults-20261219-170017`）

- 14 个入口逐个默认执行：`baseline-windows.ps1`、`verify-07f-new-windows.ps1`、`run-07f-baseline.ps1`、8 个 `probe-*`、`stress-protocol.py`、`interop-matrix.py` → **全部 exit 0 + 输出 `SKIP ...` + `CLIPBOARD_GUARD: osClipboardCalls=0; snapshots=0; deniedAttempts=0`**；每次运行前后无新 `LanClip.exe` 进程、无新 `qa-*` 目录（S4/S6.1）。`stress/interop` 的 `--out` 仅写 `skip-*.json`（白名单字段）。
- runner 自身 guard：`osReads=0 osWrites=0 osRestores=0 snapshots=0`（S6.2）；Python selftest 18/18；PS 负向对照 caught=3/fake=0；无 snapshot/b64 文件（S5.1）；无 `clipboard-snapshot.b64` writer（S5.4）。
- 证据：`.tmp\phase07\logs\r1-1-safe-defaults-20261219-170017\{transcript.log,result.json,python-clipboard-selftest.log,skip-stress.json,skip-interop.json}`；脱敏审计：无真实剪贴板正文/图片/token/快照。
- 命令：`pwsh -NoProfile -File tests\phase07\verify-r1-1-safe-defaults.ps1`（约 13 s）。

### SKIP 项（当前环境不可用；必须保持 SKIP，不得故意覆盖日常剪贴板来“验证”）

| 项 | 状态 | 原因 / 前置 |
|---|---|---|
| 旧 0.1.4 全部真实运行（72 项 baseline：配对/文本/图片/剪贴板/清空/设置/语言/托盘/启停） | **SKIP** | 旧二进制无法注入剪贴板替身；仅独立测试会话/VM（当前无）。默认命令不再启动它；旧历史结果见 §2/§8（历史证据，不代表当前可重跑） |
| 旧→新升级真实运行（verify-07f P1a 旧配对 + 旧 POST + 新构建同 dataDir） | **SKIP** | 同上；新构建安全接缝尚不能保护旧程序步骤 |
| 新 Windows 协议压力/互通/新 UI 真实运行（verify-07f P1b–P7、stress、interop、run-07f-baseline、probe-new-*） | **SKIP（待接缝）** | 新程序 OS 剪贴板抑制接缝 `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` 尚未在源码/构建中落地（本轮静态检查无该变量）；接缝就绪后需：只在新程序启用、断言 app.log 接缝生效且无 OS 剪贴板调用、不读回系统剪贴板、不再做任何快照/恢复 |
| 独立测试会话/VM 真实 E2E（旧/新） | **SKIP** | 当前只有日常桌面会话，无法 attest（未设置 `LANCLIP_CLIPBOARD_ISOLATION`/`LANCLIP_CLIPBOARD_VM`）；脚本中 isolated backend 路径**未执行、未验证**，不得当作已通过 |
| `clipboard-safety.ps1` isolated-session backend（Get/Set-Clipboard、imageinfo/setimage） | **未执行** | 仅独立会话可执行；本轮未运行；现有证据只覆盖默认 deny 路径与 fake backend |
| 真实 Windows 剪贴板格式保留（图片/文件列表/富文本） | **不再承诺** | R1-1 取消一切快照/恢复；这些场景仅在内存替身中证明“拒绝盲写”，不代表可恢复 |

### 遗留 / 后续（R1-5 及之后）

- 新程序安全接缝落地后（win-dev）：R1-5 才可在安全模式下跑新 Windows 的协议/压力/导航/托盘/启停/断网；须先验证接缝（源码/env/log 证据 + 无 OS 剪贴板读写），并先修 UIA 定位（见 §8/待办）。
- 旧程序/旧→新升级真实端到端：等独立测试会话/VM；在此之前只保留历史证据并标 SKIP。
- 默认 `stress-protocol.py --pages` 旧参数仅废弃别名；新日志/文档统一 `protocol-polls`。

---

## R1-5 导航 / 互通 / 稳定性 — 新构建安全 seam 模式实测（2026-12-19 17:13–17:25，qa-reviewer）

> 对象：`%LOCALAPPDATA%\LanClipTrayAB\phase07\win-r1\artifact-after\`（win-dev 的 R1-3 修复构建：`LanClip.exe` SHA-256 `5E55D7521C2820DE3CD3E8CB5AD1B95CB1CD867F666FAF9DB3BBF497831D8F1C`；`LanClip.dll` SHA-256 `F8E23D8666BC60E342E0A5D98E7C6F92B9C9B2DB31DCF6396A8E0D3CB5489876`；ProductVersion `0.2.0-preview.1+e12309e…`，FileVersion 0.2.0.1；**root 之后会 bump preview.2/最终重建，哈希会变**）。
> 模式：**`-SeamMode`** — 启动新程序时注入 `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` + `LANCLIP_TEST_UI_TELEMETRY=1`；**任何 POST 前先核对 app.log/clipboard.log 的 seam 行，缺失即中止不发请求**；测试进程全程 0 次 OS 剪贴板调用（guard 计数）、无快照/恢复；**不启动旧 0.1.4**；不与 win-dev 的托盘/压力测试同时占用托盘图标（win-dev 17:14 左右发 CLEAR；其 tray suites 已在 17:11 左右完成：`test-tray-hwnd` 33/33、`test-tray-registration` 41/41，均带 seam env）。
> 脚本：`tests\phase07\verify-r1-5-new-windows.ps1`（默认 SKIP；`-SeamMode` 才运行；`-RunProtocolMatrix` 追加 interop/stress；`-SkipSelftest/-SkipNav/-SkipTray/-SkipExitCycles/-SkipReconnect` 可分段）。`tests\phase07\verify-r1-1-safe-defaults.ps1` 已把它加入默认入口（14 个，默认 SKIP 仍 30/30）。

### R1-5 实测结果（3 个 run；同一 artifact-after）

| runId（证据 `.tmp\phase07\logs\run-<runId>\`） | 覆盖 | 结果 |
|---|---|---|
| `r1-5-after-1714` | S0；**S1 空/1/115 定位**；**S2 100 次往返=200 切换**；S3 同步/日志；S4 断连 10；S5 第 1 次尝试；S6 退出/重开 10；S7 | **17 PASS / 1 FAIL**：仅 S5 因脚本日志计数断言失败（见下，非 App 失败）；其余全过；**导航 200/200、退出 10/10** 证据在此 |
| `r1-5-after-tray-1723` | S0；**S5 托盘恢复 30/30**；**S6 退出/重开 10/10**；S7（`-SkipSelftest -SkipNav -SkipReconnect`） | **9 PASS / 0 FAIL**；runRoot 已清理 |
| `r1-5-after-proto-1725` | S0；**S2.5 interop 新 Windows × 旧 Android 协议角色（seam）**；**S2.6 stress（seam）**；S4 断连 10/10；S7（`-SkipNav -SkipTray -SkipExitCycles -RunProtocolMatrix`） | **10 PASS / 0 FAIL**；runRoot 已清理 |

- **S0 身份 + seam 证据（POST 前）**：exe/dll/版本如上；`app.log`: `test seams active: suppressOsClipboard=True; uiTelemetry=True` + `clipboard message window created … osClipboardSuppressed=True`；`clipboard.log`: `clipboard format listener skipped: OS clipboard suppressed by test seam`；**无** `clipboard format listener registered` / 真实写剪贴板行；`/api/info` 无 capabilities/securePort；3 条文件/传输路由 404；仅 1 个监听端口、无 8766；`latestSeq=1`（1 条合成 seed 历史）。
- **S1 定位自测（0 / 1 / 115 条合成历史）**：每数据集 3 次真实切换（剪贴板→文件传输→设备→剪贴板）全部通过；每次点击前 `Get-PageState` 与目标页不同、点击后页面独有可访问标记变为目标页、`ui-telemetry.log` 的 `navigate page=` 计数 +3。115 条数据集 3/3 通过（**after 修复后 115 条点击不再 miss**；之前 artifact-before 上曾有一次点击设备未切页，脚本已加点击后 settle + 降低 UIA 轮询频率）。115 条数据 17:14:01→17:14:08（含启动/退出）约 7.4 s。
- **选择器（不再依赖 ControlType.Button）**：侧栏 5 项在 after 上为 `Button` + 稳定 `AutomationId`（`nav-clipboard` / `nav-files` / `nav-devices` / `nav-settings` / `nav-logs`）+ 本地化 `Name` + 非 0 hwnd；脚本按 **AutomationId 优先** → 本地化 Name → 侧栏几何区域 → 非 0 hwnd 定位（同时兼容 Pane；不选页面正文/非侧栏元素）。页面标记使用**页面独有可访问控件**：剪贴板=`发送当前剪贴板`（auto `btn-send-current`）；文件=（`返回剪贴板` auto `btn-back-clipboard` / `查看设备配对`）；设备=（`配对二维码` auto `pairing-qr` / `电脑地址` auto `combo-address`）；**不用**自定义绘制的标题文本，也不用可滚动列表控件（仍可能是 Pane/空 Name）。脚本内不再有 `Get-UiaDesc/FromHandle` 旧单入口；UIA 从 RootElement 全树枚举（含所有 top-level 窗口，dialog 按钮也可读）。
- **S2 100 次真实页面往返**：定义 **1 次往返 = 2 次真实切换**（剪贴板→目标页→剪贴板）；前 50 次目标=文件传输、后 50 次=设备。**实际 200/200 次切换通过，0 失败；始页=剪贴板、末页=剪贴板；`navigate page=` telemetry delta=200；实际计数=200**。S2 用时 17:14:11→17:18:49 ≈ **278 s**（约 1.39 s/往返，含 20 次 POST 与每步 UIA 断言/页面标记校验）；每 10 轮打印进度（`switchesOk=20/20…200/200`）。`failures=[]`。点击后必须发生页面变化；`before==目标页` 明确记 FAIL（不算切换）。200 次里无一次“0 切换”被计成功。
- **S3 持续同步 + 独立计数**：导航期间每 5 轮 POST 1 条合成文本（共 **20** 条，`QA-R15-NAV-rN 中文 😀…`）；seq **2..21 连续**（seed=1）、20 条全部 source=phone、无重复、无 PC 回显；`server.log` 的 `phone clip stored; OS clipboard apply suppressed by test seam` = **20/20**；无 `phone clip applied to PC clipboard` / `wrote text/image to PC clipboard`；`clipboard.log` 无 `clipboard format listener registered`。独立计数（非“services untouched”文案）：app.log `LAN service listening on port`=1、`clipboard message window created`=1、`tray message window created`=1；clipboard.log `clipboard format listener skipped`=1；OS `Get-NetTCPConnection` 该 PID 仅 1 个监听端口==port、PID 22536 全程未变。telemetry：`bytes=112835`、`tick gap_ms` 564 个样本、**最大 516 ms**、`history_reload` 119 次（**观察**；1500 ms 阈值归 R1-3，其 after 报告见 `win-r1-3/SUMMARY.md`）。
- **S4 断连恢复 10/10**（1714 与 1725 均 10/10）：每轮对 `GET /api/clips?after=cur&wait=15` 发出长轮询、0.35 s 后关 socket，再普通 GET 200 且 clips=[]；同 PID、1 listener、`LAN service listening on port` 仍 1（无重建）、服务 200。
- **S5 托盘隐藏→二次启动恢复 30/30（run 1723）**：每轮关闭框→`最小化到托盘`→主窗隐藏（`window hidden to tray` 计数 +1）→同 exe/同 dataDir/同 port 二次启动→`activation request received from a second launch` 计数 +1 且主窗重新可见→二次进程退出；**tray HWND 0x14E07F0 全程不变、IsWindow=True、GetRect hr=0x00000000**；同 PID 4864；listener 仍 1；`hiddenDelta=30, showDelta=30`。观察：handles **664→784（+120/30 轮，约 +4/轮）**、threads 36→32、WS 115 MB。win-dev 随后用同一脚本在 `artifact-before`（seam+telemetry、无 R1-3 UI/nav 改动）跑 S5 30/30：handles **661→794（+133，~4.4/轮）**、threads 36→36；与 after 同量级 → **为既有的“关闭框 + ShowInTaskbar 切换/HWND 重建”路径，不是 R1-3 引入**；未继续归因、不称泄漏。证据 `.tmp\phase07\logs\run-r1-5-before-tray-handle\`（win-dev）、`win-r1-3/SUMMARY.md`。**1714 的 S5 失败说明**：脚本当时只计旧文案 `showing main window on request from a second launch`；新构建一次恢复同时打 `activation request received from a second launch` 与 `showing main window on request from a second launch`（两行，`showDelta=2`），`showBefore+1` 永不成立→`shown=False` 并 break。改为只计 `activation request received from a second launch` 后 1723 30/30；**日志显示 1714 cycle1 确实已恢复（activation 行 + 新 mainHwnd），不是 App 失败**。
- **S6 退出→重开 10/10**（1714 与 1723 均 10/10）：关闭框→`退出程序`→进程退出（`LanClip exit`+`process exit`）→端口释放→同 dataDir/port 重开→ping 200 + tray init + 1 listener + 同 PID 归属 + `latestSeq` 保留 + seam 再次生效。
- **S7 最终**：最终退出、端口释放；数据目录只有 `settings.json, devices.json, history.json, seq.txt, media/, logs/{app,server,clipboard,ui-telemetry}.log`；无 transfers/security/.part/.key/.pem/.crt；`/api/transfer/v1/health` `/api/files` `POST /api/transfer/v1/sessions` 仍 404（S0.4）；无 8766；测试进程 guard `osClipboardCalls=0; snapshots=0`。
- **S2.5 interop 新 Windows × 旧 Android 协议角色（seam）**：`interop-matrix.py --label r1-5-new-old --windows new --android-role old --seam-mode --data-dir …` → **9/9 已执行检查 PASS，0 FAIL**。seam 模式**故意省略**第 10 项“读系统剪贴板回读文本”（不得读 OS 剪贴板）；其余 9 项：pair/protocol、info 无新字段、中文+emoji 文本、幂等、图片 48×32/media 字节、长轮询唤醒、2.6 s 无回显、history 升序等。**Android 角色是协议模拟，不是旧 APK 真机运行**。
- **S2.6 stress seam**：protocol-polls **100/100**（1.9 s，纯 HTTP 读轮询—**不是页面导航**）；texts **100/100**（seq 5..104 连续、读回 100、有序、无重、无 PC 回显，1.38 s；前 3 条 seq 2..4 来自 interop）；reconnect **10/10**（6.13 s）；errors=0；POST 后 seam evidence 仍满足（`server.log` suppressed + 无真实写/监听行）。
- **安全/证据白名单**：`result.json`、`transcript.log`、`applogs/`（app/server/clipboard/ui-telemetry 日志副本）、`devices.masked.json`（tokenHash 首 6+尾 4）、interop/stress JSON；**无 history.json 副本、无 token、无快照、无图片**；token 仅 runRoot 临时文件，finally 删除；通过后 runRoot 自动清理（1714/1720/1723/1725 均已清理）；证据目录无 `qa-token`/`clipboard-snapshot`/`.b64`。
- **证据路径**：`.tmp\phase07\logs\run-r1-5-after-1714\`（transcript/result/applogs/devices.masked）、`run-r1-5-after-tray-1723\`、`run-r1-5-after-proto-1725\`（含 `interop-seam.json/.log`、`stress-seam.json/.log`）；控制台 `last-r1-5-after-console.log`、`last-r1-5-after-tray-console.log`、`last-r1-5-after-proto-console.log`。**不代表最终 preview.2 包**：root 之后 bump version 并 final rebuild 时哈希会变，需对新 artifact 做 S0/S1+S2 冒烟或复核。

### R1-5 保留的未测 / SKIP（如实登记）

| 项 | 状态 | 原因 |
|---|---|---|
| 旧 0.1.4 真实运行（旧基线 72 项、旧→新升级、旧 Windows × 旧/新 Android 的旧端真跑） | **SKIP（R1-1 起）** | 旧程序无法注入 seam/替身；仅独立测试会话/VM；本轮未运行。历史 §8/§5.3 结果仍仅为历史证据，不代表当前可重跑 |
| 旧→新升级复验（旧 token 免重扫/旧历史迁移） | **未复测（SKIP）** | 需旧程序 → 仅独立会话/VM；历史 §8 P1 仍可参考（旧构建/旧数据证据），本轮未新增 |
| Android 真机/模拟器（新 UI/导航/前后台/旋转/分享/换机/失效配对/扫码/系统选图/底栏；新 Windows × 新 Android 真机） | **未测** | 无设备/emulator/AVD；未安装 emulator、未覆盖日用手机。Android JVM/假服务测试属 R1-2，不在此报告冒充；四组合中“新↔新”仍为未测 |
| 旧 Windows × 新 Android 协议级（`--windows old --android-role new`） | **未测** | 旧 Windows 端只能独立会话/VM（SKIP）；未跑 |
| 新 Windows × 旧 Android 真机 | **未测** | 仅协议级模拟旧角色（9/9）；旧 APK 真机未运行 |
| 最终 preview.2 Windows ZIP / 最终 APK 同代码提交核对 | **待 root final rebuild** | 本轮实测的是 `win-r1\artifact-after`（`0.2.0-preview.1+e12309e…`）；root 将 bump version 并重建；之后需核对最终 ZIP/APK SHA/版本/截图/测试，并做最终 artifact S0/S1+S2 冒烟（如哈希变化） |
| 托盘图标**真实鼠标右键/菜单点击** 30 轮 | **未做** | 本轮 S5 是“关闭框→最小化到托盘→二次启动恢复”30 轮（UIA/PostMessage 触发 dialog 按钮）；托盘菜单/真实鼠标由 win-dev 的 `test-tray-registration` 41/41（artifact-after，seam env）与 `test-tray-hwnd` 33/33 覆盖（其报告 `win-r1-3/SUMMARY.md`） |
| `--minimized` 启动恢复 | **未在本轮 R1-5 脚本中做** | 未包含；win-dev/root 的 tray 测试覆盖（参考其报告） |
| 设置/语言切换/清空历史/复制地址/点击历史卡片 在 after 版 | **未在本轮 R1-5 自动验证** | 历史 07-A/07-F 与 smoke 探针证据；after 版 UI 改动集中在导航/列表/遥测；未重跑这些交互（不冒充） |
| 旧 Windows ↔ 新 Android / 新↔新 的 Windows 安装器/升级路径 | **未测** | R1-4/root 范围；不在此报告 |

---

## 最终 preview.2 预览包冒烟 + 截图（2026-12-19 17:29–17:38，qa-reviewer）

> 构建提交 `0f33a5a83d47cb9a16287b6f4161a89e508a8d41`（preview.2 / FileVersion 0.2.0.2 / Android versionCode 7）；交付 HEAD 由 root 汇总。包在 `%LOCALAPPDATA%\LanClipTrayAB\phase07-r1\delivery\`；**未安装/未部署**；安全 seam 模式、自建 runRoot、无旧程序、0 OS 剪贴板调用/0 快照；与 win-dev 约定无其他 LanClip/托盘测试同时运行；结束无残留。

### 最终包身份（独立核对）
- Windows 解压目录 `...\delivery\windows\LanClip-0.2.0-preview.2-win-x64\`：exe 230,400 B `7E4B0867343E354CB2911BA913D00605587A052CA7B96AD9922341A09353856B`；dll 507,392 B `98A2F02C7674CB8693F2EF1103877CC3EBCFCEB87D369236888C6E6CFAE94B7B`；FileVersion 0.2.0.2 / ProductVersion `0.2.0-preview.2+0f33a5a…`。
- ZIP `LanClip-0.2.0-preview.2-win-x64.zip`：61,868,167 B `63FC1CC1B8BCBFBC287C4D768AB36FBE31829B30703EB99FFD13DB55881BA255`；**ZIP 内 exe/dll 哈希 = 解压目录 = 上**（zipfile 独立读回）。
- APK `...\delivery\android\LanClip-android-0.2.0-preview.2.apk` = `android\build\outputs\LanClip-android.apk`：7,280,189 B `F2D3D1235196D6B716288CC08E2D5D07A455901AF32A6A198EDF7D679DCB117C`；**assets/zh 与根 locale/zh 逐字节一致（29,746 B）、assets/en 与根 locale/en 逐字节一致（29,800 B）**（preview.1 的 8 个 `windows.shell.devices.*` 差异已消失）；JVM 结果 XML：**16 类 / 113 例 / 0 failures / 0 errors / 0 skipped**（未重跑 Gradle；无设备 → 真机未测）。

### 最终包 R1-5 冒烟 — `r1-5-final-1730`，**18 PASS / 0 FAIL**（424.3 s）
证据 `.tmp\phase07\logs\run-r1-5-final-1730\`（transcript/result/applogs/devices.masked；无 history/token/快照）；runRoot 已清理；`last-r1-5-final-console.log`。
- S0.1 断言 preview.2/0.2.0.2 通过；POST 前 seam 证据满足（`suppressOsClipboard=True`、listener skipped、osClipboardSuppressed=True、无 registered/真实写行）。
- **S1** 0/1/115 各 3/3 切换；**S2 100 往返=200 切换 200/200、0 失败、telemetry delta=200、始末=剪贴板（≈288 s）**；**S3** 20 条 seq 2..21 连续/无重/无回显、seam suppressed 20/20、单 service/listener/window/skip、PID 10336 不变；tick gap 582 样本 max 516 ms、history_reload 120（观察）；**S4 10/10**；**S5 30/30**（tray HWND 0x5506B2 不变+GetRect S_OK；handles 715→817、threads 31→31）；**S6 10/10**；**S7** 全过；guard `osClipboardCalls=0; snapshots=0`。
- **未在最终包复跑**：interop 新×旧 9/9 + stress 100/100/100/10（已在同修复代码同 seam 的 `artifact-after` 通过）；旧程序/升级、真机、真实鼠标托盘/`--minimized`、R1-4 安装器（见 matrix §11.4）。

### 最终包实际截图（W1/W8，仅窗口内容）
- `docs\roadmap\evidence\phase07-r1\windows\w1-clipboard-preview2.png`：1718×995，101,124 B，SHA-256 `1DBDF04FD8170462CE68F682D6D03DDAF598B2B68ED6D0E8DA49A2D465718E3C` — 4 条合成历史（中文+emoji+合成 640×360 图片）+ `QA-PREVIEW2-PC`/手机A/手机B + `预览版 0.2.0-preview.2`。
- `...\w8-files-preview2.png`：1718×995，71,752 B，SHA-256 `4D47262E7FA467A98FD0F00C80FF708A366877E4D94B4CB9D4267B60439C517D` — 文件占位页（NOT YET AVAILABLE / 返回剪贴板 / 查看设备配对）。
- 方式：最终 delivery 的隔离副本 + seam env；`capture.ps1` PrintWindow flag=2（仅主窗 hwnd=0x6B0844，非屏幕截图）；W1→UIA `nav-files`→`返回剪贴板` 标记→W8；合成数据在 runRoot（`QA-PREVIEW2-PC`/手机A/手机B/占位 tokenHash；无真实 IP/token/用户名/桌面）；`clipboard.log` 有 `clipboard format listener skipped`；runRoot 已清理。日志 `.tmp\phase07\logs\capture-final-preview2.log`。已逐张目视核对；**未改原 21 张 R1-0 PNG、未恢复 W2 原图、未改 07-visual**。


## 剪贴板图片双击打开（Phase 07-R1 追加；preview.3）

- `verify-image-open.ps1`：验证图片卡双击/单击/文字卡/复制芯片/缺失文件五种路径。**必须传 `-Artifact <隔离 preview.3 解压目录>`**；不传只打印 SKIP/CLIPBOARD_GUARD 并 exit 0（不启动程序）。带 artifact 时使用隔离数据/端口 + `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` + `LANCLIP_TEST_UI_TELEMETRY=1`；在模拟点击前确认 app.log/clipboard.log 的 safe seam 证据，否则中止；无 OS 剪贴板/无快照/不启动旧程序；可能打开默认图片查看器并**只关闭**标题含测试图片 id 的新窗口（记录 PID/标题）。
- **测试宿主限制**：本自动化桌面无法可靠向 owner-drawn 列表注入物理/投递鼠标消息；因此用仅测试用 `LANCLIP_TEST_SIMULATE_DOUBLE_CLICK=single|image|text|copy`（+可选 `_DELAY_MS`）在真实布局坐标调用真实 `OnMouseClick/OnMouseDoubleClick` 处理器；正常环境不设/空值完全禁用。**物理鼠标双击未自动化**；controller/ImageOpenTarget/真实默认查看器打开/缺失路径与提示均已验证。结果：最终 preview.3 解压目录 `-RunId final1` **5/5 PASS**；证据 `.tmp/phase07/logs/image-open-final1/`（本地）。
- 单测：`tests/windows/IntegrityRidTests` 现 **63** 项（新增 11 项 ImageOpenTarget：PNG/JPEG、文字/gif 拒绝、缺失、外部、`..` 穿越、目录、规范化、非法/null）。
- 修复后真实包截图：`docs/roadmap/evidence/phase07-r1-image-open/windows/w1-clipboard-preview3.png`（可见“双击打开”+预览版 0.2.0-preview.3）、`w8-files-preview3.png`。报告：`docs/roadmap/07-r1-image-open.md`。
