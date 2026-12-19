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
