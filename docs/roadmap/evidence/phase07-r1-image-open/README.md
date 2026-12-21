# 剪贴板图片双击打开 — preview.3 最终包实际截图

> 从 **最终 preview.3 交付解压目录**（构建代码 `914c46b9dbd6e580c5cc3192d0cf592f05be2281`）用安全 seam（`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` + `LANCLIP_TEST_UI_TELEMETRY=1`；**不读/写/恢复系统剪贴板、无快照**）真实运行、Win32 PrintWindow 抓取的窗口内容；合成数据（`QA-PREVIEW3-PC`、手机A/B、4 条历史、合成 640×360 抽象图片），无真实用户名/设备名/IP/令牌/配对码/桌面内容；已逐张 `read_image` 目视核对。不是原型/旧图/模拟渲染。

- 最终 Windows ZIP：`%LOCALAPPDATA%\LanClipTrayAB\image-open\delivery\windows\LanClip-0.2.0-preview.3-win-x64.zip`（61,872,894 B；SHA-256 `CD1C7AC5D7B6FA06199226B5A2E401F08640A11F2BE82A9B299F134A56F31E8C`）。
- 最终 EXE：SHA-256 `1692E0D7E42CAB02353BDED28AD68C47CAA5CE98C1B98ACC532D4D080F7F05FF`（230,400 B；FileVersion `0.2.0.3`；ProductVersion `0.2.0-preview.3+914c46b…`）；DLL `B9FEC4087D42FD64BF3AE24A1350DF1F1B0E0598DE71A3BCBE6B0B0906853445`。
- 采集：隔离副本 + 合成数据；`capture.ps1` PrintWindow flag=2（真实主窗口 HWND，仅窗口内容，非桌面截屏）；W1 剪贴板 → UIA `nav-files` → W8 文件占位；`clipboard.log` 含 `clipboard format listener skipped`；采集 runRoot 已清理；原始采集日志 `.tmp/phase07/logs/`。

| 文件 | 尺寸 | 大小 | SHA-256 | 说明 |
|---|---|---|---|---|
| `windows/w1-clipboard-preview3.png` | 1718×995 | 101,302 B | `AA4A1610C0A83A9C8D1125DA5F014AD798E8FC181CB88CCF1B2F7DABC0437DD7` | W1 剪贴板：图片卡信息行显示 **`PNG · 640 × 360 · 7 KB · 双击打开`**；页脚 `预览版 0.2.0-preview.3`；4 条合成历史。 |
| `windows/w8-files-preview3.png` | 1718×995 | 71,668 B | `4A1E99472D22E8749C379CBF2D4D5E3A23F8EC5EF38A7655652AF94B60257F4B` | W8 文件占位：未受本次改动影响；无文件操作/无角标。 |

**证据边界**：截图证明最终包包含新提示与新版本；双击行为/缺失路径/查看器真实打开由 `tests/phase07/verify-image-open.ps1` 在最终解压目录上 5/5 验证（`docs/roadmap/07-r1-image-open.md` §3；`.tmp/phase07/logs/image-open-final1/` 本地）。实际默认查看器窗口未截图（Photos 应用窗口截图非本功能交付重点；已记录标题/PID）；物理鼠标双击未自动化（测试宿主限制与 handler seam 说明见报告 §3）。
