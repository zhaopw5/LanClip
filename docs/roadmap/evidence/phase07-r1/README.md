# Phase 07-R1 最终 preview.2 实际截图（Windows；安全 seam + 合成数据）

> 这两张是**最终 preview.2 预览包**（构建代码 `0f33a5a83d47cb9a16287b6f4161a89e508a8d41`）解压后真实运行抓取的窗口内容，不是原型/旧图/模拟渲染。用于证明最终交付包确实包含新界面（Signal Paper，侧栏/文件占位/版本页脚）且 R1 改动后界面正常。**不是** R1-0 的 21 张历史截图（那些仍保留在 `../phase07/windows/`）。

## 身份与采集

- 最终 Windows ZIP：`%LOCALAPPDATA%\LanClipTrayAB\phase07-r1\delivery\windows\LanClip-0.2.0-preview.2-win-x64.zip`（61,868,167 B；SHA-256 `63FC1CC1B8BCBFBC287C4D768AB36FBE31829B30703EB99FFD13DB55881BA255`）。
- 解压后 `LanClip.exe` SHA-256 `7E4B0867343E354CB2911BA913D00605587A052CA7B96AD9922341A09353856B`（230,400 B；FileVersion 0.2.0.2；ProductVersion `0.2.0-preview.2+0f33a5a…`）；`LanClip.dll` SHA-256 `98A2F02C7674CB8693F2EF1103877CC3EBCFCEB87D369236888C6E6CFAE94B7B`（507,392 B）。
- 采集方式：最终交付解压目录的隔离副本 + 安全 seam（`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1`：不注册系统剪贴板监听/不调用 OS 剪贴板；**不读/写/恢复日常剪贴板、无快照**）；Win32 `PrintWindow` flag=2（真实 HWND 0x6B0844；非桌面截屏）；W1→UIA PostClick `nav-files`（稳定 AutomationId）→W8、“返回剪贴板”返回。
- 合成数据：`QA-PREVIEW2-PC`、手机A/B、4 条合成历史（中文/emoji/合成 640×360 抽象 PNG）；占位 tokenHash；无真实 IP、令牌、配对码、用户名、桌面内容。`clipboard.log` 有 `clipboard format listener skipped`；采集 runRoot 已清理；原始采集日志在本地 `.tmp/phase07/logs/capture-final-preview2.log`。
- 环境：Windows NT 10.0.26300.0 交互桌面，主屏 AppliedDPI 120（125%）；窗口 1718×995；日期 2026-12-19 17:37 为系统时钟。
- 逐张目视核对：W1 显示 4 条历史（中文/emoji/合成图）与侧栏/预览版本 `0.2.0-preview.2`；W8 显示文件占位（NOT YET AVAILABLE / 返回剪贴板 / 查看设备配对 / 未启用、无操作/无角标）。无裁切/错位/悬空底栏/旧版界面/假数据。

## 文件

| 文件 | 尺寸 | 大小 | SHA-256 |
|---|---|---|---|
| `windows/w1-clipboard-preview2.png` | 1718×995 | 101,124 B | `1DBDF04FD8170462CE68F682D6D03DDAF598B2B68ED6D0E8DA49A2D465718E3C` |
| `windows/w8-files-preview2.png` | 1718×995 | 71,752 B | `4D47262E7FA467A98FD0F00C80FF708A366877E4D94B4CB9D4267B60439C517D` |

## 证据边界

- 仅覆盖最终 preview.2 的 W1 剪贴板（4 条合成历史）与 W8 文件占位；不覆盖 W2 配对页、设置/日志/托盘/缩放/英文等——这些的 R1-0 真实截图仍见 `../phase07/windows/`（preview.1 新界面；R1 未改视觉设计，W2 已脱敏）。最终包未重拍 21 张全套。
- 截图是界面/最终包身份证据，不代替 R1-5 的功能/导航/稳定性测试（见 `../../07-regression-matrix.md` §11 最终 preview.2 冒烟 18 PASS/0 FAIL）。
- Android 最终 APK 无真机/模拟器 → **无真实截图**；不伪造。
