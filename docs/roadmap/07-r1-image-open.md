# 剪贴板图片双击打开（Phase 07-R1 追加；Windows preview.3）

> 用户请求（2026-12-21）：“剪贴板上的图片我需要能双击打开”。
> 分支 `feature/phase07-app-shell`，基于 R1 交付 `e26a085`；**仅 Windows 剪贴板历史的图片卡片行为变更 + 共享 locale 键 + 预览版本号**；不改协议/历史/去重/监听/配对/文件页/Android UI；**未合并 main、未部署正式版、未进入 08**。
> 提交：`8ab920a`（功能/测试/locale）、`914c46b`（release bump preview.3 / Android code 8；含移除 build.gradle BOM 的修正；文档提交晚于构建，最终 HEAD 见交付回复/HANDOFF）。**构建源码 SHA `914c46b9dbd6e580c5cc3192d0cf592f05be2281`**。

## 1. 行为

- **双击图片卡片**（缩略图、标题或图片信息区域，排除右上“复制”芯片）：用 **Windows 默认图片查看器**打开这条历史的完整缓存原图（app 自己 `media\` 下的 PNG/JPEG）。不再只是复制。
- **单击图片卡片 / 单击“复制”芯片**：保持原行为——把该图片重新写入电脑剪贴板，**不打开查看器**。
- **双击文字卡片 / 双击“复制”芯片**：不打开任何查看器（文字仍是复制；复制芯片仍是复制；不改变既有语义）。
- 图片卡片信息行追加本地化提示 **“双击打开”**（英文 “Double-click to open”）；`PNG · 640 × 360 · 7 KB · 双击打开`。
- 键盘：选中图片后 **Ctrl+Enter** 打开默认查看器；Enter/Space 仍是复制（原有键盘行为不变）。
- 图片文件缺失（例如被清理）或打开失败：应用保持运行，不打开任何窗口，底部状态提示本地化错误（`图片文件不存在或已被清理` / `无法打开图片，请检查默认图片查看器`）；仅记录安全的分类结果，不记录正文/路径。
- 安全边界：只允许打开 `HistoryStore.TryGetMedia` 返回且经 `ImageOpenTarget.Resolve` 校验的 **已存在 PNG/JPEG 普通文件、且绝对路径严格位于本应用 media 目录内**；拒绝文字/非支持 MIME/缺失/目录/外部路径/`..` 穿越；不读/写系统剪贴板；不执行命令行字符串（`ProcessStartInfo.FileName = 校验后的绝对路径; UseShellExecute=true; Verb=open`）。
- **未变**：单条/批量同步、HTTP v1、历史排序/去重/幂等、剪贴板监听/回显、敏感内容规则、配对、设备、文件占位（无 8766/无文件凭据）；Android UI 未改（仅共享 locale 重新打包 + versionCode 8 对齐）。

## 2. 代码改动

| 文件 | 改动 |
|---|---|
| `windows/Core/ImageOpenTarget.cs`（新） | 纯函数 `Resolve(mediaDirectory, isImage, mime, candidatePath, out resolvedPath)`：仅 PNG/JPEG、存在、位于 media 目录内；返回 `Ok / NotImage / Missing / OutsideMediaDirectory / InvalidPath`。 |
| `windows/Core/HistoryStore.cs` | 新增只读 `MediaDirectory`（供校验用）；`TryGetMedia` 既有安全解析未改。 |
| `windows/Modules/Clipboard/ClipboardController.cs` | 新增 `ImageOpenStatus { Opened, NotImage, Missing, LaunchFailed }` 与 `OpenImageFromHistory(clip, out openedPath)`：解析→校验→`Process.Start(default viewer)`→无正文 telemetry `list_open seq=… result=ok|missing|unsafe_path|launch_failed`；异常只记类型/消息（不记路径/正文）；应用不退出。 |
| `windows/UI/Controls/ClipboardHistoryView.cs` | 构造多收 `onOpenImage`；`OnMouseDoubleClick`：左键、命中图片卡、且不在 `CopyRect` → 选中并调用 open；`OnKeyDown` Ctrl+Enter 对选中图片调用 open；信息行追加“双击打开”提示；`RunTestMouseSeam()` 仅测试 seam（见 §3）。 |
| `windows/UI/Pages/ClipboardPage.cs` | 接线 `OnOpenImageRequested` → controller；成功/缺失/启动失败分别显示 `windows.status.image_opened` / `windows.error.open_image_missing` / `windows.error.open_image_failed`；测试 seam 调度（仅 opt-in env）。 |
| `windows/Core/TestSeams.cs` | 新增仅测试用 `LANCLIP_TEST_SIMULATE_DOUBLE_CLICK=single|image|text|copy`（+ 可选 `_DELAY_MS` 0..15000）：在首个历史加载后按真实布局坐标调用真实 `OnMouseClick/OnMouseDoubleClick`；空/未知值完全禁用，正常环境不设。 |
| `locale/zh.json`、`locale/en.json` | +4 键：`windows.clipboard.image_open_hint`、`windows.status.image_opened`、`windows.error.open_image_missing`、`windows.error.open_image_failed`；428/428 keys、占位符 parity。 |
| `tests/windows/Program.cs`、`IntegrityRidTests.csproj` | 新增 11 条 `ImageOpenTarget` 单测（见 §3）。 |
| `tests/phase07/verify-image-open.ps1`（新）、`fixtures/image-open/synthetic.png`（新） | 5 模式安全 seam 验证脚本与合成测试图（640×360 抽象图，不含用户数据）。 |

## 3. 验证（最终 preview.3 交付 exe）

- **单测**：`IntegrityRidTests` **63/63 PASS**（原 52 + 新增 11：PNG/JPEG 正常解析；文字 clip、gif 拒绝；缺失；外部文件；`..` 穿越；目录；含 `..` 但规范化仍在 media 内可解析；null/非法路径安全拒绝）。
- **实际查看器打开（最终 delivery 解压 exe；隔离数据/端口；安全 seam `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` + telemetry）**：`tests/phase07/verify-image-open.ps1 -Artifact <final preview.3 dir> -RunId final1` → **5/5 PASS**（`.tmp/phase07/logs/image-open-final1/` 本地证据；无真实剪贴板/快照/旧程序）：
  1. `single`：图片卡单击 → `list_select via=click` + `list_copy seq=2 via=click`，无查看器窗口；`list_open` 无。
  2. `image`：图片卡双击 handler → `list_select via=double_click` → `list_open seq=2 result=ok` → **真实 Windows 默认图片查看器窗口** `c_5a17e0c0ffee0002.png`（Photos PID 与 app PID 不同）出现；仅关闭该查看器 PID；app 保持运行。
  3. `text`：文字卡双击 handler → 无 `list_open`、无查看器。
  4. `copy`：图片卡“复制”芯片双击 → 无 `list_open`、无查看器（复制手势不打开）。
  5. `missing`：应用加载图片后、延迟触发前删除 `media` 文件 → 双击 handler → `list_open seq=2 result=missing`、无查看器、app 仍运行。
- **安全门槛**：脚本默认（无 `-Artifact`）只输出 SKIP/guard 并退出 0，不启动任何程序；带 `-Artifact` 时在**任何模拟点击触发之前**先确认 app.log 已写 `test seams active: suppressOsClipboard=True; uiTelemetry=True` 且 clipboard.log 为 `clipboard format listener skipped`（否则中止）；全程 0 次 OS 剪贴板调用/无快照；不启动旧 0.1.4。
- **真实最终包截图**（安全 seam + 合成数据；PrintWindow 仅窗口内容；最终 preview.3 delivery 解压副本；`QA-PREVIEW3-PC`/手机A/B/合成图；无真实用户名/IP/令牌/桌面）：
  - `docs/roadmap/evidence/phase07-r1-image-open/windows/w1-clipboard-preview3.png`（1718×995；101,302 B；SHA-256 `AA4A1610C0A83A9C8D1125DA5F014AD798E8FC181CB88CCF1B2F7DABC0437DD7`）— 图片卡信息行可见 `PNG · 640 × 360 · 7 KB · 双击打开`，页脚 `预览版 0.2.0-preview.3`。
  - `.../w8-files-preview3.png`（1718×995；71,668 B；SHA-256 `4A1E99472D22E8749C379CBF2D4D5E3A23F8EC5EF38A7655652AF94B60257F4B`）— 文件占位未受本次改动影响。
  - 逐张 `read_image` 目视核对；旧 preview.2/R1 的 23 张截图保留不动。
- **构建**：`dotnet build windows\LanClip.Windows.csproj -c Release` → 0 warnings/0 errors；`scripts\build-windows.ps1` → 最终 ZIP 解压后 `LanClip.exe` 哈希与 ZIP 内一致（见 §4）。
- **Android 回归（无设备）**：仅共享 locale 新增 4 个 Windows key → 重新构建 `preview.3`/code 8；**16 类 113 例 JVM 全过**；`aapt2` 核对 package/versionCode 8/versionName 0.2.0-preview.3；assets `zh.json`（30,471 B `eab54626…`）与 `en.json`（30,550 B `545f77cd…`）和根 locale 逐字节一致（428/428）；Android 代码/UI 未改，无真机/模拟器项仍为未测。
- **测试宿主限制（如实）**：本后台自动化桌面上，向 owner-drawn 列表投递 `WM_LBUTTON*`/真实 `mouse_event` 未能可靠触发点击（`PostMessage` 对列表/导航均无事件；前台切换受阻），因此用 **opt-in `LANCLIP_TEST_SIMULATE_DOUBLE_CLICK`** 在真实布局坐标调用**同一个 `OnMouseDoubleClick/OnMouseClick` 处理函数**，并验证到真实默认查看器窗口打开与缺失路径。**物理鼠标双击未由自动化完成**；WinForms 标准 `OnMouseDoubleClick` 处理逻辑、命中区域、复制芯片排除、提示文案、查看器调用与错误路径均已验证。真实用户双击时第一次点击仍会按既有语义复制图片（同一图片，无害），随后双击打开默认查看器。
- **既有回归未重跑项**：R1-1 safe-defaults 30/30 与 R1-5 的 200 切换/托盘/互通等为上一 preview.2 构建证据；本次改变仅列表 image 双击/提示与新增测试 seam（正常不启用），未重跑完整 R1 矩阵；`verify-r1-1-safe-defaults.ps1` 的新脚本默认 SKIP 行为与本次新脚本一致。最终预览包以本报告 + `07-r1-rework-report.md` 为准。

## 4. 最终预览产物（preview.3；构建代码 `914c46b`；本地隔离，不提交/不部署）

| 产物 | 路径 | 大小 | 版本/身份 | SHA-256 |
|---|---|---|---|---|
| **Windows ZIP** | `C:\Users\zpw\AppData\Local\LanClipTrayAB\image-open\delivery\windows\LanClip-0.2.0-preview.3-win-x64.zip` | 61,872,894 B | 解压含 `LanClip-0.2.0-preview.3-win-x64\`（361 文件） | `CD1C7AC5D7B6FA06199226B5A2E401F08640A11F2BE82A9B299F134A56F31E8C` |
| Windows EXE | `...\image-open\delivery\windows\LanClip-0.2.0-preview.3-win-x64\LanClip.exe` | 230,400 B | FileVersion `0.2.0.3`；ProductVersion `0.2.0-preview.3+914c46b9dbd6e580c5cc3192d0cf592f05be2281` | `1692E0D7E42CAB02353BDED28AD68C47CAA5CE98C1B98ACC532D4D080F7F05FF` |
| Windows DLL | 同目录 `LanClip.dll` | 513,536 B | 同源 | `B9FEC4087D42FD64BF3AE24A1350DF1F1B0E0598DE71A3BCBE6B0B0906853445` |
| **Android APK** | `...\image-open\delivery\android\LanClip-android-0.2.0-preview.3.apk`（= `android\build\outputs\LanClip-android.apk`） | 7,280,445 B | versionCode **8** / `0.2.0-preview.3`；debug 签名同旧 | `7A02176463D9B7E4C79A2B83872D8C7E28A5F89801D83BC3D0B22A727FCFF69F` |

- ZIP 解压校验 exe 哈希一致；`verify-image-open` 在该最终解压目录上 5/5。
- 旧 preview.2 包保留在 `phase07-r1\delivery\`，已被 preview.3 取代；**Android 代码未改**，code 8 仅版本 + 共享 locale 重打包。
- 备注：preview.3 首次 release commit 的 `android/app/build.gradle` 被写成 UTF-8 BOM，Gradle 报 `Unexpected character '﻿' @ line 1`；已移除 BOM 并 amend 为 `914c46b`，随后 Windows/Android 均从该提交重新构建；最终哈希为上表。

## 5. 未做 / 限制 / 注意事项

- **未做**：Android 双击/双点打开图片（Android 端无“双击”惯例；本次只改 Windows；如你也要手机端，需另行实现 + 真机验证）；内置大图预览窗（当前用系统默认图片查看器，依赖 Windows 文件关联）；图片另存/编辑/旋转等；协议/历史/同步语义未变。
- 物理鼠标双击未自动化（见 §3）；自动化通过 handler seam + 真实默认查看器窗口验证；本机 PNG 关联为 Photos，实际打开出的是 Photos 窗口 `c_…png`，已只关闭该测试窗口（PID/标题匹配），未触碰其他窗口。
- 真实用户旧实例（preview.2）若仍在运行不会被热更新：需要关掉后启动 preview.3 解压目录的 exe。若你用的是 preview.2 便携目录，旧历史/图片在**旧解压目录的 `data\`**；关闭旧实例后，将该 `data` 文件夹复制到 preview.3 解压目录（或 `LanClip.exe --data-dir "<旧 data 完整路径>"`）即可沿用同一份历史/配对/图片；不要两个实例同时写同一 data 目录。本次未部署/未安装/未替换正式版；未触碰真实剪贴板/真实数据/配对/自启/ACL/防火墙。
- 真机/真实旧程序/旧→新升级等既有未测项保持未测；本次没有改变它们。
