# tests/phase07 — 07-A 基线与 07-F 验证脚本（qa-reviewer）

> 仅验证脚本/证据；不改应用源码、不 commit。写入范围：`tests/phase07/**`、`docs/roadmap/07-regression-matrix.md`、`docs/roadmap/07-visual-comparison.md`、`.tmp/phase07/**`。
> 回归矩阵与 07-F 计划：`docs/roadmap/07-regression-matrix.md`；视觉对照框架：`docs/roadmap/07-visual-comparison.md`。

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
- **剪贴板**：`POST /api/clips` 会让服务端写系统剪贴板。脚本先快照剪贴板**文本**并在结束时三重回退恢复+回读；若恢复失败会保留 runRoot 与快照（`clipboard-snapshot.b64`）并在结果标记。**运行前确认剪贴板不是重要内容**（2026-12-19 15:31 曾发生一次恢复失败导致 657 字符原剪贴板文本丢失，见 `.tmp/phase07/baseline/clipboard-incident.md`）。剪贴板为图片/文件时不要直接跑这些脚本。
- `pwsh` 7 用于 UIA；`powershell.exe` 5.1 仅作 STA 剪贴板子进程。

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip
# 07-A 旧 Windows 基线（约 50 s；会短暂改写并恢复剪贴板文本）：
pwsh -NoProfile -File .\tests\phase07\baseline-windows.ps1
# 07-F old/old 协议级矩阵 + 压力（约 1 min；会短暂改写并恢复剪贴板文本）：
pwsh -NoProfile -File .\tests\phase07\run-07f-baseline.ps1
# 单独重跑互通用（Windows 实例已在跑时）：
python .\tests\phase07\interop-matrix.py --label new-old --windows new --android-role old --base-url http://127.0.0.1:PORT --token-file .tmp\phase07\run\token.txt --out .tmp\phase07\logs\interop-new-old.json
# 单独压力：
python .\tests\phase07\stress-protocol.py --base-url http://127.0.0.1:PORT --token-file .tmp\phase07\run\token.txt --pid <LanClip pid> --out .tmp\phase07\logs\stress-new.json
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
