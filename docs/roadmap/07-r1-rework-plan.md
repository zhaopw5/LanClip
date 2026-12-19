# Phase 07-R1 执行计划与验收记录（Plan 模式）

> 依据：`docs/LanClip-07-R1-review-plan.md`（2026-12-19）。分支：**`feature/phase07-app-shell`**；审查对象 `e12309e`（远端与本机一致，`git fetch` 后无新提交）；main 仍 `d1887e4`，不合并、不部署、不进入 08。
> 边界：仅隔离目录/模拟数据/测试设备/已核实 PID；**不读/不写真实系统剪贴板**（除非在独立隔离会话/VM，当前不可用 → 真实 E2E 一律 SKIP 并列出）；不改正式安装/真实数据/自启/ACL/防火墙/证书；沿用已有分支，不重做阶段 07。
> 原测试脚本（`tests/phase07/*`）在 §1 隔离修复完成前**禁止运行**；旧基线/压力不重跑，直到替换为安全替身或 SKIP。

## 1. 任务表

| 编号 | 复现条件 | 拟改文件 | 失败用例（先写） | 验收标准 | 依赖 | 预计提交 |
|---|---|---|---|---|---|---|
| **R1-1 剪贴板测试隔离**（P1） | 默认 `tests/phase07` 入口启动真实旧/新 Windows 程序、读/写系统剪贴板；`baseline-windows.ps1` 文本快照、`verify-07f-new-windows.ps1` 快照/恢复、`stress-protocol.py`/`interop-matrix.py` POST 可触发真实回写；快照失败仅文本、恢复失败继续、用户新复制会被覆盖；真实事故见报告 L76 | `tests/phase07/**`、`docs/roadmap/07-regression-matrix.md`、`07-implementation-report.md`、HANDOFF | 负向：默认模式任何真实剪贴板读/写/快照应被捕获失败；旧二进制无注入 → SKIP 且不启动；模拟无文本/图片/文件列表/多格式/读取异常/用户新复制/恢复失败/子进程退出；证据白名单 | 默认命令系统剪贴板访问 **0 次**、不落盘真实快照、不启动会改剪贴板的旧程序；替身覆盖上述格式/异常/并发/失败用例；真实隔离运行（独立会话/VM）当前不可用 → 明确 SKIP；日志/证据不含快照/令牌/真实正文；负向对照证明能捕获意外访问 | 独立（先行） | `test(phase07): ...` |
| **R1-2 Android 配对隔离**（P1） | 未配对分享合成文字/图片 → 配对 A → 待发 401 → 重配 B → 进剪贴板页；B 可能收到 A 旧分享；A 超时后手动切 B；图片处理/下载中切换；A 迟到成功/401；页面重建/重启/旧 pending；MediaStore 旧下载回写/误清 B 回调 | `android/app/src/main/java/...`（ClipboardFragment/ForegroundSession/Prefs/PairActivity/MediaStore/MainActivity 等）、`android/app/src/test/...`、locale（如需）、`android/PHASE07-NOTES.md` | JVM 假两服务：A 会话 pending 遇 401 → 切换 B → B 收到旧文字/图片 = 0；A 迟到回调不改 B；旧无归属 pending 不自动发送；首次分享只发一次（正向）；用户主动向 B 新内容发送（正向）；图片处理中切换/下载中切换/重建/重启/旧升级 | A→B 切换后 B 收到旧文字/图片均 **0**；A 迟到成功/401 不断 B、不改 B 历史、不复活 A 缓存；首次配对后分享正常只发一次；旧来源不明 pending 禁止自动投递并提示重新分享/确认；提交前固定接收方+会话标识，发送/回写/缓存/UI/401 均核对；不额外持久化令牌副本；可控异步测试 + 正向对照全过；无设备真机项仍标未测 | 独立（与 R1-1 并行） | `fix(android): ...` |
| **R1-3 Windows 连续同步响应**（P1） | 100 条连续手机消息，UI 定时器间隔出现 6890ms（阈值 1500ms）；`ClipboardPage.Refresh`/`ClipboardHistoryView.SetClips` 全量重取/重排/滚回顶部；磁盘/重试/锁未分段计时 | `windows/**`（ClipboardController/Page/HistoryView/Service/ShellForm 等）、测试宿主/安全注入、`tests/phase07/**`（安全注入与测量）、报告/矩阵 | 安全注入（不触 OS 剪贴板）下 100 条/轮 ×3：修复前记录间隔/刷新次数/序号/重复/回显/滚动；修复后同速重放（至少一轮穿插切页/滚动/选择） | 每轮 100 条有序、无丢失/重复/回显；用户操作有响应；最大 timer 间隔 ≤ 现有 1500ms 阈值（不放宽阈值/不降速）；保留滚动位置与选中项；不改变接收/持久化/去重/排序/剪贴板语义；修复前后数据可比；若未复现保留证据不硬称根因 | 依赖 R1-1 安全条件；用测试注入替身，不触 OS 剪贴板 | `fix(windows): ...` |
| **R1-4 安装器归属/回滚**（P2） | `Get-InstallDirOwnership` 仅 marker 存在；提交前只比状态；`LANCLIP_TEST_RACE_INSTALL=foreign` 等测试钩子会删目标 marker/写盘；回滚 `Move-Item` 可嵌套/静默恢复 | `scripts/install-windows.ps1`、`tests/windows/**`、`docs/windows-tray-phase05r4.md` 等 | T20+：预检后 marker A 改合法 B / 损坏 / 不可读 → 拒绝并保留；不变合法旧标记升级成功；回滚目标突然出现/恢复失败 → 不嵌套/不删未知、报告真实位置；测试夹具负责注入，单独继承环境变量不改变普通目标；PS5.1 与 PS7 真实子进程版本/退出码 | marker 内容+已验证安装信息在预检记录、移动前重读核对；无法确认归属保留目录退出；全部写盘注入移至夹具；回滚全用非覆盖移动并报告实际树；PS5.1/PS7 分别有真实子进程证据（不可用则未测）；旧 T17–T19/迁移/便携/标记回归通过 | 可与 R1-1 并行（安装测试不碰系统剪贴板；T17/T18 启动隔离安装副本会读 OS 剪贴板？须核查——仅做不触剪贴板的最小启动或标 SKIP/替身） | `fix(installer): ...` |
| **R1-5 导航/互通/证据**（P2） | `stress-protocol.py` “pages” 仅 HTTP；`interop-matrix.py` 角色不证明 Android 运行；UIA 选 Button 在历史数据时失败；100 导航未证；托盘 30/启停 10/断网 10 未复测；证据身份混用 | `tests/phase07/**`、`docs/roadmap/07-regression-matrix.md`、`07-implementation-report.md`、`07-visual-comparison.md`、HANDOFF/README/CHANGELOG、证据 | 修 UIA：稳定控件标识/窗口归属/目标页独有控件；错误目标/0 次导航必须失败；空/1/115 历史定位先验证；100 往返逐次验证起止页/切换次数；服务/监听/消息窗/订阅独立计数不靠固定日志；托盘 30/启停 10/断网 10（仅测试 PID，端口/句柄释放）；Android 无设备项保留 JVM/假服务测试并标未测 | 100 次真实页面往返全通过（记录实际次数/始末页/独有控件）；托盘恢复 30/启停 10/断网恢复 10 通过并记录端口/句柄；四组合按真实版本/真实运行或协议模拟登记；同代码提交重建 Windows ZIP+APK，核对版本/SHA/截图/测试；区分代码 SHA 与交付 HEAD；Android 无设备不冒充；不触系统剪贴板 | 依赖 R1-1（安全测试）、R1-2/R1-3（新构建） | `test/evaluate(phase07): ...`、`docs: ...` |

## 2. 执行顺序与安全门槛

1. **Plan 输出（本文件）**；只读核对完成（无新远端提交）。
2. **R1-1 先行**：审计全部 `tests/phase07` 入口 → 移除真实系统剪贴板读写/快照 → 替身/安全注入或 SKIP → 负向对照证明默认模式不触系统剪贴板 → 才能运行任何会启动程序的测试。**在完成前不运行旧 `baseline-windows.ps1`/`verify-07f-new-windows.ps1`/`stress-protocol.py`/`interop-matrix.py` 的旧调用方式。**
3. **R1-2**：先写失败 JVM 用例（假双服务 + 可控等待点）→ 实现会话绑定/失效/正向对照 → 构建/JVM，真机未测如实标注。
4. **R1-3**：在安全注入下测量修复前 → 实现 UI 刷新合并/复用/保留滚动/选择 → 修复后同速 3 轮（含切页/滚动/选择）→ 记录最大间隔/阈值。
5. **R1-4**：先写失败测试 → 安装器 marker 内容/身份校验、回滚非覆盖移动/报告、测试钩子迁移 → PS5.1/PS7 真实子进程证据。
6. **R1-5**：修 UIA/导航断言、实际 100 往返、托盘/启停/断网复测、Android 假服务/JVM 与未测说明、四组合、同代码提交重建预览包与证据。
7. **提交/推送**：按 测试隔离 / Android / Windows 响应 / 安装器 / 回归与证据 分组（每项先失败用例后修复结果）；`git diff --check`、暂存清单、脱敏扫描；仅推 `feature/phase07-app-shell`，不强推；`git ls-remote` 回读；更新报告/矩阵/HANDOFF；不合并 main/不部署/不进入 08。

## 3. 初始只读核对（2026-12-19 16:45）

- `origin` = `https://github.com/zhaopw5/LanClip.git`（无凭据）；分支 `feature/phase07-app-shell`；HEAD `e12309e`；远端 `feature/phase07-app-shell` = `e12309e`、`main` = `d1887e4`；`e12309e..origin/feature` 无新提交。
- 未跟踪：`docs/LanClip-05-R4-07-Agent.md`、`docs/LanClip-07-R1-review-plan.md`（用户指令文件，不提交）。
- 现有报告：`07-implementation-report.md`（20,017 B）、`07-regression-matrix.md`（60,488 B）；已读 AGENTS/HANDOFF；未运行任何基线/压力/剪贴板脚本。

## 4. 执行记录（2026-12-19；最终状态）

| 编号 | 提交 | 结果（详见 `07-r1-rework-report.md`、矩阵 §9/§10） |
|---|---|---|
| R1-1 | `243016d` | 默认 14 入口全 SKIP/0 OS 调用/无快照；runner 30/30；Python 替身 18 用例；负向 fixture/tripwire；真实 E2E/旧真实运行 SKIP。 |
| R1-2 | `18a6f46` | 修复前 16 测试 12 失败；修复后 JVM 16 类 113 例全过、Lint 0 error；A→B 旧文字/图片 0；旧 pending 不自动发；无设备真机未测；APK 最终 preview.2 `F2D3D123…`。 |
| R1-3 | `4dee790` | 安全 seam 无 OS 剪贴板；100 条×3 轮 max gap 500/500/500ms（before 797/562/531）、突发 4500→500ms、0 告警、100/100 正确、滚动/选中保留；原 6890ms 未精确复现（OS 写回显排除）；UIA 稳定化；证据 `evidence/phase07/win-r1-3/`（关键日志补入库，见 docs 提交）。 |
| R1-4 | `8a1aa95` + T22c/d 跟进 | marker 内容核对（A→B/损坏/不可读拒绝）；写盘注入移夹具、钩子全部 opt-in；回滚非覆盖并报告实际位置；T0–T22 157 passed (T0–T22 + T22c/d)（PS5 外层）；T22a–d 实际 child PS5.1 与 pwsh7 成功/失败路径；外层 pwsh7 全量未完成（已桥接未重跑）。 |
| R1-5 | tests/证据随各提交 + docs | 安全 seam：0/1/115 定位 3/3×3；100 往返=200/200 切换；断连 10/10、托盘 30/30、启停 10/10；新×旧协议 9/9（模拟）；旧真实运行/旧→新升级/真机互通 SKIP/未测；最终 preview.2 冒烟 18 PASS/0 FAIL（§11）；W1/W8 最终包截图在 `evidence/phase07-r1/windows/`。 |

最终交付（构建代码 `0f33a5a`）：Windows ZIP `63FC1CC1…`（61,868,167 B）/ EXE `7E4B0867…` / DLL `98A2F02C…`（FileVersion 0.2.0.2 / preview.2）；Android APK `F2D3D123…`（7,280,189 B，versionCode 7 / preview.2）。**不合并 main、不部署、不进入 08；等待远程复审。**
