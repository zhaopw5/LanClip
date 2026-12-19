# Phase 07 真实运行证据（Windows 实际截图；Android 无设备/模拟器）

> **这些是真实运行的新版 Windows 程序截图，不是 HTML 原型、设计稿 PNG、旧 0.1.4 界面或模拟渲染。**
> 旧版 0.1.4 截图、`docs/design/phase-06/ui/` 设计稿与 `negative-control/` 旧缺陷图均不作为本目录证据。

## 来源与构建

- 截图对象：新 Signal Paper Windows 预览版（`0.2.0-preview.1`，FileVersion `0.2.0.1`），隔离构建（未安装/未部署）：
  - 主构建目录：`%LOCALAPPDATA%\LanClipTrayAB\phase07\win-dev\artifact`（self-contained win-x64，361 文件，142,342,971 字节）。
  - 截图时构建（15:52）：`LanClip.exe` SHA-256 `BDFE45679566CB43DE5FE54EB9DF56D9259A841DDD12FEC48872F29FB5CDBE08`；`LanClip.dll` SHA-256 `AA95A6169F6ECCBC17AE8B81711E6EF5F45653ECEE2F19BA2DE1F2332E4B525B`。
  - 之后仅加入 `IsInputKey` 覆盖（列表/导航/链接键盘操作）；win-dev 最终构建（16:01）`LanClip.dll` SHA-256 `F3E47622D63FA3D603A2D5005EB0AC87FDB63488B9A0B366F51FFCFDE8D541AE`，界面像素未变；该构建已重跑托盘 HWND 33/33、托盘注册 41/41 与键盘测试。
  - **最终交付 ZIP**（`%LOCALAPPDATA%\LanClipTrayAB\phase07\delivery\windows\LanClip-0.2.0-preview.1-win-x64.zip`，SHA-256 `0AA2C7990A3131E04761F5F90A327813BAD0246FFF0F0FBFFC8218C923F23910`）由最终工作树重建：`LanClip.exe` SHA-256 `2FA6B215166E86B1E7810147AE45CCBDC764450312F6C320F42C008096FA9ECE`、`LanClip.dll` SHA-256 `961972A82CE1A7B64A46B19973DA9A86371ECC021AA501B1445A499EE5EEAC31`；ProductVersion `0.2.0-preview.1+2d439b7e467d8fa63ce6ee41cf43a56b6e043ce8`。差异来自构建时提交/程序集版本信息与后续 05-R4 跟进，界面代码/像素与截图一致；最终 exe 已实际解压启动并重跑托盘 HWND 33/33、托盘注册 41/41。**截图未在最终交付 exe 上重拍（仅键盘处理/程序集版本信息差异）**，此为如实记录的限制。
  - 构建源码起点：分支 `feature/phase07-app-shell`，基线 `d1887e4`（+05-R4 提交 `af46d65`/`6f67bb0`/`2d439b7` + 07 工作树）；截图构建 ProductVersion 为 `0.2.0-preview.1+d1887e4086545ecdaa3d973183925aa1d0b15833`，最终交付重建为 `0.2.0-preview.1+2d439b7…`。
- 运行环境：Windows NT 10.0.26300.0 交互桌面；主显示器物理 1920×1080、工作区 1920×1020、系统 AppliedDPI 120（125%）；第二显示器存在但应用起点在主显示器；未测试跨显示器 DPI 改变。
- 缩放取证：125% 为原生系统 DPI；100% / 150% 使用**仅测试用的应用内布局接缝** `LANCLIP_UI_SCALE=1.0 | 1.5`（字体与 `Theme.S` 同步缩放），**未修改系统 DPI**。真实窗口尺寸：125% 外框 1718×995 / client 1700×948；100% 外框 1378×871 / client 1360×824；150% 外框 1890×1007 / client 1882×952（受 1920×1020 工作区限制）。
- 合成数据：`演示-PC`、手机A/B、5 条合成剪贴板历史（中文/English/emoji + 程序生成的 1280×720 PNG），隔离数据目录 `...\phase07\win-dev\synthetic\data-main`；合成随机 token 仅存于 `...\synthetic\secrets\tokens.json`（不在仓库/日志/截图）；未使用真实用户历史/配对/令牌/设备。
- 取证工具：win-dev 用 Win32 `PrintWindow` / `CopyFromScreen` 抓取真实窗口；托盘菜单为真实托盘图标右键菜单裁剪（198×118）。脚本/原始清单/完整日志在 `%LOCALAPPDATA%\LanClipTrayAB\phase07\win-dev\`（本地，不入库）。

## 脱敏处理（入库 PNG 已处理；原始未脱敏文件仅在本地 `win-dev\screens\raw-originals\`，未提交）

- **W2 设备截图**（`w2-devices*.png`，5 张）：配对二维码、配对码数字、电脑地址（真实私有局域网 IP）均已**像素化遮挡**；QR 即使原图也只见证已退出进程的过期内存配对码（10 分钟 TTL 已过），但为避免任何真实 IP/编码入公开仓库，仍全部遮挡。配对卡片标题、配对码标签、地址标签、设备列表与其余界面保留；遮挡区域不含真实数据。
- **设置/日志截图**（`settings*.png`、`logs*.png`，6 张）：本地 Windows 用户名以实心色块遮挡（路径中显示为色块）；日志截图中不包含剪贴板正文/令牌/配对码（应用日志本就不记敏感值）。
- `w1-*`、`w8-*`、`tray-menu.png`：合成数据；无真实 IP/令牌/用户目录用户名。
- 已扫描入库证据/新增源码/日志无真实 token/私钥/签名材料；真实用户数据未读写。

## 文件清单（21 张，全部为实际 Windows 新版程序截图）

| 类别 | 文件 |
|---|---|
| 125% 原生（DPI 120） | `w1-clipboard.png`（已连接）、`w1-clipboard-disconnected.png`、`w1-clipboard-en.png`、`w2-devices.png`（未连接；已脱敏）、`w2-devices-connected.png`（已连接；已脱敏）、`w2-devices-en.png`（已脱敏）、`w8-files.png`、`w8-files-en.png`、`settings.png`、`logs.png` |
| 100%（测试缩放接缝） | `w1-clipboard-100.png`、`w2-devices-100.png`（已脱敏）、`w8-files-100.png`、`settings-100.png`、`logs-100.png` |
| 150%（测试缩放接缝） | `w1-clipboard-150.png`、`w2-devices-150.png`（已脱敏）、`w8-files-150.png`、`settings-150.png`、`logs-150.png` |
| 托盘 | `tray-menu.png`（真实托盘右键菜单） |

**Android：没有真机、没有模拟器/AVD（`adb devices` 为空，SDK 无 emulator 包）；没有真实 Android 截图。** 不用原型/设计稿/模拟渲染替代；Android 视觉/交互/相机/SAF/前后台/旋转/字体缩放/真机互通均标为未验证（见 [07-visual-comparison.md](../../07-visual-comparison.md)、[07-regression-matrix.md](../../07-regression-matrix.md)）。Android 仅交付可构建 APK、JVM 单测 12 类 66 例、Lint 0 error 与静态/构建验证。

## 与设计稿的合理差异（摘要；详见 07-visual-comparison.md）

- Windows 保留原生标题栏/应用图标（阶段 11 才更换正式图标），未做原型自定义深色标题栏 chrome。
- W1：无文件邀请/最近传输/假文件/角标（阶段 07 无真实数据）；右栏为真实已配对设备 + 最新记录，不是原型“当前剪贴板”；历史为单个自绘滚动列表（UIA 为一个 List，非每卡按钮）。
- W2：真实二维码/配对码/本机地址（截图中已脱敏），无“演示占位”假码；无“重试连接”（v1 协议 PC 不能强制手机重连）；真实设备行支持解除配对（删除 token hash）。
- W8：仅关闭占位 + 返回剪贴板/查看设备配对；无发送/接收/进度/成功/文件端口详情。
- 设置/日志：保持模态对话框（Signal Paper 配色重绘），能力/入口与旧版一致；不是独立页。
- 字体按系统 DPI 构建一次；跨屏 DPI 变化未测。

## 证据边界

- 真实 Explorer 重启、真实鼠标左键点击托盘、真实 Android 设备互通、跨显示器 DPI 移动、断网/恢复、100 次页面往返/30 次托盘/10 次启停等未由本目录单独证明；见 07 回归矩阵与实际执行的 07-F 结果。
- 本目录 PNG 只是视觉/界面证据，不代替功能测试与协议测试。
