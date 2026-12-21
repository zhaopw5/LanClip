# LanClip · 局域网剪贴板

**手机上复制，电脑上粘贴；电脑上复制，手机上粘贴。**  
文字和图片只在你的 Windows 电脑与 Android 手机之间通过局域网直连传输——没有账号、没有云端、没有埋点，也不经过任何第三方服务器。

LanClip 是一个 Windows 桌面端 + Android 客户端的个人局域网协同工具，第一版聚焦「共享剪贴板」：文字和图片双向同步、配对码/二维码、历史记录、语言切换与可排查的本地日志。

![LanClip Windows 主界面](docs/screenshots/windows-main.png)

> 说明：Android 端已构建出可安装的 APK 并通过 JVM 单测/静态审计，但本次开发环境没有连接手机或模拟器，**真机上的界面、相机扫码与系统剪贴板交互尚未实测**；Windows 端已做界面、API、真实剪贴板往返和发布版冒烟测试。详见文末「验证范围与已知限制」。

> 交接文档（2026-12-17）：[`HANDOFF.md`](HANDOFF.md) — 记录尚未解决的 Windows 托盘问题、已做的完整性实验、当前状态与下一步建议。

## 剪贴板图片双击打开（0.2.0-preview.3；开发分支 `feature/phase07-app-shell`；未部署）

> 2026-12-21 · 用户请求“剪贴板上的图片我需要能双击打开”。报告：[07-r1-image-open.md](docs/roadmap/07-r1-image-open.md)；截图：[evidence/phase07-r1-image-open/](docs/roadmap/evidence/phase07-r1-image-open/README.md)。**未合并 main、未部署正式版、未进入 08；preview.2 已被 preview.3 取代。**

- **最新预览产物（本地隔离；仅 Windows 功能变更；解压直跑，未安装）**：
  - Windows ZIP：`C:\Users\zpw\AppData\Local\LanClipTrayAB\image-open\delivery\windows\LanClip-0.2.0-preview.3-win-x64.zip`（61,872,894 B；SHA-256 `CD1C7AC5D7B6FA06199226B5A2E401F08640A11F2BE82A9B299F134A56F31E8C`）；解压目录 `...\image-open\delivery\windows\LanClip-0.2.0-preview.3-win-x64\LanClip.exe`（FileVersion `0.2.0.3`；ProductVersion `0.2.0-preview.3+914c46b…`；EXE SHA-256 `1692E0D7…`；DLL `B9FEC408…`）。
  - Android APK：`C:\Users\zpw\AppData\Local\LanClipTrayAB\image-open\delivery\android\LanClip-android-0.2.0-preview.3.apk`（= `android\build\outputs\LanClip-android.apk`；7,280,445 B；versionCode **8** / `0.2.0-preview.3`；SHA-256 `7A021764…`；debug 签名同旧）。Android 代码/UI 未改，仅共享 locale（+4 Windows 键，428/428）重打包；无真机/模拟器未测。
- **行为**：**双击图片卡片**（缩略图/标题/信息区，排除“复制”芯片）→ 用 Windows 默认图片查看器打开该条历史的完整缓存原图；**单击/“复制”仍复制**、不打开；双击文字卡片/“复制”芯片不打开；图片卡信息行新增 **“双击打开”** 提示；选中图片后 **Ctrl+Enter** 也可打开；图片文件缺失/打开失败时 app 不崩、无窗口、状态栏本地化错误。仅允许打开本应用 media 目录内已存在的 PNG/JPEG（`ImageOpenTarget` 校验，拒外部/`..`/目录/非图片）；不读写系统剪贴板；不改协议/历史/排序/去重/监听/配对/文件占位/Android UI。
- **验证**：`IntegrityRidTests` **63/63**（+11 ImageOpenTarget 单测）；`tests/phase07/verify-image-open.ps1 -Artifact <final preview.3>` **5/5**（single→复制无查看器；image→`list_open ok` + 真实默认查看器窗口 `c_…png`；text/copy→不打开；缺失→`list_open missing` 无窗口；安全 seam 启动前确认、默认无 -Artifact 只 SKIP、0 OS 剪贴板/无快照）；`dotnet build` 0 warnings；最终解压目录 exe 哈希一致；真实最终包 W1/W8 截图 `evidence/phase07-r1-image-open/windows/`（W1 可见“双击打开”提示+预览版 0.2.0-preview.3）。**物理鼠标双击未自动化**（测试宿主限制；用 opt-in `LANCLIP_TEST_SIMULATE_DOUBLE_CLICK` 调用真实 `OnMouseDoubleClick` 处理器 + 真实查看器打开验证；限制见报告 §3/§5）。
- **注意**：真实用户旧实例（preview.2）不会热更新，需关掉后启动 preview.3 解压目录的 exe；若你正在用 preview.2 的便携目录，旧历史/图片在旧解压目录的 `data\` 下——关掉旧实例后，把该 `data` 文件夹复制到 preview.3 解压目录（或给 preview.3 的 exe 加 `--data-dir "<旧 data 完整路径>"`）即可沿用同一份历史/配对/图片；不要同时用两个实例写同一 data 目录。本次未触碰真实剪贴板/真实数据/配对/自启/ACL/防火墙；正式生产 0.1.3 未动。Android 无“双击”改动；若你指手机端请另说。
- **提交**：`8ab920a` 功能/测试/locale、`914c46b` preview.3/code8 版本（含移除 build.gradle BOM 修正）；文档提交晚于构建，最终 HEAD 见交付回复。

## Phase 07-R1 返工（0.2.0-preview.2；开发分支 `feature/phase07-app-shell`；待复审，未部署）

> 2026-12-19 · 针对 `docs/LanClip-07-R1-review-plan.md` 的返工；**不合并 main、不部署正式版、不安装预览、不进入 08**。完整报告：[07-r1-rework-report.md](docs/roadmap/07-r1-rework-report.md)、[07-regression-matrix.md](docs/roadmap/07-regression-matrix.md)（§9 R1-1、§10 R1-5、最终 preview.2 节）、[HANDOFF.md](HANDOFF.md)。

- **最新预览产物（本地隔离；preview.1 已被 preview.2 取代）**：
  - Windows ZIP：`C:\Users\zpw\AppData\Local\LanClipTrayAB\phase07-r1\delivery\windows\LanClip-0.2.0-preview.2-win-x64.zip`（61,868,167 B；SHA-256 `63FC1CC1B8BCBFBC287C4D768AB36FBE31829B30703EB99FFD13DB55881BA255`）；解压目录 `...\LanClip-0.2.0-preview.2-win-x64\LanClip.exe`（FileVersion `0.2.0.2`，ProductVersion `0.2.0-preview.2+0f33a5a…`；EXE SHA-256 `7E4B0867…`；DLL `98A2F02C…`）；解压即运行，未安装。
  - Android APK：`C:\Users\zpw\AppData\Local\LanClipTrayAB\phase07-r1\delivery\android\LanClip-android-0.2.0-preview.2.apk`（= `android\build\outputs\LanClip-android.apk`；7,280,189 B；versionCode **7** / `0.2.0-preview.2`；debug 签名同旧；SHA-256 `F2D3D123…`）；仅隔离测试设备；无真机/模拟器 → 真机 UI/互通未测。
- **R1 修复**：① **剪贴板测试隔离**：默认 `tests/phase07` 入口全部 SKIP/不启动旧或新程序/0 次 OS 剪贴板调用/无快照；真实 E2E 仅独立会话/VM（当前无 → 未测）；替身+负向对照 runner **30/30**；`protocol_polls` 改名；详见 `tests/phase07/README.md`。② **Android 配对隔离**：pending 绑定接收方+每次配对 session；A→B 后 B 收到 A 旧文字/图片均 **0**；旧 pending 不自动发送；迟到 A 回调无效；首次分享/显式向 B 新发正常；JVM **16 类 113 例**、Lint 0 error；无设备仍标未测。③ **Windows 响应**：安全 seam（不触 OS 剪贴板）下合并刷新/增量列表/保留滚动选中；100 条×3 轮 max gap 797/562/531→**500/500/500ms**、25ms 突发 4500→500ms，100/100 有序无丢无重无回显，0 OS 剪贴板调用；原 6890ms（含真实 OS 写回显）未声称精确复现。④ **安装器**：marker 内容/身份重读核对（A→B、损坏、不可读均拒绝并保留；旧合法 marker 可升级）；写盘注入全部移入夹具、无 fixture root 时钩子全部失效；回滚非覆盖移动并报告真实 moved/backup/destination；T0–T22 **157 passed (T0–T22 + T22c/d)**；PS 5.1 与 pwsh 7 实际子进程成功/失败路径有记录。⑤ **导航/互通**：稳定 AutomationId/UIA；**100 次真实往返 = 200/200 切换**；断连 10/10、托盘 30/30、启停 10/10；新 Windows×旧 Android 协议级 9/9（模拟角色）；protocol-polls 100/100、texts 100/100、reconnect 10/10；旧真实运行/旧→新升级/真机互通仍 SKIP/未测；handles 增长为既有行为未归因、不称泄漏。
- **已知事故与限制**：历史 QA 剪贴板事故（657 字符丢失）保留说明；本轮未读/写/恢复真实剪贴板、无新事故；真实剪贴板 E2E/旧真实基线/升级仍 SKIP；Android 无真机/模拟器（JVM/假服务/构建/Lint 以外未测）；旧 APK 降级前须清 pending；预览 exe 与截图对应关系见报告 §6/07-visual-comparison。
- **验证摘要**：build 0 warnings；Windows 单测 52/52；安装 157 passed (T0–T22 + T22c/d)（T0–T22）；便携 9/9；build 安全 23/23；托盘 HWND 33/33、注册 41/41；安全 UI 压测 3 轮+bust；Android JVM 16 类 113 例；最终 preview.2 冒烟见矩阵最终节。

## Phase 07 预览版（历史 preview.1）（0.2.0-preview.1；开发分支 `feature/phase07-app-shell`，待复审，未部署）

按 [`docs/LanClip-05-R4-07-Agent.md`](docs/LanClip-05-R4-07-Agent.md) 完成 05-R4 + 07-A..07-G，**仅开发分支预览，未合并 main、未安装/替换正式版、未部署、未进入 08**。正式生产仍 0.1.3 旧界面；旧 0.1.4 隔离 EXE/APK 仍是旧界面，**不是新版交付**。

- **实现**：Windows 模块化（AppHost / ShellForm / HostSupervisor + LegacyClipboardHost / SharedServices / SettingsController / Clipboard / Transfer 占位 / 保留 TrayIconHost）与 Signal Paper 新界面（W1 剪贴板真实历史、W2 设备/真实配对 QR、W8 文件占位、设置/日志/托盘）；Android 模块化（单 MainActivity shell + ForegroundSession + Clipboard/Device/Files 占位 + 共享能力）与 A1/A2/A8 新界面；协议仍 v1 剪贴板、默认 8765；**不监听 8766、无文件凭据/路由/任务/传输**。
- **预览产物（本地隔离交付，不提交到仓库）**：Windows ZIP/EXE 见 `%LOCALAPPDATA%\LanClipTrayAB\phase07\delivery\windows\`；Android APK `%LOCALAPPDATA%\LanClipTrayAB\phase07\android\LanClip-android-0.2.0-preview.1.apk`（= `android\build\outputs\LanClip-android.apk`；8,603,620 B；SHA-256 `505E237A839E4CFCC9053EFE17F49F31993184F9B2B96230BA9443C5D71546D7`；versionCode 6 / 0.2.0-preview.1；同包名同 debug 签名 → 仅测试设备，勿装主力手机/正式版）。Windows 版本 0.2.0-preview.1（FileVersion 0.2.0.1）；具体 SHA-256/大小见 [`docs/roadmap/07-implementation-report.md`](docs/roadmap/07-implementation-report.md)。
- **证据**：真实 Windows 新界面截图 21 张（W2 的 QR/配对码/真实 IP 与设置/日志用户名已脱敏）在 [`docs/roadmap/evidence/phase07/`](docs/roadmap/evidence/phase07/README.md)；Android **无真机/模拟器，无真实截图**（不伪造）。对照见 [`docs/roadmap/07-visual-comparison.md`](docs/roadmap/07-visual-comparison.md)；基线/互通/稳定性/未测项见 [`docs/roadmap/07-regression-matrix.md`](docs/roadmap/07-regression-matrix.md)、[`07-implementation-report.md`](docs/roadmap/07-implementation-report.md)。
- **语言/日志/脱敏**：Windows 新增 `windows.shell.*`/`windows.clipboard.*`、Android 新增 `android.shell.*`，均入 `locale/zh.json`+`en.json`（F 方向、A–F 候选不新增、正式 launcher/ico 未替换）；Windows 语言在顶栏菜单/设置，Android 在设备页语言行/设置/配对页；日志仍为数据目录 `logs\app.log|server.log|clipboard.log`（Windows）与 `files/logs/app.log|net.log`（Android），入口在侧栏“日志”/设备页“运行日志”；截图/仓库/日志不含真实令牌/密钥/配对码/用户历史（证据已脱敏合成）。
- **验证摘要**：Windows `dotnet build` 0 warnings；单测 52/52；安装 142 passed（T0–T19 + 预期 T0 负向）；便携探测 9/9；build 安全 23/23；托盘 HWND 33/33；托盘注册 41/41（最终预览 artifact）；Android JVM 12 类 66 例、构建成功、Lint 0 error；真实 Windows 截图 21 张；**Android UI/真机/相机/SAF 与双端真机互通未验证（无设备/模拟器）**；Windows 真实 Explorer 重启/跨屏 DPI/完整压力矩阵未全测（详见报告）。**不部署正式版、不合并 main、不进入 08。**

## Phase 06-R 设计评审修订（未实施、未开始 07；不交付新 EXE/APK）

远程计划分支 `plan/device-transfer`（`636dbea`）已合并（`964d4be`）。下一阶段把 LanClip 从「共享剪贴板」扩展为**通用局域网设备协作**：剪贴板独立模块 + **隔空传送文件**第二模块。**本轮只交付设计修订，不改生产代码/资源/图标/包名/安装与数据路径，未开始 Phase 07；旧的 0.1.3/0.1.4 EXE/APK 仍是旧界面，不是本设计的可运行交付物。** 请先审阅：

- 入口与待确认事项（**先看**）：[docs/roadmap/06-design-review.md](docs/roadmap/06-design-review.md)
- 架构修订：[docs/roadmap/06-architecture.md](docs/roadmap/06-architecture.md)（双独立宿主 8765/8766 故障隔离；Android 峰值空间；TTL 10min/离线/单电脑/离线缓存/401/占位；剪贴板未来迁 HTTPS 仅 post-12）
- 界面原型（**16 屏** = 原 12 屏精简 + W7/A7 发送等待三态 + W8/A8 文件未启用占位）：[docs/roadmap/06-ui-prototypes.md](docs/roadmap/06-ui-prototypes.md) · [Windows 总览](docs/design/phase-06/ui/windows-board.png) · [Android 总览](docs/design/phase-06/ui/android-board.png)
- 图标候选（**A–C 原三套保留 + D 搭档 / E 切流 / F 双屏一线**，**新推荐 F**）：[docs/roadmap/06-icon-candidates.md](docs/roadmap/06-icon-candidates.md) · [六套对比图](docs/design/phase-06/icons/icon-candidates-comparison-6.png) · [界面语境图 A–F](docs/design/phase-06/icons/icon-in-context.png)
- 计划原文：[docs/roadmap/06-12-checklist.md](docs/roadmap/06-12-checklist.md) · [transfer-contract.md](docs/roadmap/transfer-contract.md)

## Phase 06-R2 设计评审修订（第二轮复审；仅设计，未实施、未开始 07）

按最新复审对 `f289ca0` 的定向修订（独立提交；评审入口 [docs/roadmap/06-design-review.md](docs/roadmap/06-design-review.md)）。**不改已通过审查的模块化架构/双宿主/`HostSupervisor`/托盘实现；不新增候选图标；不升版本；不生成/部署 EXE/APK；旧 EXE/APK 仍是旧界面。**

- **Android 固定布局**：底栏固定在屏幕底部；发送/接收/拒绝操作栏固定在底部安全区；中间内容独立滚动；短内容在滚动区居中，底栏下方不再留大块空白。
- **统一口径**：邀请 TTL **自创建时间起算 10 分钟**（两方向；不因预检/重试延长）；PC→手机离线可发并「离线等待」；手机→PC 电脑离线不能发起、无队列（A7 不写离线等待）；**文件角标只计 incoming pending invitations**（W1/W4/A1=1，其余 13 屏无）。
- **A4 预计需预留空间**：`ΣS+Smax+64 MiB` → A4 `约 77 MB`（应用私有约 71.3 MB 见文档）、A5 约 77 MB；W4 约 90 MB、W5 约 90 MB；公式/数值经 verify 重算。
- **源文件变更规则**（架构 §6.5/§6.6、UI §8.5）：邀请时记源指纹；接受后传输前逐文件 revalidate，任一不存在/身份变/size 或 mtime 变 → **整批 0 字节失败**、旧邀请失效不可再接受、无旧重试、不自动新建邀请；发送端提示重新选文件并发送新邀请，接收端「源文件已变更或不存在，未保存」；传输中失败不落盘；已完整校验/进入保存阶段不追溯；重试前复验指纹，变了旧重试不可用（推荐 A，待确认）。
- **发送等待三态**：W7/A7 三态并排**仅为设计对照**；真实运行时只显示当前状态；三者都不是成功，仅保存回执后显示「已保存」。
- **图标**：保留 A–F 六套、**不再新增候选**；F「双屏一线」仍为当前推荐并用于 16 屏，**暂不替换正式应用图标/资源**（阶段 11 定稿）。图标文件本轮未改。
- 验证：UI `verify.py` **255 PASS / 0 FAIL**（纯静态；R2 当时）；icons verify 全绿（未改）；仍 16 屏（W7/A7 发送等待、W8/A8 占位）；总览板在 R3 修复后为 Windows 2880×4539、Android 1840×2389（见下）。

## Phase 06-R3 设计评审修订（第三轮定向；仅设计，未实施、未开始 07）

按第三轮复审只做针对性修正（独立提交；评审入口 [docs/roadmap/06-design-review.md](docs/roadmap/06-design-review.md)）。**不重新设计视觉风格、不新增图标候选（A–F 保留、F 仍推荐、暂不替换正式图标）；已通过审查的模块化架构/双宿主/`HostSupervisor`/托盘实现不变；不升版本；不生成/部署 EXE/APK；只改设计，不实现文件传输。**

- **总览板布局 bug 修复**：根因 `ui/assets/frames.css` 第 753 行 `.b-frame-wrap>.win-frame,.b-frame-wrap>.and-frame{display:block}` 覆盖 flex；改为 `display:flex`（保留 `border-radius:0`）。`build.py` 重建 `ui-prototype.html`/`capture.html`/`overview.html`（逐字内联 `frames.css`，无该 `display:block` 覆盖）；重导 **Windows 2880×4539、Android 1840×2389** 总览板；16 张单屏未改（原本正确）。逐张目检 + 像素核对：Windows 每格侧栏延伸到底（底部暗色占比 0.966–0.987；缺陷板 0.000）；Android 底栏/操作栏贴底（最后深色行 828–829；缺陷板 523–717）、y843–851 无文字、底边 footer 米白。
- **verify.py 真正检查总览图**：正常 **390 PASS / 0 FAIL**（纯静态只读；新增 100 项板图检查：实际定位/裁切每格、每格 vs 单屏 1:1 块均值容差比较、侧栏底部/Android footer/边线/导航行/底边像素、页脚/网格/哈希/内联 CSS 同源）。**负向控制**：`python verify.py --negative-control` 对 `negative-control/*-display-block.png`（`d1db9cb` 缺陷板原样副本，非交付）跑同一套 `board_checks()` → **Windows 16/34 FAIL、Android 40/66 FAIL**（`cell-vs-single`、`win-sidebar-bottom`、`footer-at-bottom`、`footer-border`、`nav-action-in-footer`、`footer-bg-at-bottom`），`NEGATIVE CONTROL: PASS`。
- **源文件变化检测承诺修正**（架构 §6.5/§6.6、transfer-contract 第 29 行、UI §8.5/§10）：区分**源文件版本检查**（邀请时记录/比较**文件属性+身份**：路径/URI、大小、mtime、稳定身份；**不是内容哈希**；不预读全文、无快照；**best-effort**，不能保证识别所有内容变化，原地覆盖且 size/mtime/身份不变可能漏检——不承诺/不作验收失败）与**传输完整性**（长度+SHA-256 只证明本次实际发送/接收/落盘字节一致、未损坏；**不证明字节即邀请创建时版本，不能检测源内容替换，不做源指纹兜底**）；两者及读取失败是不同失败原因。**整批 0 字节失败只适用于正式传输前预检**；正式传输中**每个文件开始读取前再次 revalidate**；后续文件读取前/读取中变化或读错 → 保留已 saved、停止该文件及剩余未发送文件，部分失败/失败且无文件，不称整批 0 字节；重试前复验；多文件后续源文件变化加入后续测试清单。删除“hash 兜底/以读取字节 SHA-256 作为源版本依据”等旧表述。
- **05-R3（独立提交 `9066175`）**：安装目录归属预检改为直接子项（去 `-File`/`-Recurse`；含空子目录/隐藏文件/隐藏目录；无 marker 只有零子项才允许替换）；T16a/b/c 负向测试；安装 97/97（T0–T16）；只改安装器/安装测试，托盘/架构/应用源码未动。详见 [windows-tray-phase05r3.md](docs/windows-tray-phase05r3.md)。
- **未做**：未改生产代码/资源/正式图标/版本；未安装/部署；未生成新 EXE/APK/安装包；未开始 07；旧 EXE/APK 仍是旧界面、不是本轮交付物。

## Phase 05-R 复审修复（0.1.4 源码，未部署；不改界面）

远程复审对阶段 05 的 P1-01/P1-02/P2-01 已修复（独立提交，见 `docs/windows-tray-phase05r.md`）：

- **托盘 HWND 失效**：复现了 `HideToTray` 因 `ShowInTaskbar=false` 每次重建 MainForm 句柄（10/10 次）、旧句柄 `IsWindow=False` 但 `GetRect` 仍可能 S_OK（陈旧注册）的问题；改为**独立隐藏托盘消息窗口**（`TrayMessageWindow`，`LanClip Tray Host`），图标/回调/TaskbarCreated 均绑定稳定 HWND。11/11 HWND 测试 + 41/41 托盘套件；隐藏后用真实托盘图标 UIA 激活恢复窗口、真实鼠标右键打开菜单退出；真实 Explorer 重启仍待验证。
- **空目录删除安全**：安装器不再因 `Get-ChildItem -ErrorAction SilentlyContinue` 返回 0 就递归删目录；仅允许删除真正空目录（非递归删除），读失败/非空/空子目录/并发写入均拒绝并保留数据（T11a–d）。
- **回滚数据路径**：`-Rollback` 先解析 marker；无 `-DataDir` 时报告实际启动的自定义数据目录并注明来源；新增 PS5.1/PS7 共享解析器（17/17 一致），malformed marker 在升级/回滚前报错（T12）；`AppPaths` 解析失败记录 `InstalledDataDirError` 并写 WARN（不再静默）。T10 实际启动验证首次安装/升级/回滚（均不传 `-DataDir`）都使用自定义目录。
- 验证：单测 38/38、marker PS5.1/7 17/17、build 23/23、安装 74/74、托盘 HWND 11/11、托盘 41/41；隔离验证构建仅用于测试，**没有发布/安装新 EXE/APK，生产 0.1.3 与真实数据未动**。

## Phase 05-R2 复审修复（安装器/回滚；0.1.4 源码，未部署；托盘实现未改）

第二轮复审对 `f289ca0` 的 05-R2 增补完成（独立提交；见 `docs/windows-tray-phase05r2.md`）：

- **空目录删除**：`Remove-Item`（即使不带 `-Recurse`）改为 `[System.IO.Directory]::Delete($dataFull, $false)`，非递归、无提示，内容出现即 IOException 并保留现场。新增 **T11e 非交互+并发写入**（`-NonInteractive`、stdin 关闭、45s 上限；不超时、拒绝、sentinel 保留）。
- **安装目录归属检查**：移除第 198 行枚举的 `SilentlyContinue`（改 `-ErrorAction Stop`）；测试钩子 `LANCLIP_TEST_FAIL_INSTALL_ENUM` 模拟读失败，T13 验证非 LanClip 目录哨兵不变、无 staging/failed 产物。
- **回滚数据目录**：回滚前同时解析**当前 marker 与备份 marker**（备份损坏/缺失拒绝，不猜默认）；V1 用目录 A、V2 显式 `-DataDir B`、不传 `-DataDir` 回滚时，**明确披露活动数据目录 B→A**（不是静默切换），回滚后重读恢复的 marker 并断言与报告一致、实际不带 `--data-dir` 启动用 A（T14）；A/B 数据目录逐字节未动；malformed 备份 marker 在移动前拒绝（T15）。同目录回滚仍输出 `Data directory was not changed`（T10）。
- **托盘 HWND 测试**：`test-tray-hwnd.ps1` 每次 hide/restore 都断言窗口状态、tray HWND 存活/不变、外部 GetRect S_OK、日志无失败；10/10 hide + 10/10 restore 全检，**33/33**。
- 验证：安装 **91/91**（T0–T15）；托盘 HWND **33/33**；回归单测 38/38、marker 17/17、build 23/23、托盘 41/41。**托盘实现/模块架构/应用源码未改；未升版本、未生成/部署 EXE/APK；生产 0.1.3 未动。**

## Phase 05-R3 定向修正：安装目录归属判断（0.1.4 源码，未部署）

第三轮复审修复（独立提交；见 `docs/windows-tray-phase05r3.md`）：

- **问题**：安装目录归属预检用 `Get-ChildItem -Recurse -File` 统计文件，会把“没有 marker、但只有空子目录/隐藏目录”的非 LanClip 目录误判为空目录并允许替换。
- **修正**：改为**直接子项检查** `Get-ChildItem -LiteralPath $installFull -Force -ErrorAction Stop`（去掉 `-File` 与 `-Recurse`）；`-Force` 包含隐藏文件/隐藏目录；没有合法 marker 时只有**没有任何子项（Count=0）**才允许替换；枚举失败直接拒绝（保留 `LANCLIP_TEST_FAIL_INSTALL_ENUM` 钩子）。
- **T16 负向测试**：仅空子目录（T16a）、仅隐藏文件（T16b）、仅隐藏空子目录（T16c）的非 LanClip 安装目录全部被拒绝；递归结构快照（路径+类型+属性+SHA-256）前后一致，空/隐藏子项保留，无 `LanClip.exe`/staging/rollback/failed/backups 残留。**安装套件 97/97（T0–T16）**，原有安装迁移测试全部回归通过。
- **范围**：只改安装器归属预检与安装测试；托盘/模块架构/应用源码未动；未升版本、未生成/部署 EXE/APK；生产 0.1.3 未动。

## Phase 05-R4 可靠性修复（05-R4 代码/测试 + R4-05 文档勘误；未部署）

按 `docs/LanClip-05-R4-07-Agent.md` §2 修复（详见 [`docs/windows-tray-phase05r4.md`](docs/windows-tray-phase05r4.md)；开发分支 `feature/phase07-app-shell`，05-R4 先于 07 提交）：

- **R4-01 回滚命令**：备份筛选改字面量前缀（避免 `[A]` 通配符误选相近目录）；成功摘要只在备份通过 exe/marker/实际回滚查找校验时输出 `Rollback command: & '<脚本绝对路径>' -Rollback -InstallDir '<最终目录绝对路径>'`（中文/空格/单引号/方括号安全）；首次安装、空目录接管、无效备份不提示可回滚命令。**T17**：A/B 相近特殊字符目录各自 V1→V2；解析断言后从另一 cwd 受控执行 A 的命令，A 回 V1、B 仍 V2、A/B 数据清单不变、默认诱饵未动、旧式缺 `-InstallDir` 输出被解析器拒绝。
- **R4-02 便携探测**：`AppPaths.ProbeWritableDirectory` 随机名 + `FileMode.CreateNew`（不覆盖既有 `.write-test`、不删既有同名文件、释放句柄、分类失败）；单测新增 14 项（52/52）；`test-portable-probe.ps1` 隔离实际启动验证便携 data 分支与文件阻断回退分支（9/9）。
- **R4-03 最终 marker**：移动后从最终 `InstallDir` 重建并复读校验 `lanclip-installed.flag`/DataDir（失败进既有恢复）；成功摘要输出最终 Program/Data/Marker（数据未创建时注明首次启动创建），无暂存路径。**T18** 解析摘要 + 实际不带 `--data-dir` 启动验证。
- **R4-04 并发目录**：初始 Missing/EmptyUnmarked/Marked 分类 + 提交前重校验；空目录仅非递归删除、不伪备份；所有放置用 `[IO.Directory]::Move`（目标存在即失败、不嵌套、不覆盖）；数据目标同理；旧安装已备份后原处被占保留备份并报告路径。**T19a–i**（普通/隐藏文件、空子目录、空目录、空目录新增内容、marker 被替换、重校验读失败、备份后重建、app move 前重建、数据空目录处理后重建、数据目标出现外部内容等）全部非交互/无超时/哨兵原位/无嵌套/无假成功/备份暂存可定位。
- **R4-05 勘误**（单独提交）：`06-architecture.md`/`06-ui-prototypes.md` 统一 Android 元数据 API 字段名（`OpenableColumns.DISPLAY_NAME`/`SIZE`、`DocumentsContract.Document.COLUMN_LAST_MODIFIED`，按提供方能力读取、兼容缺失/空值）；角标示例（W1/W4/A1）/A4 固定接收拒绝操作/阶段 07 角标为零且不显示；UI verify 与负向对照复跑全绿。
- 验证（05-R4 构建/隔离）：安装套件 **142 passed（T0–T19）** + T0 预期负向失败 1 行；单测 **52/52**；便携运行时 **9/9**；其余回归见 07 报告。**未安装/未替换正式程序、未改真实数据/自启/防火墙/ACL；生产仍 0.1.3。**

## 0. 0.1.4 更新（Phase 05 复审修复，**源码/隔离验证已构建，尚未部署**）

> ⚠️ **没有安装、没有替换正式实例，也没有读写真实用户数据**。已安装生产版仍是 **0.1.3**（`C:\Users\zpw\AppData\Local\Programs\LanClip\LanClip.exe`、数据 `%LOCALAPPDATA%\LanClip\data`）。0.1.4 的隔离构建（`%LOCALAPPDATA%\LanClipTrayAB\phase05\artifact\LanClip.exe`）与 Android APK（`android\build\outputs\LanClip-android.apk`）**仍是旧界面/旧图标，不是 Phase 06 设计稿的可运行版本**；05-R 的修复也只验证、未部署。完整说明见 [`docs\windows-tray-phase05.md`](docs/windows-tray-phase05.md)、[`docs\windows-tray-phase05r.md`](docs/windows-tray-phase05r.md)。

- **P1-01 build 回滚**：数据移回旧备份失败时**不再递归删除仍含 `data` 的新树**；保留新树并报告 `USER DATA LOCATION` 与恢复步骤（移回失败时改名为 `*.rollback-preserved-*` 并恢复旧程序；改名也失败则原地保留）。故障注入 B5 验证哨兵 `history.json`/`media` 未删。
- **P1-02 OutputDir 归属**：非空 `-OutputDir` 只有确认是 LanClip 构建产物（`LanClip.exe`+`LanClip.dll`+`deps/runtimeconfig`+README/CHANGELOG/allow-firewall 之一）才允许替换；无关目录/假 exe 目录在构建前拒绝，哨兵 SHA-256 不变（B1/B2）。
- **P2-01 自定义 DataDir**：`lanclip-installed.flag`（format=2）记录 `data-dir=<绝对路径>`；`AppPaths.ResolveInstalledDataDir` 读取它（旧 marker/无效/相对路径回退 `%LOCALAPPDATA%\LanClip\data`）；双击、快捷方式、Run 自启、安装器 `-Rollback` 报告均一致；显式 `--data-dir` 仍优先。单测 27/27（含 5 个 marker 检查）；隔离安装 T8 **不带 `--data-dir`** 启动确认日志落在自定义 DataDir。
- **P2-02 托盘真实注册确认**：用原生 `TrayIconHost` 替换 WinForms `NotifyIcon`；`Shell_NotifyIconW(NIM_ADD)` 布尔值 + **`Shell_NotifyIconGetRect`（S_OK + rect）** 才记为 `Confirmed`；`Confirmed` 才允许隐藏/关闭框托盘选项/`--minimized` 隐藏。失败/未确认：关闭框无托盘选项、`--minimized` 留任务栏按钮；TaskbarCreated 重建失败且窗口隐藏时自动恢复主窗口并显示提示；`HideToTray` 未确认时拒绝隐藏。原生气球/左键/右键菜单路径已实现。
- **P3-01 测试**：修复 `test-install-migration.ps1` 第 71 行缺少整体括号（并检查所有 `Assert` 复合条件）；新增 T0 反向控制（故意篡改哈希被检出、故意 `Assert $false` 能被计为失败）；新增 T9 安装器回滚数据保留注入、B5 build 回滚注入。
- **附加审计**：安装器回滚改为隔离/保留用户数据（`data.failed-*`、`LanClip.failed-install-*`、staging 保留），不再递归删除含数据目录；自定义目录父子重叠校验（SourceDir/InstallDir/DataDir/LegacyDataDir/BackupRoot；唯一允许便携 `SourceDir\data`），T7a–e 覆盖；用户级记忆 §8 已回读确认（见 `docs\windows-tray-phase05.md` §6）。
- **0.1.4 验证**（全部隔离）：RID+marker 单测 **27/27**；build 安全/故障注入 **23/23**（B0–B5）；安装/迁移/路径/回滚 **50/50**（T0–T9，另有 1 条预期 FAIL 负向控制）；原生托盘 **40/40**（T1–T6：确认、TaskbarCreated 失败/未确认/成功、初始失败、`--minimized` 两种、左键恢复与右键菜单退出）。Android 0.1.4 / versionCode 5：38/38，APK 7,217,628 B，SHA-256 `2FA693C8B03E2E065AE0487C190D1FFB2471532B571530C9A51F975581F4FCAC`，assets 各 286 key。
- **仍待验证**：真实鼠标点击托盘图标/右键菜单（UIA 已确认图标；回调/菜单通过 `PostMessage` + UIA 验证）；**真实 Explorer 重启**（只模拟 `TaskbarCreated`，需用户同意；真实重启后的 NIM_ADD 分支未走通，失败/未确认已故障注入覆盖）；Android 真机；0.1.4 尚未部署/未实测安装版。
- **版本**：Windows 0.1.4（`0.1.4.0`）；Android 0.1.4 / versionCode 5；协议 v1。历史 0.1.3 的安装/数据路径与 0.1.2 误判勘误见下文。

## 0. 0.1.3 更新（当前版本）：Windows 托盘根因已修复——安装到普通目录即可，不需要管理员

> 旧说明把 Windows 完整性 RID 写错，曾错误归因于「管理员任务栏、必须提权」。正确基准：**4096 = Low，8192 = Medium，12288 = High**。`myApps` 目录带 Low 标签，`lanclip\dist\...\LanClip.exe` 继承 Low；Explorer、任务栏、`standUp` 与当前终端都是 Medium。根因与 A/B 证据见 [`docs/windows-tray-ab-results.md`](docs/windows-tray-ab-results.md)，最终交付/回滚见 [`docs/windows-tray-resolution.md`](docs/windows-tray-resolution.md)，HANDOFF 开头有勘误。

**根因（已验证）**：Low 标签的 exe 启动后进程为 Low (4096)；低完整性进程向 Medium (8192) 任务栏注册 `Shell_NotifyIcon` 会被拒绝（原始 Win32 探针返回 False）。`standUp` 能显示托盘是因为它的 exe 在 Medium 目录、进程为 Medium——**不是管理员权限**。同一构建/哈希 A/B：A 放回 Low 树 → 无托盘；B 放 LocalAppData 无标签目录 → 进程 Medium、UIA 溢出区出现 `LanClip · 局域网剪贴板`，最小化/恢复/退出均成功。

**0.1.3 的解决方式（不用管理员、UAC，也不改 myApps 的 ACL/标签）**：
- 正常安装到 **`%LOCALAPPDATA%\Programs\LanClip\LanClip.exe`**（无 Low 标签 → Medium），数据迁移到 **`%LOCALAPPDATA%\LanClip\data`**；`lanclip-installed.flag` 让双击、快捷方式和 `Run` 自启都解析到同一个数据目录；显式 `--data-dir` 仍优先；便携目录（如 `dist`）仍使用 exe 旁 `data`。
- 本机已执行：程序 `C:\Users\zpw\AppData\Local\Programs\LanClip\LanClip.exe`（0.1.3.0，Medium，无 UAC）；数据 `C:\Users\zpw\AppData\Local\LanClip\data`（迁移 20 条历史、4 个媒体、2 台设备、seq=21；备份与旧数据校验一致）；旧数据 `dist\LanClip-win-x64\data` 原样保留；0.1.2 便携程序归档在 `%LOCALAPPDATA%\LanClip\backups\portable-app-0.1.2-20261217-215531`。**旧 `dist` 的 exe 仍是 Low、便携旧路径没有托盘**，日常请用安装路径。
- 安装/升级/回滚：[`scripts\install-windows.ps1`](scripts/install-windows.ps1)（先 staging+校验再替换；拒绝覆盖非空目标数据；`-MigrateData` 迁移；`-Rollback` 回退程序文件）；[`scripts\build-windows.ps1`](scripts/build-windows.ps1) 改为先构建到 staging、成功后才替换 dist（保留便携 data）；[`deploy.ps1`](deploy.ps1) 只发布构建产物/文档/APK，不安装到 LocalAppData。
- **移除管理员方案**：0.1.2 的「以管理员身份重启」启动提示/关闭入口/设置按钮/UAC 文案已全部删除；默认普通权限。关闭 X 弹选择框：最小化到任务栏（默认）/ 最小化到托盘（权限足够时）/ 退出程序 / 取消；权限不足或未知时只有最小化到任务栏/退出/取消。`--minimized` 启动保留任务栏按钮，不隐藏到未确认的托盘。托盘日志区分「对象已创建」「系统注册未确认」「用户可见性未验证」，不再把创建对象写成注册成功。
- **验证**：完整性解码单测 **22/22**；安装/迁移模拟测试 **26/26**（T1 干净迁移、T2 重复拒绝、T3 非空目标、T4 锁定文件、T5 写入失败、T6 程序回滚）；安装版 0.1.3 普通启动 Medium、托盘图标在 UIA 溢出区、模拟 `TaskbarCreated` 重建、关闭→最小化到托盘→再次启动恢复→退出释放端口均通过。**待验证**：托盘图标右键菜单的实际像素/点击（UIA 已确认图标存在）；真实 Explorer 重启（只模拟了消息）；Android 扫码竖屏/红线与语言选择器的真机效果（无真机）。详见 [`docs/windows-tray-resolution.md`](docs/windows-tray-resolution.md)。
- 版本：**Windows 0.1.3**（`0.1.3.0`）、**Android 0.1.3 / versionCode 4**；协议 v1。Android APK **7,217,544 字节**，SHA-256 `A2D4F5919D3EF65AB7F5CA0F0C295BB28752A79AF54319A5D78891C19F066FA0`，38/38 JVM 单测，assets 仅 `zh.json`/`en.json`（各 285 key，与根 `locale/` 逐字节一致）。本次 locale 删除了管理员文案，Android 也重建对齐；0.1.2 的扫码竖屏/去红线、语言列表去重、UI 卡顿修复保留。历史版本说明见 [`CHANGELOG.md`](CHANGELOG.md)。

## 1. 项目与产物

| 内容 | 路径 |
|---|---|
| 项目目录（唯一源码真相） | `C:\Users\zpw\Desktop\myApps\lanclip` |
| Windows 日常运行（已安装） | [`%LOCALAPPDATA%\Programs\LanClip\LanClip.exe`](C:/Users/zpw/AppData/Local/Programs/LanClip/LanClip.exe)（0.1.3，Medium，普通权限；数据在 `%LOCALAPPDATA%\LanClip\data`） |
| Windows 构建产物/便携/回滚 | [`dist\LanClip-win-x64\LanClip.exe`](dist/LanClip-win-x64/LanClip.exe)（自包含 .NET 运行时；在 myApps Low 树下运行仍是 Low、**没有托盘**，仅作构建产物与回滚；旧数据在此目录 `data`） |
| Android 安装包（最新 0.1.4，待发布） | [`android\build\outputs\LanClip-android.apk`](android/build/outputs/LanClip-android.apk)（0.1.4 / versionCode 5，约 7.2 MB）；`dist\LanClip-android.apk` 仍是 0.1.3，本轮未发布/未覆盖 |
| Windows 当前数据与日志 | `C:\Users\zpw\AppData\Local\LanClip\data\logs\`（安装版默认；旧便携数据仍在 `dist\LanClip-win-x64\data\logs\`；设置页显示实际路径） |
| 源码 | `windows/`（C# WinForms + 内嵌 Kestrel）、`android/`（Java 17 + Material 3）、`locale/`、`docs/`、`tests/`、`scripts/` |
| 部署 / 重新构建 | [`deploy.ps1`](deploy.ps1)、[`scripts\build-windows.ps1`](scripts/build-windows.ps1)、[`android\scripts\build-android.ps1`](android/scripts/build-android.ps1) |

Android APK SHA-256（0.1.4 新构建）：`2FA693C8B03E2E065AE0487C190D1FFB2471532B571530C9A51F975581F4FCAC`（`android\build\outputs\LanClip-android.apk`；0.1.4 / versionCode 5；assets 286 key 与根 `locale/` 对齐）。`A5ECD84B…`（0.1.2）、`A2D4F591…`（0.1.3，当前 `dist\` 旧包）为历史哈希；本轮未部署到 `dist`/生产。

## 2. 五分钟上手

### 2.1 先把网络和防火墙弄通

1. 让手机和电脑连上**同一个** Wi-Fi，或同一热点：
   - 电脑开热点、手机连电脑热点；或
   - 手机开热点、电脑连手机热点。
2. 运行已安装版 `C:\Users\zpw\AppData\Local\Programs\LanClip\LanClip.exe`（新机器请先执行 `scripts\install-windows.ps1 -MigrateData` 或直接运行 `dist\LanClip-win-x64\LanClip.exe` 便携版；便携版在 Low 树下没有托盘图标）。
3. **推荐**：右键以管理员身份运行 [`scripts\allow-firewall.ps1`](scripts/allow-firewall.ps1)（或直接运行 exe 同目录下的 `allow-firewall.ps1`）。  
   它会给当前端口（默认 `8765`）添加一条入站规则，同时放行「专用」和「公用」网络配置——Windows 常把手机热点识别为「公用网络」，只允许「专用网络」时手机可能连不上。  
   如果 Windows 在首次启动时弹防火墙提示，也请勾选允许（尤其是「公用网络」那一项）。如果你在设置里改过端口，重新运行脚本并加 `-Port 新端口`。
4. 若使用的是校园网/公司 Wi-Fi/酒店 Wi-Fi，可能开启了「AP 隔离 / 客户端隔离」，设备之间互相不可见——此时请改用手机或电脑热点。

> 防火墙脚本只放行这一个 TCP 端口；LanClip 服务端自身还会拒绝公网来源 IP（见「隐私与安全」）。如果你不想放行公用网络，也可以手动只放行专用网络，然后让电脑连接手机热点后把该 Wi-Fi 的网络配置文件设为「专用网络」。

### 2.2 配对你的 Android 手机

1. 把 [`dist\LanClip-android.apk`](dist/LanClip-android.apk) 发到 Android 手机并安装（Android 8.0 及以上；安装时需允许浏览器/文件管理器「安装未知应用」）。
2. 打开电脑端 LanClip。左侧「连接手机」卡片会显示：
   - 电脑地址（自动挑出来的局域网 IP，通常电脑热点是 `192.168.137.1`；下拉框会同时显示网卡名，如 `WLAN`、`以太网`、`本地连接*`。如有多块网卡或热点没开，选手机所在网络能到达的那个地址，二维码和复制地址会同步更新）；
   - 配对二维码；
   - 6 位配对码（10 分钟内有效，配对成功后自动更换）。
3. 打开手机上的 **LanClip**：
   - 点「扫描电脑二维码」并授权相机，扫电脑屏幕上的二维码；或
   - 在「或者手动连接」里输入电脑地址（`IP:端口`，例如 `192.168.137.1:8765`）和 6 位配对码，点「连接电脑」。
4. 手机显示「已连接」后即可开始使用。电脑端会显示「已连接 1 台设备」与已配对设备。

> 扫不出来或相机权限被拒？直接用手机端的手动地址 + 6 位码。  
> 地址选哪个？在电脑端下拉框切换，选手机所在网络能到达的那个 IP；二维码会同步更新。

### 2.3 手机上复制 → 电脑上直接粘贴

1. 在手机任意应用里复制一段文字，或复制一张图片。
2. 切到 **LanClip**，点「**发送手机剪贴板**」。
3. 电脑端 LanClip 收到后**立即把内容写入 Windows 剪贴板**，此时到任意电脑应用里按 `Ctrl+V` 即可。
   - 如果手机当前剪贴板是图片，但系统没有把它作为图片交给应用（部分 App/ROM 只给缩略图或私有 URI），请用主界面的「**发送图片**」从相册选图；或使用系统分享面板把文字/图片「分享到 LanClip」。
   - 电脑端历史里会多出一条「来自 xxx」的内容；历史卡片可以点击重新写回电脑剪贴板。
4. 发送失败、剪贴板为空、内容过大等情况，手机端会在按钮下方和 Toast 里用中文/英文说明原因，不会静默失败。

### 2.4 电脑上复制 → 手机上直接粘贴

1. 在电脑任意应用里复制文字或图片。Windows 端监听剪贴板，会自动把它加入历史并推给已连接手机。
2. 在手机上打开 **LanClip**（保持在前台），最新内容会出现在「共享剪贴板」列表顶部。
3. 点这条内容的「**复制**」（或点整张卡片），内容就进入手机剪贴板；切到微信、备忘录等目标应用粘贴即可。图片复制使用只读的 `content://` URI，其他 App 粘贴时会读取该图片。
4. 手机端目前**不做后台常驻轮询**：如果切走或锁屏，回来时会自动拉取最新历史；要保持实时接收，请让 LanClip 留在前台。

> 为什么手机端不能像微信输入法那样「后台自动同步」？Android 10+ 限制普通应用在后台读取剪贴板，只有当前获得焦点的应用或默认输入法可以读。LanClip 第一版不做输入法，因此手机→电脑需要点一下「发送手机剪贴板」或走系统分享；电脑→手机需要打开 App 后点「复制」。这是 Android 系统限制，不是漏做；后续可考虑做可选的自定义输入法或前台服务通知。

### 2.5 电脑端小功能

- **同步当前剪贴板**：电脑启动时不会自动上传启动前已有的剪贴板（避免把你原本复制的东西误发出去）。如果你想主动把当前内容发给手机，点右上角「同步当前剪贴板」，或右键托盘图标选同名菜单。
- **点历史卡片**：把这条文字/图片重新写入电脑剪贴板；写回不会产生重复历史、不会回环。按 `Tab` 聚焦卡片后按 `Enter`/`Space` 也可以复制。
- **清空历史**：删除电脑端历史与缓存图片（会让已配对设备在下次同步时看到空列表）；不会解除配对。
- **换一个**：立即更换配对码；旧码作废。10 分钟自动过期。
- **连接设置**：修改电脑名称、服务端口、界面语言、开机自启；显示数据目录与实际路径。修改端口后，手机端需要重新填写新地址/端口（旧令牌仍有效，但手机会先连旧端口而显示离线/重试）。
- **日志**：打开日志对话框查看 `app.log` / `server.log` / `clipboard.log`，并可打开日志文件夹。
- **托盘**：安装版（Medium）在任务栏 `^` 隐藏区显示托盘图标，右键可打开/同步/暂停/查看日志/退出。点窗口右上角 X 会弹选择框：**最小化到任务栏（默认）** / 最小化到托盘 / 退出程序 / 取消（完整性不足或未知时没有托盘选项）。再次双击安装路径的 `LanClip.exe` 会唤起已有窗口。旧 `dist` 便携版在 Low 树下运行没有托盘图标，仅用于构建/回滚。
- **开机自启**：在「连接设置」勾选「开机时自动启动」，写入当前用户 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`，值为安装版 exe 路径 + `--minimized`。`--minimized` 启动保留任务栏按钮（最小化到任务栏）而不是隐藏；托盘图标若被系统接受也会出现。若系统策略禁止写注册表，设置页显示错误并写日志。安装器不修改既有 Run 键；本机当前无 LanClip 自启项，未实测自启。

## 3. 它如何工作

```
 Android 手机                                     Windows 电脑
 ┌──────────────────────┐  HTTP（局域网，明文）   ┌────────────────────────────┐
 │ 配对页（扫码/手输）    │ ─── POST /api/pair ───▶ │ Kestrel HTTP 服务 :8765     │
 │ MainActivity / 历史   │ ◀─ 长轮询 /api/clips ── │ 6 位码·令牌·限流·私网校验    │
 │ 剪贴板读写 + 图片压缩  │ ─── POST /api/clips ──▶ │ 历史/图片落盘 + WM_CLIPBOARDUPDATE │
 │ ClipImageProvider     │ ◀─ GET /api/media ──── │ 写回 Windows 剪贴板          │
 └──────────────────────┘                         └────────────────────────────┘
```

- 电脑端是唯一服务端；手机端只连电脑，不需要手机开服务。
- 手机→电脑：`POST /api/clips`（文字，或压缩后的图片 Base64），服务端保存历史并写入 Windows 剪贴板，然后返回；无需手机等轮询。
- 电脑→手机：电脑监听 `WM_CLIPBOARDUPDATE`，新文字/图片生成 Clip；手机在前台用长轮询 `GET /api/clips?after=<cursor>&wait=20` 实时取回。图片列表只给元数据，手机再带令牌下载 `/api/media/{id}`。
- 协议细节、错误码与字段定义见 [`docs/PROTOCOL.md`](docs/PROTOCOL.md)。
- 图片规范化：
  - 手机发出的图片统一压成 JPEG（质量约 88、最长边 ≤2560；有透明通道用 PNG），确保电脑能解码；
  - 电脑复制的图片在本地转成 PNG（透明优先）或大图 JPEG，并限制在 10 MiB 内；
  - 仅支持 `image/png`、`image/jpeg`（协议层校验魔数与真实解码）；其他格式请先转换。
- 限制：文字 ≤100,000 个 UTF-16 代码单元；单张图片 ≤10 MiB；历史保留最近 200 条；不支持文件/文件夹、富文本样式、HTML 或视频。

### 回环与隐私保护

- 电脑端写入自己的剪贴板时会记录「程序写入」时间窗与内容指纹，忽略系统触发的剪贴板事件，避免「手机发来 → 写回电脑 → 又被当成电脑复制 → 再发回手机」的回环。
- 连续收到按钮触发的系统剪贴板重复事件时，`dedupeLatest` 只保留一条；按卡片重新复制不会新增历史。
- 若剪贴板带有 `ExcludeClipboardContentFromMonitorProcessing` 或 `CanIncludeInClipboardHistory = 0` 等敏感标记（密码管理器常用），LanClip **跳过同步**，并在状态栏说明「检测到敏感剪贴板标记，已跳过同步」；日志只记决策，不记内容。
- Android 端读取手机剪贴板时同样检查 `ClipDescription` / Intent 的 `EXTRA_IS_SENSITIVE`（`android.content.extra.IS_SENSITIVE`）；命中则本地提示「剪贴板内容带敏感标记，已取消发送」，不读取正文、不解码图片、不上传、不暂存。系统分享内容若带该标记也跳过。
- 电脑复制图片/文字时优先取文字（Excel/Word 同时提供文字与位图时同步文字）；仅当剪贴板没有非空文字时才取图片。

## 4. 隐私与安全

### 4.1 我们做什么

- **没有云**：运行时不请求任何第三方服务器、不联网校验、无账号、无统计/埋点；手机只访问你输入的电脑局域网地址。Android 的第三方库（AndroidX、Material、zxing）只在构建期下载，运行时用于本地 UI/扫码。
- **只收局域网来源**：服务端拒绝非私网来源（回环、`10/8`、`172.16/12`、`192.168/16`、`169.254/16`、`100.64/10` 即 Tailscale/CGNAT，以及 IPv6 回环/链路本地/ULA）；公网来源返回 `403 forbidden_network`。因此即使误做端口映射，公网也打不进来。
- **配对码**：6 位十进制，600 秒有效；配对成功、手动更换或过期即轮换。同一来源 IP 连续失败 5 次后封禁 60 秒（内存限流；重启清零）。配对码不写日志。
- **令牌**：配对成功后发 256 位随机 Bearer Token；电脑端 `devices.json` 只保存其 SHA-256 哈希，不存明文；手机端保存在应用私有 `SharedPreferences`。所有剪辑、媒体下载、信息接口都要令牌。Token 不写日志。
- **无 CORS / 无网页端**：没有浏览器可访问的 UI 或 CORS 头，减少跨站读取面。
- **敏感剪贴板**：见上一节；密码管理器标记的内容不转发。
- **日志脱敏**：三个日志文件都不写剪贴板正文、图片数据、令牌、配对码；只写类型、长度、哈希前缀、设备名等元数据。
- **Android 备份关闭**：`allowBackup=false`，配对令牌与共享历史不进入系统备份。
- **数据只在本地**：电脑端历史在数据目录；手机端历史只在内存（重进重新拉取最新 50 条），媒体缓存在应用私有目录。

### 4.2 你需要知道的边界

- **当前版本在局域网内使用明文 HTTP**（无 TLS / 无端到端加密）。它能保证「不经过外网/云」，但同一 Wi-Fi/热点下能抓包的人仍可能看到剪贴板内容。**请只在你自己控制的家庭网络、个人热点下使用，不要在公共 Wi-Fi、酒店/咖啡馆网络或你信任不了的局域网使用。**
- 配对码只有 6 位，虽然有 10 分钟轮换与 5 次失败限流，但局域网内攻击者在有效窗口内仍可能暴力尝试；配对完成后请确认电脑端「已配对设备」里出现的是你的手机。发现不对，换配对码/重启并检查数据目录。
- 电脑端 `history.json` 与 `media/` 里的历史是**未加密**保存的；能访问你 Windows 账户的人可以读到。敏感内容请及时点「清空历史」。Windows 端不保存到云。
- Android 端为了让其它 App 粘贴图片，`ClipImageProvider` 被导出且 `grantUriPermissions=true`；图片 URI 位于应用私有目录，文件名随机、只读，但同设备上知道完整 URI 的 App 可能读到该缓存图片。共享历史缓存会在应用数据清理时删除。详见 [`android/README.md`](android/README.md) 的安全取舍说明。
- 手机端没有后台服务/通知；剪贴板只在应用前台读/写，锁屏或切走后不会自动发送/接收。
- Windows 端默认以普通用户（Medium）运行，**不需要管理员权限/UAC**；安装到 `%LOCALAPPDATA%\Programs\LanClip` 即为 Medium。不要通过改 myApps 的 Low 标签/ACL 或默认提权来绕过；防火墙规则仍需你手动用管理员脚本添加（会弹 UAC）。开机自启写入用户级 Run 键。
- 当前 APK 为 **debug 签名**，没有 release 签名与 R8 压缩；适合自用安装，不适合上架应用商店。Windows exe 没有商业代码签名，SmartScreen 可能提示「未知发布者」。

## 5. 语言开关

界面所有文案（含按钮、提示、错误、对话框、无障碍名称、Toast）统一来自项目根目录的词典：

- [`locale/zh.json`](locale/zh.json)（简体中文）
- [`locale/en.json`](locale/en.json)（English）

取词规则：`t(key)` / `t(key, args...)`，回退链为 **当前语言 → zh → key 原文**；缺 key 不崩、不空白。占位符是具名花括号，如 `{name}`、`{count}`、`{width}`、`{height}`、`{message}`，按名字替换（Windows 和 Android 各自实现了具名替换，不用 `string.Format` 的位置参数）。日期/时间/数字使用系统本地化格式（Windows `CultureInfo.CurrentCulture`；Android `DateFormat` 系统 Locale/12-24 小时制）。

**在哪里切换：**

- Windows 主界面右上角的语言按钮（显示当前语言，如「简体中文 ▾」，点击循环切换）；或「连接设置」→ 界面语言 → 保存并应用。选择写入 `settings.json`，重启保持。
- Android 配对页/主界面右上角的语言 chip；或「连接与设置」→ 界面语言。选择写入 `SharedPreferences` 并重建界面，重启保持。

**以后加英文/其它语言：**

1. 在 `locale/` 新增 `<code>.json`（可复制 `zh.json`），填入 `"_language_name": "…"`、`"_language_code": "<code>"`，并保持与 `zh.json` 相同的 key 和占位符集合（Android 有 `LocaleFilesTest` 会校验）。
2. 重新构建两端（Windows 的 `.csproj` 用通配符嵌入 `locale/*.json`；Android 的 assets 直接指向根 `locale/`）。无需改业务代码——语言下拉列表从词典文件动态发现。
3. 若只有部分翻译，缺失 key 会自动回退中文；建议补全后再上线。

## 6. 日志与排障（出问题后说「看日志」即可）

### Windows

默认位置：安装版为 `%LOCALAPPDATA%\LanClip\data\logs\`（本机 `C:\Users\zpw\AppData\Local\LanClip\data\logs\`）；便携版（如 `dist\LanClip-win-x64`）为 exe 同目录的 `data\logs`；旧便携数据保留在 `dist\LanClip-win-x64\data\logs\`。实际路径在「连接设置 → 数据与日志目录」和「日志」对话框顶部都会显示。

| 文件 | 记录什么 |
|---|---|
| `app.log` | 启动/退出、版本、数据目录、窗口位置、设置应用、端口切换、语言切换、托盘隐藏、开机自启失败、UI 未处理异常 |
| `server.log` | Kestrel 启停、端口、每个请求的方法/路径/状态码/耗时/来源 IP/设备名、配对码轮换（不记码）、配对尝试/成功/失败/限流、收到手机 Clip 元数据、写入剪贴板结果 |
| `clipboard.log` | 剪贴板监听注册、收到剪贴板更新、程序写入保护窗口、回环/指纹忽略、敏感标记跳过、去重、编码失败/过大、写入剪贴板结果 |

- 格式：`2026-12-17 12:34:56.789 [INFO] 消息`（`WARN`/`ERROR` 同级），UTF-8；单文件 2 MB，滚动保留 1 份 `.log.1`。写日志失败不影响主流程。
- 不记录：剪贴板正文、图片二进制/Base64、Authorization 头、Token、完整配对码。异常会写入 `ERROR` 行与堆栈；界面状态栏/弹窗会显示失败摘要。
- 打开方式：主界面右上角「日志」按钮 → 可看三个文件、刷新、打开日志文件夹；或设置页 → 数据与日志目录 → 打开目录。

### Android

路径：应用私有目录下的 `files/logs/app.log`、`net.log`（绝对路径在 App 的「日志」页会显示并可复制；不同 ROM 的实际路径由系统决定，通常类似 `/data/user/0/com.lanclip.app/files/logs/`）。

- `app.log`：启动/语言/配对（不含码与 token）/连接状态变化/发送与接收元数据/复制决策/异常。
- `net.log`：每个 HTTP 请求的方法、路径、状态码、耗时、字节数、重试序号与退避、IO/超时。
- 格式同上、UTF-8、2 MiB 滚动保留 1 份；不记正文、图片字节、token、请求/响应体。
- 查看：主界面右上角日志图标或「设置 → 运行日志」；可复制路径、刷新、把 `.log`/`.log.1` 尾部分享导出。出问题时把分享出来的日志给开发者/自己核对。

常见问题：

- **手机连不上**：确认在同一网络；用电脑端显示的地址与端口；运行防火墙脚本；确认不是访客 Wi-Fi/AP 隔离；手机与电脑不在不同热点/不同网段；Android 端重新扫码或手动输入（改端口后必须重填）。
- **扫码扫不出**：二维码包含 `lanclip://pair?...`；用 LanClip 内置扫码，不是微信/系统相机。相机权限被拒后可用手动输入。
- **点了发送没反应/提示剪贴板为空**：Android 部分 App 不把文字/图片写入系统剪贴板，或使用私有格式。改用「发送图片」选相册，或系统分享 → LanClip。
- **电脑复制了但手机没出现**：手机端需在前台，且已连接（状态不是「连接中断」）；看手机端离线横幅，或点刷新/立即重试；确认电脑端 `clipboard.log` 捕捉到了这次复制（密码管理器等敏感标记内容会被故意跳过）。
- **手机复制的图片在电脑粘贴不了**：确认发送时手机端有成功提示；电脑端历史出现「图片」条目后，服务端已写入剪贴板；某些远程桌面/虚拟机剪贴板会拦截图片，请在本机测试。电脑端只接受 PNG/JPEG。
- **端口被占用**：设置页改成其它端口并保存；手机端地址同步更新；防火墙脚本用 `-Port` 重跑。
- **关闭窗口后不见了 / 双击提示已经在运行**：0.1.3 安装版点 X 会弹「关闭 LanClip」选择框：最小化到任务栏（默认）/ 最小化到托盘 / 退出程序 / 取消；再次双击安装路径的 `LanClip.exe` 会唤起已有窗口。托盘图标通常在任务栏 `^` 隐藏区，可拖出来固定。旧 `dist` 便携版（Low 树）没有托盘，只是构建/回滚产物。

## 7. 验证范围与已知限制

### 已验证（0.1.3）

- **托盘根因 A/B**（阶段 1）：同一构建/SHA-256；A 在原 Low 树 → Low 4096、无托盘；B 在 `%LOCALAPPDATA%` 无 Low 标签目录 → Medium 8192、UIA 溢出区出现 `LanClip · 局域网剪贴板`，最小化/恢复/退出通过。详见 [`docs/windows-tray-ab-results.md`](docs/windows-tray-ab-results.md)。
- **完整性单测**：`tests/windows/IntegrityRidTests` **22/22**（4096 Low、8192 Medium、8448 按区间 Medium、12288 High、未知/失败、相等）。
- **安装/迁移模拟测试**：`tests/windows/test-install-migration.ps1` **26/26**（T1 干净安装+迁移/校验；T2 重复迁移拒绝；T3 非空目标不覆盖；T4 文件占用失败不半安装；T5 写入失败路径；T6 程序回滚）。
- **安装版 0.1.3 实测**：普通 `Process.Start` 无 UAC、无弹窗；进程 Medium 8192；`/api/ping`=0.1.3；加载 20 条历史/2 台设备/4 媒体；UIA 溢出区确认托盘图标；模拟 `TaskbarCreated` 重建后进程正常；X → 关闭框 → 最小化到托盘 → 再次启动恢复 → 退出，`process exit`、端口释放。
- **0.1.2 已修并保留**：61 个网络接口枚举移出 UI 线程（8 秒 74 次 `WM_NULL`，max 1ms，0 超时）；Android 38/38 JVM 单测、`PortraitCaptureActivity` 竖屏/关闭激光线、语言列表只列命名词典并去重；`deploy.ps1`/staging 构建、数据保留。
- **协议/QA**：`docs/PROTOCOL.md` v1；历史 QA 记录见 `tests/qa_report.md`；0.1.2 之前的 e2e 31/31 与 QA 17/17 记录仍可参考。

### 尚未验证 / 已知限制（0.1.3）

- **托盘右键菜单的像素外观与点击**：UIA 已确认溢出区图标存在，但未自动点开右键菜单；请目视确认一次。**真实 Explorer 重启未执行**（仅模拟 `TaskbarCreated`，需用户同意再做）。
- **没有真机/模拟器**：Android 的相机扫码（竖屏取景、去红线）、语言选择器覆盖安装后的显示、剪贴板 URI、第三方 App 粘贴图片等均未真机实测；只做了构建、38 个 JVM 单测、清单/dex 静态核对。无手机/摄像头。
- **自启**：安装器不改 Run 键；本机当前无 LanClip 自启项，自启/登录行为尚未实测。
- **安装版 `--minimized`/`--data-dir` 组合**：逻辑在便携副本测过（`--minimized` 保留任务栏按钮）；安装版默认数据由 marker 指向 `%LOCALAPPDATA%\LanClip\data`（已实测启动）；未逐项测安装版 `--minimized` 与自启。
- 旧 `dist\LanClip-win-x64` 在 Low 树下运行仍没有托盘（保留作构建产物/回滚）；0.1.2 便携程序已归档在 `%LOCALAPPDATA%\LanClip\backups\portable-app-0.1.2-20261217-215531`。**日常使用安装路径**。
- 安装器 `-Rollback` 只回退程序文件；数据回滚用旧数据/备份手工恢复（先备份现有 data，不要覆盖非空目标）。当前安装首次没有 previous install 备份；升级已有安装时会生成 `LanClip.rollback-*`。
- 手机端历史不落盘、敏感标记依赖应用/ROM 约定、无后台服务、明文 HTTP、无 release 签名、无自动更新、`auto_copy` 未实现等历史限制不变。
- 旧 `0.1.1/0.1.2` 的「管理员/UAC」解释已撤回；以 [`HANDOFF.md`](HANDOFF.md) 开头勘误与 [`docs/windows-tray-resolution.md`](docs/windows-tray-resolution.md) 为准。

## 8. 开发、构建与测试

### 环境

- Windows 10/11 x64；开发需 .NET 10 SDK（`C:\Users\zpw\.dotnet` 已安装）。
- Android 构建需 JDK 17+（本机 `C:\Android\jdk`）与 Android SDK（`C:\Android\Sdk`，平台 android-37.1 / build-tools 36 或 37）；仓库带 Gradle 8.13 wrapper。
- 直接运行 `dist\` 产物不需要装 .NET 或 Android SDK。

### 构建 / 部署

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip

# 一键重建并整理产物到 dist\：Windows 自包含发布（staging→替换）+ 复制 Android APK + README
powershell -ExecutionPolicy Bypass -File .\deploy.ps1

# 只重建 Windows 便携产物（默认自包含；先构建 staging 成功后才替换 dist）
powershell -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1

# 安装/升级到 %LOCALAPPDATA%\Programs\LanClip（普通权限、无 UAC）：
powershell -ExecutionPolicy Bypass -File .\scripts\install-windows.ps1 -MigrateData   # 首次+迁移旧 dist data
powershell -ExecutionPolicy Bypass -File .\scripts\install-windows.ps1                # 覆盖升级，不动数据
powershell -ExecutionPolicy Bypass -File .\scripts\install-windows.ps1 -Rollback      # 回滚程序文件

# 只重建 Android（assembleDebug + 38 个 JVM 单测）
cd .\android
powershell -ExecutionPolicy Bypass -File .\scripts\build-android.ps1
# 等价手动命令：$env:JAVA_HOME='C:\Android\jdk'; $env:ANDROID_HOME='C:\Android\Sdk'; .\gradlew.bat assembleDebug testDebugUnitTest

# 防火墙放行（需要管理员；脚本会自己请求 UAC）
powershell -ExecutionPolicy Bypass -File .\scripts\allow-firewall.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\allow-firewall.ps1 -Port 8765
```

`deploy.ps1` 参数：`-SkipWindowsBuild`（用现有发布版）、`-RebuildAndroid`（同时重建 APK）。默认若 APK 不存在会报错提示先构建；本次交付的产物已就绪。

> `scripts\build-windows.ps1` 先构建到 staging 成功后再替换 `dist\LanClip-win-x64`，并**保留同目录 `data`**（历史/图片/设备/设置/日志）；`deploy.ps1` 只发布构建产物，不安装、不改 `%LOCALAPPDATA%\LanClip\data`。真正安装/迁移用 `scripts\install-windows.ps1`；不要把 `dist` 便携版当作日常安装（Low 树无托盘）。

### 测试

- `tests/e2e_smoke.py`：对运行中的 Windows 端做真实 HTTP + 剪贴板往返测试（**31 项**：鉴权、配对、文字/图片、回显抑制、2 秒内真实复制、幂等、长轮询、媒体 ETag、10 万 CJK 响应大小、截断图片拒绝、错误码等）。运行前需在数据目录放/写入当前配对码到 `.tmp\paircode.txt`（界面上的 6 位数字；服务端每次配对成功会换码）。该测试会**修改 Windows 剪贴板**，只在测试桌面/已备份剪贴板时运行：
  ```powershell
  # 启动一个测试实例（独立数据目录/端口，不污染日常数据）
  .\dist\LanClip-win-x64\LanClip.exe --data-dir .\.tmp\data-test --port 18765   # 便携测试；Low 树无托盘
  # 把界面显示的配对码写入 .tmp\paircode.txt（6 位数字，不带空格）
  python .\tests\e2e_smoke.py --base-url http://127.0.0.1:18765 --pair-code-file .\.tmp\paircode.txt
  ```
- Android 单测：`cd android; .\gradlew.bat testDebugUnitTest`（38 个测试；可用 `android\scripts\build-android.ps1` 一并运行）。
- 独立 QA 报告见 [`tests/qa_report.md`](tests/qa_report.md)。
- Windows 托盘/完整性/安装测试：`dotnet run --project tests\windows\IntegrityRidTests.csproj -c Release`（22 项）；`powershell -File tests\windows\test-install-migration.ps1 -SourceDir dist\LanClip-win-x64`（T1–T6 26 项，只在 `%LOCALAPPDATA%\LanClipTrayAB\migtest` 模拟，不碰真实数据）。
- 源码审计提示：Windows 端 `windows/` 可 `dotnet build`；测试数据使用 `--data-dir` 隔离。安装版（含 `lanclip-installed.flag`）默认数据是 `%LOCALAPPDATA%\LanClip\data`；便携版默认是 exe 旁 `data\`；显式 `--data-dir` 最高优先。

### 目录结构

```
lanclip/
├─ deploy.ps1                    # 一键发布：Windows + APK + 文档到 dist/
├─ README.md
├─ locale/                       # 唯一共享词典：zh.json / en.json（加语言只加文件）
├─ docs/
│  ├─ PROTOCOL.md               # LAN API v1 唯一协议约定
│  └─ screenshots/              # Windows 界面截图
├─ scripts/
│  ├─ build-windows.ps1
│  ├─ allow-firewall.ps1
│  └─ make_icon.py              # 生成应用图标（Pillow，仅开发用）
├─ windows/
│  ├─ LanClip.Windows.csproj
│  ├─ Program.cs
│  ├─ Core/                     # 设置、日志、L10n、历史/设备/配对、Kestrel 服务
│  ├─ Services/                 # 剪贴板、图片编码、开机自启
│  ├─ UI/                       # 主窗体、卡片、设置/日志/确认对话框、主题
│  └─ Resources/app.ico
├─ android/
│  ├─ README.md                 # Android 详细说明（配对、图片、日志、安全取舍、构建）
│  ├─ app/src/main/java/com/lanclip/app/...
│  ├─ app/src/main/res/...
│  ├─ app/src/test/java/...     # 38 个 JVM 单测
│  ├─ scripts/build-android.ps1
│  ├─ gradlew / gradlew.bat / gradle/wrapper/
│  └─ build/outputs/LanClip-android.apk
├─ tests/
│  ├─ e2e_smoke.py              # Windows 端真实 HTTP+剪贴板冒烟
│  ├─ qa_*.py                   # 独立 QA 脚本
│  └─ qa_report.md              # 独立 QA/安全审计结论
└─ dist/                        # 最终可运行产物（deploy.ps1 生成，已被 .gitignore）
   ├─ LanClip-win-x64/          # 自包含 Windows 文件夹（LanClip.exe + 运行库 + data/）
   ├─ LanClip-android.apk
   ├─ README.md / allow-firewall.ps1
```

## 9. 后续可以加什么

按优先级/用户价值：

1. 真机走查并修复各 ROM 的相机/剪贴板 URI/相册兼容；补 release 签名。
2. 可选 Android 自定义输入法（IME）或快捷方式来实现「手机复制后自动到达电脑」；前台服务 + 通知来做电脑→手机的后台提醒（但仍不能在后台直接写剪贴板）。
3. TLS + 证书指纹/配对密钥校验，替代局域网明文 HTTP；支持 Tailscale/WireGuard 远程使用。
4. 文件传输、同步历史分页/删除、多电脑互连、设备管理（重命名/撤销令牌）。
5. 更细的设置（自启验证、端口自动发现/mDNS、二维码局域网发现）。

## 10. 第三方组件

- Windows：.NET 10 / WinForms / ASP.NET Core Kestrel（MIT，微软）；[QRCoder](https://github.com/codebude/QRCoder)（MIT）生成二维码。
- Android：AndroidX AppCompat / Material Components / RecyclerView / ExifInterface（Apache-2.0）；[ZXing Android Embedded](https://github.com/journeyapps/zxing-android-embedded)（Apache-2.0）用于扫码；`org.json` 为 Android 平台自带。
- 图标由 `scripts/make_icon.py` 使用 Pillow 生成（仅构建期工具）。

---

*LanClip 0.1.4 源码（Windows/Android；生产已安装仍 0.1.3，待复审后部署） · 协议 v1 · 只走局域网，数据在你自己手里。*
