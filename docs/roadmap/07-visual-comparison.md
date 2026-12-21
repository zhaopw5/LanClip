> **preview.3 截图（剪贴板图片双击打开，2026-12-21）**：新增最终 preview.3 实际截图 `docs/roadmap/evidence/phase07-r1-image-open/windows/w1-clipboard-preview3.png`（1718×995；101,302 B；SHA-256 `AA4A1610…`；图片卡信息行显示 **`PNG · 640 × 360 · 7 KB · 双击打开`**，页脚预览版 0.2.0-preview.3）与 `w8-files-preview3.png`（占位未变；71,668 B；SHA-256 `4A1E9947…`）；合成数据（QA-PREVIEW3-PC/手机A/B/合成图），PrintWindow 仅窗口内容、安全 seam、无真实 IP/令牌/用户名/桌面；已目视核对（`evidence/phase07-r1-image-open/README.md`）。仅图片卡双击行为/提示变化，其余布局沿用；物理鼠标双击未自动化（见 `07-r1-image-open.md`）。**最新包为 preview.3；下方 21 张 preview.1 与 2 张 preview.2 为历史截图。**

> **Phase 07-R1 截图说明（2026-12-19）**：下方 21 张为 preview.1 R1-0 新界面真实截图（`docs/roadmap/evidence/phase07/windows/`），视觉设计未在 R1 改变（R1-3 仅刷新合并/列表复用/UIA，W1/W2/W8 布局/配色不变）。**最终 preview.2（构建代码 `0f33a5a`）实际截图 2 张**已入 [`docs/roadmap/evidence/phase07-r1/windows/`](evidence/phase07-r1/README.md)：`w1-clipboard-preview2.png`（1718×995；101,124 B；SHA-256 `1DBDF04FD8170462CE68F682D6D03DDAF598B2B68ED6D0E8DA49A2D465718E3C`；合成 4 条历史/中文/emoji/合成图/预览版 0.2.0-preview.2）与 `w8-files-preview2.png`（1718×995；71,752 B；SHA-256 `4D47262E7FA467A98FD0F00C80FF708A366877E4D94B4CB9D4267B60439C517D`；文件占位）；最终包 EXE `7E4B0867…`/DLL `98A2F02C…`/ZIP `63FC1CC1…`；安全 seam + PrintWindow 真实窗口、合成数据、无真实 IP/令牌/用户名/桌面；已目视核对。**仅重拍 W1/W8；W2/设置/日志/缩放/英文沿用 R1-0 的 21 张（preview.1 同设计；W2 已脱敏）；Android 无真机无截图。** 最终包身份/SHA 见 `07-r1-rework-report.md` §6、矩阵 §11；R1 截图仍只来自真实新程序，不用原型/旧图。下方对照表的布局/差异结论沿用；R1 未重新设计 UI。

# Phase 07 视觉对照（真实新界面截图 vs W1/W2/W8/A1/A2/A8 设计参照）

> 状态（2026-12-19 16:20）：**Windows 真实新界面截图已采集/查看/脱敏并入库；Android 因无真机、无模拟器/AVD（`adb devices` 为空，SDK 无 emulator 包），没有真实 Android 截图，全部 Android 视觉/交互项标为“未验证（无设备/模拟器）”，不以原型/旧图/模拟渲染替代。** 07 预览版本待复审/用户验收，未部署、未进入 08。
>
> 证据目录：[`docs/roadmap/evidence/phase07/`](evidence/phase07/README.md)（21 张 Windows PNG；来源、合成数据、脱敏与限制见其 README）。
> 设计参照：`docs/design/phase-06/ui/windows-states/`、`android-states/`、`windows-board.png`、`android-board.png`（06-R3 修订版；F「双屏一线」方向）；`negative-control/` 只用于验证检查能发现旧缺陷，不作交付截图。旧 0.1.4 界面/截图仅作行为基线，不作视觉达标证据。

## 0. 取证身份（Windows）

- 构建：分支 `feature/phase07-app-shell`，起点 `d1887e4` + 05-R4 修复（`af46d65`/`6f67bb0`/`b90fea0`）+ 07-B/C 工作树；隔离自包含构建 `%LOCALAPPDATA%\LanClipTrayAB\phase07\win-dev\artifact`（361 文件，142,342,971 字节），未安装/未部署/未写 `dist`。
- 版本：`0.2.0-preview.1`，FileVersion `0.2.0.1`，ProductVersion `0.2.0-preview.1+d1887e4086545ecdaa3d973183925aa1d0b15833`。
- 截图时二进制：`LanClip.exe` SHA-256 `BDFE45679566CB43DE5FE54EB9DF56D9259A841DDD12FEC48872F29FB5CDBE08`；`LanClip.dll` SHA-256 `AA95A6169F6ECCBC17AE8B81711E6EF5F45653ECEE2F19BA2DE1F2332E4B525B`。之后仅加入 `IsInputKey` 键盘处理（列表/导航/链接）；win-dev 最终构建 DLL `F3E47622…` 已重跑托盘 33/33、41/41 与键盘测试；最终交付 ZIP（`04003A58…`）重建为 EXE `3E558186…` / DLL `87D94FFD…`（程序集版本信息/05-R4 跟进差异），已解压启动并重跑托盘 33/33、41/41。**界面像素未变、截图未在最终交付 exe 上重拍**（如实限制；见 evidence/phase07/README.md）。
- 环境：Windows NT 10.0.26300.0 交互桌面；主屏物理 1920×1080，工作区 1920×1020，AppliedDPI 120（125%）；125% 为原生 DPI，100%/150% 使用应用内测试接缝 `LANCLIP_UI_SCALE=1.0|1.5`（未改系统 DPI）；跨显示器 DPI 变化未测。
- 数据：全部合成（`演示-PC`、手机A/B、5 条历史含中文/English/emoji/生成 PNG）；token 仅在本地 `...\win-dev\synthetic\secrets`，不入库/日志/截图。
- 脱敏：W2 的二维码/配对码/真实私有 IP 已像素化遮挡；settings/logs 的本地用户名已色块遮挡；原图只在本地 `win-dev\screens\raw-originals\`，未提交。详见 [evidence/phase07/README.md](evidence/phase07/README.md)。

## 1. 必填对照表

| 平台与状态 | 设计参照 | 实际截图与环境（仓库相对路径） | 差异、原因及处理 |
|---|---|---|---|
| Windows 剪贴板（已连接） | W1 | `docs/roadmap/evidence/phase07/windows/w1-clipboard.png`（125%，1718×995，zh）；`w1-clipboard-en.png`（125%，en）；`w1-clipboard-100.png`（1378×871）；`w1-clipboard-150.png`（1890×1007）。合成 5 条历史（文字/中文/emoji/图片）。 | **合理差异**：保留原生 Windows 标题栏/应用图标（阶段 11 才换正式图标）；无文件邀请条/最近传输/“文件不会进入历史”chip（07 无真实文件数据，不放假数据、无角标）；右栏为真实“已配对设备 + 最新记录”，不是原型“当前剪贴板”；历史为单个自绘可滚动列表（UIA 一个 List 节点），非逐卡按钮；图片等比 fit 深色框。**缺陷检查**：深色侧栏贯穿全高（截图 995 高侧栏到底）；默认页=剪贴板；无错位/裁切/假数据；长文本换行、滚动可用（见回归/win-dev 手动验证）。 |
| Windows 设备（未连接） | W2 | `.../windows/w2-devices.png`（125%，zh，**QR/配对码/IP 已像素化脱敏**）。合成设备手机A/B（均离线）。 | **合理差异**：真实二维码/6 位码/本机地址（已脱敏）；无“演示占位”标签/假码；无“重试连接”（v1 下 PC 不能强制手机重连，避免误导）；真实设备行操作为“解除配对”并确认（删除 token hash）；“文件能力 未启用”来自 `TransferModule`；告警条反映真实宿主/在线状态。入图前已遮挡敏感区域。 |
| Windows 设备（已连接/已配对） | W2 | `.../windows/w2-devices-connected.png`（125%，zh，已脱敏）、`w2-devices-en.png`（125%，en，已脱敏）。连状态由合成 v1 客户端 `GET /api/info`（synthetic token，无剪贴板写入）产生真实 v1 `Authenticate` 在线状态。 | 同上；在线/离线、文件未启用、2 台已配对设备与 1 台在线真实反映状态；无假文件/假设备。 |
| Windows 文件占位 | W8 | `.../windows/w8-files.png`（125%，zh）、`w8-files-en.png`（en）、`w8-files-100.png`、`w8-files-150.png`。 | **合理差异**：仅关闭占位 + “返回剪贴板 / 查看设备配对”；无发送/接收/选择/进度/成功/角标/收件箱；无文件端口详情；侧栏“文件传输 未启用”保留；不创建 8766/文件任务/凭据。 |
| Windows 设置 | （外壳级） | `.../windows/settings.png`（768×802，125%）、`settings-100.png`（618×651）、`settings-150.png`（918×953）。模态对话框，Signal Paper 配色；用户名路径已色块遮挡。 | **合理差异**：保持旧设置能力与模态对话框形态（不是独立 shell 页）：PC 名/语言/端口/开机自启/数据目录/退出；重命名、改端口回滚、语言刷新、自启命令生成等保留；无删减能力。 |
| Windows 日志 | （外壳级） | `.../windows/logs.png`（1068×732，125%）、`logs-100.png`、`logs-150.png`。app.log/server.log/clipboard.log 真实日志；路径用户名已遮挡。 | 保留旧日志对话框能力（切换/刷新/打开目录/分享等）；内容为合成数据日志；日志不含剪贴板正文/令牌/配对码；无裁切。 |
| Windows 托盘菜单 | 现有托盘能力（05-R） | `.../windows/tray-menu.png`（198×118，真实托盘右键菜单裁剪）。 | 菜单仍为 打开 LanClip / 同步当前剪贴板 / 查看日志 / 退出；无文件邀请/角标/假文件项；托盘实现保留（独立 `TrayMessageWindow`，真实 Explorer 重启仍未测）。 |
| Windows 缩放 100% / 125% / 150% | W1/W2/W8 | 每档：`*-100.png`、原生 `*.png`、`*-150.png`（共 15 张：W1×3、W2×3 已脱敏、W8×3、settings×3、logs×3）。100% 外框 1378×871，125% 1718×995，150% 1890×1007（受 1920×1020 工作区限制）。 | 各档侧栏全高、内容不裁切、中英文可读；150% 下内容受工作区限制，窗口居中/最大尺寸约束；**测试接缝不是系统 DPI 修改**；跨显示器 DPI 改变/最小尺寸内缩放/系统最大化的系统级矩阵未完全实测（见回归矩阵）。无错位/裁切/悬空底栏/侧栏不满高。 |
| Android 剪贴板（已连接） | A1 | **未验证 / 无真实截图**：无真机、无模拟器/AVD（`adb devices` 空，SDK 无 emulator 包）。实现与构建见 `android/PHASE07-NOTES.md`、APK/JVM 66 测试；**没有可提交的真实 Android 截图**。 | 不以原型/设计稿/旧图替代；Android 真机渲染、点击、滚动、复制反馈、图片、insets、语言布局、字体缩放、旋转/重建均未实测。 |
| Android 未连接 | A2 | **未验证 / 无真实截图**（无设备/模拟器）。 | 扫码/手动/重连/离线真实状态/相机授权/insets 均未实测；JVM `ForegroundPolicy`/`ShellNavigation` 仅纯逻辑证据。 |
| Android 文件占位 | A8 | **未验证 / 无真实截图**（无设备/模拟器）。 | 代码/JVM `FilesPlaceholderStateTest` 4 例证明占位逻辑（无角标/无操作/关闭）；真实布局/底栏/返回键未实测。 |
| Android 设备页 | （07-E 设备） | **未验证 / 无真实截图**（无设备/模拟器）。 | 已实现单电脑/当前电脑/断开/重连/扫码/手填/语言/日志/设置入口；真机行为未测。 |
| Android 设置 / 日志 / 配对 | （07-E） | **未验证 / 无真实截图**（无设备/模拟器）。 | 旧 Activity 保留能力并重绘；相机扫码、SAF、语言重建、分享、日志导出未真机测。 |
| Android 旋转/重建、小屏/普通/大屏/字体缩放 | A1/A2/A8 | **未验证 / 无真实截图**（无设备/模拟器；纯布局检查不是真机截图）。 | 仅静态布局/资源与 JVM 单测；`android:configChanges`+竖屏锁定沿用旧行为；大屏/横屏/≥200% 字体未验证。 |

## 2. 已检查的缺陷与处理

1. **06-R3 总览板 CSS 缺陷**（历史）：已在前一轮修复；本轮设计参照使用修复后的板图，`negative-control/` 旧图不用于本文件。
2. **Windows 新界面**：win-dev 采集前后逐张 `read_image` 检查并修复过文本/裁切/焦点/键盘可达；最终 21 张由 root 复核文件存在、尺寸、内容类型与脱敏（W2 二维码/码/IP、用户名遮挡）；未发现错位/裁切/侧栏不到底/假数据。文字对比/settings/logs 模态属合理差异（已列）。
3. **Android**：无设备/模拟器，无法进行真实视觉缺陷检查；**不将未测项标为通过**。构建/Lint/JVM 通过不等于 UI 真机正确。
4. **脱敏**：W2 原图含本机私有 IP 与（已过期）真实二维码/配对码；入库前已像素化遮挡（root 16:17 处理并目检）；settings/logs 用户名已遮挡；未提交真实 token/私钥/签名材料。原图本地保留、不入库。

## 3. 未测 / 阻塞（明确）

- Android 全部真机/模拟器 UI、相机扫码、SAF、剪贴板系统交互、分享、前后台、旋转/重建、字体缩放、旧→新/新→旧/新→新互通：**无设备/模拟器**，未测；APK 与 JVM/Lint 结果为当前可交付证据。
- Windows：真实 Explorer 重启、真实鼠标左键托盘（UIA 与真实右键菜单已有）、断网/恢复、跨显示器 DPI 改变、系统级 100/125/150%（本轮用应用内测试接缝）、100 次页面往返/30 次托盘/10 次启停的完整新-build 压力矩阵（见 07 回归矩阵实际完成项/未测项）。
- 真实用户数据、正式安装版、正式自启/防火墙/ACL 均未触碰；正式版仍 0.1.3 旧界面。
