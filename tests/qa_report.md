# LanClip 独立 QA / 安全审计报告

- 审计人：qa-reviewer（独立于实现方，未修改任何源码 / locale / docs / android / windows / scripts；未 commit / push）
- 时间：2026-12-17 12:45 – 12:59（Asia/Shanghai）
- 对象：
  - QA 实例：`http://127.0.0.1:18766`，数据目录 `.tmp\qa-data`，`windows\bin\Debug\net10.0-windows\LanClip.exe`（**12:44:26 构建**）。审计中途按任务重启过一次（pid 12708，窗口已还原最小化），token / 历史 / 媒体 / 设备 / seq 均保留。
  - 修复复测对象：`dist\LanClip-win-x64\LanClip.exe`（**12:53:34 构建**，lead 在 12:52 左右合入的修复），独立实例 18769 / `.tmp\qa-data-new`。
  - Android：APK `android\build\outputs\LanClip-android.apk`（**12:40:28 构建**，8,436,791 B，SHA-256 `0C9AB9C8F676A1114D0608C911F9463D7E8ADF914A4FC452DCC3807BE203C27A`，与 `app\build\outputs\apk\debug\app-debug.apk` 一致）；源码为 12:53 的快照（lead / android-dev 在审计期间持续修复）；无真机 / 模拟器。
- 方式：黑盒 HTTP + 真实 Windows 剪贴板（WinForms `Clipboard` 与原生 Win32 两种写入器）+ 独立 scratch 实例的持久化/损坏/上限/轮转测试 + 对新 dist 构建的定点复测 + Android 源码/APK 静态审计 + JVM 单测结果核对 + README/PROTOCOL 对照。

> **Phase 05 更新（2026-12-18 18:50，0.1.4 源码/隔离构建，未部署）**：按远程复审修复 P1-01（build 回滚保留含数据新树）、P1-02（OutputDir 归属校验）、P2-01（安装器 marker `data-dir=` 与 AppPaths 统一自定义 DataDir）、P2-02（原生 TrayIconHost + `Shell_NotifyIconGetRect` 确认；失败/未确认恢复窗口、关闭框不提供托盘选项）、P3-01（断言括号与负向控制）及安装器回滚/重叠检查。隔离验证：RID+marker 单测 27/27、build 安全 23/23、安装/迁移/路径/回滚 50/50（T0–T9）、原生托盘 40/40（T1–T6）。Android 0.1.4（versionCode 5）重新对齐 286-key：7,217,628 B，SHA-256 `2FA693C8B03E2E065AE0487C190D1FFB2471532B571530C9A51F975581F4FCAC`，38/38；产物在 `android\build\outputs\LanClip-android.apk`，未复制到 dist。**生产仍为 0.1.3，真实数据未动。** 详见 `docs/windows-tray-phase05.md`。
>
> **历史：0.1.3 更新（2026-12-17 22:00）**：Windows 托盘根因已查明并修复——`myApps` 的 Low 标签被 `LanClip.exe` 继承 → Low 进程无法向 Medium 任务栏注册图标（**4096 Low / 8192 Medium / 12288 High**；0.1.2 曾误判为管理员问题，已撤回）。0.1.3 改用普通权限安装到 `%LOCALAPPDATA%\Programs\LanClip`（Medium）、数据迁移到 `%LOCALAPPDATA%\LanClip\data`，移除全部管理员/UAC 入口；新增 A/B 证据 `docs/windows-tray-ab-results.md`、最终结果 `docs/windows-tray-resolution.md`、RID 单测 22/22、安装/迁移模拟测试 26/26。Android 0.1.3 仅因 locale 对齐（285 key）重建：`versionCode=4 / versionName=0.1.3`，7,217,544 B，SHA-256 `A2D4F5919D3EF65AB7F5CA0F0C295BB28752A79AF54319A5D78891C19F066FA0`，38/38 JVM 单测；扫码竖屏/去红线与语言列表修复保留。本报告下文 Android 0.1.0/0.1.1/0.1.2 的旧哈希、旧 key 数与旧测试数为**历史记录**；当前交付以根 README、`CHANGELOG.md`、`docs/windows-tray-phase05.md` 与 `android/README.md` 的 0.1.4 小节为准。

> **最终状态补记（2026-12-17 12:58，最终事实）**
>
> - **P2 已全部关闭**：P2-1～P2-5 已在最终 dist 构建（`dist\LanClip-win-x64`，Windows 12:55:47）上复测通过——我的 `tests/qa_reverify_fixes.py` 于 12:57:36 跑出 **17/17 PASS**（原生 Win32 写入 6/6 命中、0 missed；POST 返回后 570 ms 的 WinForms 复制被捕获；截断 PNG 全部 400；重启幂等 200；损坏 history 后 seq 高水位保留）。P2-6/P2-7 已由 Android 新源码（SensitiveContent / ApiLimits / LimitedReader）与 JVM 单测（8 类 37 例全过）修复，并进入 12:54:13 的新 APK；P2-8 已随 `deploy.ps1` 重新发布解决：`dist\LanClip-android.apk` 现存在，大小 8,436,791 B，SHA-256 `47618FD11B2451830E5726E384F9580CD3B17A7CE014BDBC4D2FA489A0D2BF4C`（`android\build\outputs\LanClip-android.apk` 同哈希）；根 README 与 `dist\README.md` 哈希一致（`EDB9E75E…`），已更新 APK 哈希、37 单测、e2e 31 项、QA 修复清单；`docs\screenshots\` 4 张截图齐全。
> - 下面 P2-1～P2-8 的**原始复现证据与时间线保留**（均发生在 12:44 旧 Debug 构建 / 12:40 旧 APK 上），并已逐项标注最终修复与复测结果。P2-5 的“新构建仍存在”是 12:53 中间构建的状态；lead 在 12:55 加入 120 ms×4 重读后，**最终 dist 已 17/17 通过**（见该节末尾）。
> - **QA 18766 的 12:44 旧 Debug 实例不再作为交付物**（数据 `.tmp\qa-data` 留作复核）；交付以 `dist\LanClip-win-x64` + `dist\LanClip-android.apk` 为准。

> **Lead 最终补记（2026-12-17 12:59，交付状态）**：P3-9 已关闭。locale 冻结后重跑 Android 构建（8,436,791 B，SHA-256 `F089994AF137A247844BC798E043B131E2ABBB832C1C64115F04ED862526560B`，8 类 37 单测通过），APK 内 `assets/zh.json` = `4de64130…`（18,511 B）、`assets/en.json` = `3bcc7d72…`（18,453 B），与根 `locale/` 逐字节一致；随后执行 `deploy.ps1` 更新 `dist\LanClip-android.apk` 与 README。下文凡出现 `47618FD1…`、assets 字节不一致或“P3-9 残留”的表述，均为 12:58 的历史记录，交付以本补记、P3-9 末尾的 Lead 补记及最终文件为准。
> - 唯一残留观察（P3-9，不影响 Android 功能）：新 APK 的 assets 与当前根 locale **key 一致（275/275）但字节不一致**——根 locale 在 APK 构建后 23 s（12:54:36）又改了 1 个 **Windows 专用**文案值 `windows.connect.address_hint`；见 P3-9。

## 一、结论

- **未发现 P0 / P1**（无远程无鉴权读取、无令牌/配对码/剪贴板正文入日志、无来源限制绕过、无越权媒体读取）。
- 共 **8 项 P2，最终全部关闭**：P2-1～P2-4 在旧构建复现、源码修复、最终 dist 复测通过；P2-5 在 12:53 中间构建仍复现、12:55 加入 120 ms×4 重读后最终 dist **17/17 通过**；P2-6/P2-7 由 Android 源码 + JVM 单测（37/37）修复并进入新 APK；P2-8 已由 `deploy.ps1` 发布新 APK 并更新 README 解决。另有 P3 观察项；唯一残留 P3-9 已由 lead 在 12:59 重建 APK 对齐根 locale 关闭，现无阻塞项。
- 认证授权、协议边界（100000/100001 UTF-16 字符、10 MiB 图片、16 MiB 请求体）、ETag/304、长轮询（超时/唤醒/并发/取消）、配对码轮换、5 次失败限流、敏感剪贴板标记（Windows）、回环抑制、日志脱敏、devices.json 仅存哈希、200 条历史上限、日志 2 MiB 轮转、持久化/损坏恢复，均在旧构建或新构建上实测通过（详见第三节）。

## 二、问题清单（按严重级别）

### P0（致命）— 无

### P1（严重）— 无

### P2（中）

#### P2-1【旧构建已复现；源码修复，新构建已复测通过】程序化写剪贴板后 2 秒内忽略**一切**剪贴板事件，用户真实复制被吞
- 位置：旧 `windows\Services\ClipboardService.cs`（12:44 构建）`OnClipboardUpdate` 先判断 `_suppressUntilTicks`（`BeginProgrammaticWrite()` 设 `now + 2000 ms`）再判断内容指纹。新源码已删除 `_suppressUntilTicks`，只保留 `_settingClipboard` 同步标志 + 15 秒内容指纹（现 `ClipboardService.cs:75-142`）。
- 证据（干净窗口，`tests/qa_clipboard_rerun.log` + `.tmp\qa-data\logs\clipboard.log`）：
  - 12:52:57.841 手机文字入历史 seq=73；12:52:58.117 `wrote text to PC clipboard ... seq=73`；
  - 12:52:58.526/529 两条 `ignore clipboard event inside programmatic-write guard window`——这是 WinForms/OLE 在 **POST 返回后 430 ms** 写入的真实用户复制（测试脚本已回读剪贴板确认内容），日志同时记录 `guard-ignore +4`，`after=73` 无任何新 clip；
  - 2 秒后再复制同一文本（12:53:01.764）正常成为 seq=74。
- 影响：手机写入后 2 秒内（例如收到内容后马上点复制/切窗口复制）用户新复制的内容被静默丢弃；`CopyUiText`（复制地址）同样触发该窗口。e2e 因每次 sleep 2.6s 未覆盖。
- 建议（已由 lead 实施）：去掉 2 秒一刀切窗口，仅用同步 `_settingClipboard` + 内容指纹；**新 dist 复测**：POST 返回后 375 ms 的 WinForms 复制被捕获、手机文本本身无回环（`qa_reverify_fixes.log`）。

#### P2-2【旧构建已复现；源码修复，新构建已复测通过】history.json 损坏后 seq 从 1 重置，破坏全局单调性
- 位置：旧 `windows\Core\HistoryStore.cs:106` `_nextSeq = 1`；新源码新增 `seq.txt` 高水位（`AppPaths.cs:39`，`HistoryStore.cs:45-135`，`ReadPersistedNextSeq`）。
- 证据（`tests/qa_persistence.log`，scratch 实例 18768）：创建至 latest=206 后停实例、写入截断的 history.json、重启 → `/api/info latestSeq=0`、保留 `history.json.broken`；新 POST 得到 `seq=1`（旧高水位 206 丢失）。旧构建日志仅 "history: load failed, starting empty"。
- 影响：历史损坏（如断电写坏）后 seq 回退；已持有大 cursor 的客户端虽会被 Android 的 `latestSeq < cursor → reload` 兜底，但协议承诺“seq 全局单调递增”失效；若旧客户端不做该兜底会一直空轮询。
- 修复复测（新 dist）：损坏后 `latestSeq=0`，新 clip `seq=旧高水位+1`（`seq.txt` 生效），日志 `sequence high-water mark preserved`（`qa_reverify_fixes.log` PASS）。

#### P2-3【旧构建已复现；源码修复，新构建已复测通过】clientId 幂等仅内存，重启后同 clientId 重试变 201 新 clip
- 位置：旧 `ClipServer.cs` 仅 `Dictionary _idempotency`；新源码从持久化 Clip 的 `clientId/deviceId` 重建幂等窗口（`ClipServer.cs:54-62`、`HistoryStore.cs:142/197`、`Models.cs`）。
- 证据（`tests/qa_persistence.log`）：重启前 `clientId=qa-persist-idem → 201 seq=4 id=c_aed5…`；重启后 10 分钟内重发同 clientId → **201 seq=6 id=c_8403…**（新 clip、再次写剪贴板）。与 PROTOCOL：“相同设备在 10 分钟内重复提交同一个 clientId 时，返回 200 与原来的 Clip，不重复写入历史/剪贴板”矛盾。
- 修复复测（新 dist）：重启后同 clientId → 200 且 clip id 与原 clip 一致（`qa_reverify_fixes.log` PASS）。

#### P2-4【旧构建已复现；源码修复，新构建已复测通过】截断 / 仅文件头的 PNG 被当作合法图片接受并写入历史与剪贴板
- 位置：旧 `windows\Services\ImageUtil.cs:60-73`（`validateImageData:false` + `new Bitmap(image)` 并未真正强制完整解码，注释“Force a real decode”不成立）；新源码 `TryValidateImage` + `ValidatePngStructure` + JPEG EOI + `ForceFullDecode`（`ImageUtil.cs:65-103/142-313`）。
- 证据（旧构建，`tests/qa_protocol_main.log` 与 `qa_probe_trunc.py`）：对 589 B 的有效 PNG，提交 50% 截断（294 B）、缺 IEND（577 B）、甚至 **100 B 仅签名+IHDR 无 IDAT** 均返回 **201** 并 `phone clip applied to PC clipboard`，`width=64 height=48` 照填；40 B 才 400。clip seq=43/44/45 即此。协议写“无法解码的图片：400 bad_request”。
- 修复复测（新 dist）：100 B 仅 IHDR、50% 截断、缺 IEND 全部 400；有效 PNG/JPEG 仍 201（`qa_reverify_fixes.log` PASS）。

#### P2-5【旧构建与 12:53 中间构建复现；12:55 修复，最终 dist 复测通过】剪贴板更新在“内容尚未就绪”时到达 → 读到空即丢弃，无延迟重试
- 位置：新 `windows\Services\ClipboardService.cs:135`：`TryReadClipboard` 返回“无文字无图片”时只打日志 `clipboard update contains neither text nor an image; ignored` 就结束。
- 证据：
  - 旧构建主跑 12:50:36.536 与 12:50:42.386 两次该日志；原生 Win32 写入探针（`qa_probe_clip.py`）6 次丢 1 次；
  - **新 dist 构建**（`qa_reverify_fixes.py`，18769）：原生 `OpenClipboard+EmptyClipboard+SetClipboardData` 写 6 次仍丢 1 次，clipboard.log 出现 1 次 `contains neither text nor an image`；同批 WinForms/OLE 写入全中。
- 影响：部分非 OLE 写入器 / 剪贴板工具在 `EmptyClipboard` 时即触发 `WM_CLIPBOARDUPDATE`，监听器可能在 `SetClipboardData` 之前读取（空）并永久漏掉这次复制；用户在快速连续复制时也可能偶发丢内容（1/6 量级）。
- 建议：读到“无文字无图片”时不要立刻放弃——用 UI 线程 `Timer`/`BeginInvoke` 延迟后重读（限定次数，避免与真空白剪贴板混淆）。
- **最终修复与复测**：lead 在 `ClipboardService.cs:25-38/157-160` 增加 120 ms 的 UI `Timer`，最多重读 4 次；我在**最终 dist（12:55:47 构建）**上重跑 `tests/qa_reverify_fixes.py`（12:57:36）：**17/17 PASS**，原生 Win32 写入 **6/6 命中、0 missed**，`contains neither text nor an image` 日志 0 次；同一轮 echo-race WinForms 复制（POST 后 570 ms）被捕获。lead 另报 `e2e_smoke.py` 31/31 通过。**P2-5 关闭**。

#### P2-6【旧 APK（0C9A…）存在；已随新 APK 4761… 修复，JVM 单测 + 静态核对通过（无真机）】Android 未检查 `EXTRA_IS_SENSITIVE`，密码管理器标记的手机剪贴板会被上传
- 位置：旧 `android\app\src\main\java\com\lanclip\app\ClipboardReader.java`（12:40 APK 中 `readPrimaryClip/fromClipData/fromIntent` 无任何敏感标记判断）；新源码已加 `SensitiveContent.java:14`（`android.content.extra.IS_SENSITIVE`）并在 `ClipboardReader.java:117/206/215/242/286/301`、`MainActivity.java:634/886` 拒绝发送，含分享 Intent 与嵌套 Intent；新增 `SensitiveContentTest`（2 例）。
- 证据：旧源码全仓 grep `IS_SENSITIVE|SensitiveContent` 0 命中；新源码命中并单测通过（test-results：`SensitiveContentTest tests=2 failures=0`）；旧 APK 12:40:28 早于源码 12:53（该时间点的缺口）；**新 APK 12:54:13（SHA-256 47618FD1…，8,436,791 B）已含新类**（`classes*.dex` 由新版构建，`SensitiveContent`/`ApiLimits`/`LimitedReader` 进入源码与测试，37 例全过），`dist\LanClip-android.apk` 同哈希。
- 影响：用户在手机上从密码管理器复制的密码若被系统/应用标记为敏感，点“发送手机剪贴板”仍会被读取并上传到电脑历史（Windows 端本身会尊重标记，但手机端入口没有）。与 Windows 端 `IsSensitiveClipboard` 的隐私承诺不对称。
- 建议：仍建议后续真机验证系统敏感标记实际行为；文档已可补一句“Android 端已检查系统敏感标记”。

#### P2-7【旧代码/旧 APK 已复现；已随新 APK 4761… 修复（40 MiB 上限 + 服务端不转义），JVM 单测通过（无真机）】Android 响应上限 24 MiB 可被合法的一页 50 条大文本超限
- 位置：旧 `ApiClient.java:43` `MAX_JSON_BYTES = 24 MiB`；服务端旧构建对非 ASCII 用 `\uXXXX` 转义；`SyncController.java:40/219` 固定 `limit=50`。
- 证据：旧构建实测一条 10 万 UTF-16 单元的表情 clip 响应 **600,281 B**（原始 UTF-8 200,000 B）；中文 100k 同理 600,281 B。50 条 × ~600 KB ≈ 30 MB > 24 MiB（25,165,824 B）→ `readLimited` 抛 `BAD_RESPONSE`，`SyncController` 对 BAD_RESPONSE 按失败退避重试，**永远拉不下这一页**（历史中积累 ~42 条以上最大非 ASCII clip 即可触发）。旧注释“50 条最坏约 15 MiB”算错（忽略了转义 6 B/unit）。
- 修复：新源码 `ApiLimits.java:15` 改为 40 MiB（50×100k×6 B≈30 MB，留余量），`LimitedReader` 有界读取 + `LimitedReaderTest` 7 例；服务端新 `ClipServer.cs:32` `Encoder = JavaScriptEncoder.Create(UnicodeRanges.All)` 不再转义非 ASCII（旧构建 100k CJK 响应 600,281 B → 新构建 lead 的 e2e 实测 100k CJK 为 300 KB 级）；新 APK 4761… 已含 `ApiLimits`/`LimitedReader` 与 40 MiB 上限。**新构建 50 条大文本整页响应未由我单独动态复测**（依据源码、JVM 单测与 lead e2e 的 100k CJK 300 KB 证据；40 MiB 对 50×600 KB 已足够）。
- 建议：后续真机验证大页面；README/注释已同步。

#### P2-8【最终已解决】APK 过期且 `dist\LanClip-android.apk` 不存在
- 证据：
  - `README.md:22` 写 Android 安装包在 `dist\LanClip-android.apk`，并给出 SHA-256 `0C9A…`；**该文件不存在**（`Test-Path dist\LanClip-android.apk = False`）；
  - `android\build\outputs\LanClip-android.apk` 构建于 **12:40:28**，而根 `locale\zh.json`/`en.json` 于 **12:51:48/49** 修改，Android Java 源于 **12:52–12:53** 新增/修改（SensitiveContent、ApiLimits、LimitedReader、ClipboardReader、ApiClient、MainActivity）；
  - 解包 APK：`assets/zh.json` SHA-256 `483107fc…`、`assets/en.json` `7a15e06d…`；根 `locale` 现为 `44c37235…` / `e6b7a0b3…` → **不一致**（首个差异 key `windows.settings.network_body`，APK 仍是旧的“只放行专用网络”文案）。旧 APK 也**不含** P2-6/P2-7 修复。
  - README 第 7 节“28 个 JVM 单测”、Android README“6 个测试类 28 用例”已过期：当前 `test-results/testDebugUnitTest` 为 **8 类 37 例，0 failures/0 errors/0 skipped**（新增 `SensitiveContentTest` 2、`LimitedReaderTest` 7）。
- **最终状态（12:58 核对）**：新 APK 12:54:13 构建，SHA-256 `47618FD11B2451830E5726E384F9580CD3B17A7CE014BDBC4D2FA489A0D2BF4C`，8,436,791 B；`dist\LanClip-android.apk` **已存在且同哈希**；根 `README.md` 与 `dist\README.md` 完全一致（`EDB9E75E…`），已更新 APK 哈希、**37 个 JVM 单测 / 8 个测试类**、e2e **31 项**、QA 修复清单；`docs\screenshots\` 4 张（windows-main / english / logs / settings）存在且被 README 引用。APK assets 与根 locale 的 key 均为 **275/275**；**但字节不一致**（见 P3-9：仅 1 个 Windows 专用文案值在 12:54:36 被改，晚于 APK 构建）。**P2-8 关闭**（dist 缺失/旧哈希问题已解决；剩余哈希差异见 P3-9）。

### P3 / 观察项（不影响验收，建议记录或择机收紧）

1. **>16 MiB 请求体的 413 客户端可见性不稳定**：旧构建两次运行，一次得到 `413 {"ok":false,"error":"too_large"}`；另一次（12:50:15）服务端日志 `request rejected: POST /api/clips status=413` + `POST /api/clips -> 413 in 49ms`，但 urllib 端是连接重置（status=0）。Kestrel 在客户端仍在上传时提前 413 并关连接，属 HTTP 常见竞态；协议写“413 too_large（含请求体超限）”，流式客户端可能只看到网络错误。官方 Android 客户端已在发送前按 100k 字符 / 10 MiB 预检、base64 后 <16 MiB，因此实际不可达；可仅在文档注明，或小 body 场景无需改。
2. **协议宽松处（非漏洞）**：`clientId` 传数字 → 被当作未提供并 201；`limit=`（空值）→ 当默认值 200；`after > latestSeq` → 200 空列表、`cursor` 回显该未来值（`latestSeq` 更小）；`platform` 省略 → 默认 `android`（`ClipServer.cs:248`）；配对码校验先剥掉所有非数字（`PairingService.cs:54`，形如 `12-3456` 也会被接受——仅读码判断，未动态测）；路由对尾斜杠/大小写宽容（`/api/ping/`、`/api/PING` 均 200）；`HEAD /api/ping` → 405 + `Allow: GET`。均不影响安全，建议在 PROTOCOL 注明或收紧。
3. **配对限流与设备**：按来源 IP 5 次/60 s 封禁、内存态（重启清零，README 已写明）；仅验证了同机 LAN 源 IP 与 loopback 互相隔离 + 第 5 次即 429；**未等 60 s 验证自动解封**。无令牌过期/吊销/解绑 UI；`devices.json` 可无限增长。v1 可接受，建议列入已知限制。
4. **无 CORS / 未校验 Host**：预检 OPTIONS 返回 405 且无 `Access-Control-Allow-Origin`；无 `Server` 响应头；`/api/ping` 无需鉴权但浏览器读不到（无 CORS）。DNS rebinding 仍可让同源页面读到 ping 的 `serverName` 并尝试配对，但配对需 6 位码且失败限流、其余接口需 256 位 token；风险低，记录即可。
5. **Android `ClipImageProvider` 导出**：`AndroidManifest.xml:70-71` `exported=true`+`grantUriPermissions=true`，无调用方校验，但 `MediaStore.validateId` + canonical 父目录校验 + 随机 `c_<16hex>` 文件名，且 android README §4 明确说明“同设备知道完整 URI 的应用可读”的权衡；`allowBackup=false`、`usesCleartextTraffic=true` 均与设计一致，README §5 已说明明文 HTTP 风险。属已披露的接受风险。
6. **开机自启**：本环境里另一个实例的设置页出现“无法写入开机启动项：Requested registry access is not allowed.”——UI 可见并写日志（`AutoStart.SetEnabled` 抛错被 `ApplySettingsAsync` 捕获、不落盘），符合“不假装成功”；成功写入 `HKCU\...\Run` 并随登录启动**未验证**，README 已如实声明。静态核对值格式 `"<exe>" --minimized`，端口切换失败时回滚（`MainForm.cs:1360-1427`）逻辑正确。
7. **图片资源上限**：旧 60M 像素 → 新 40M 像素 + 强制全像素解码 + 10000 边长上限（`ImageUtil.cs:18/68/92`），单请求内存峰值下降；10 MiB 边界用“有效 PNG + IEND 后补零”实测：恰好 10,485,760 B → 201 且媒体字节完全一致；10,485,761 B → 413；`_idemGate` 串行化图片解码，限制了并发内存放大。
8. **配对码“连续失败 5 次”的计数**：第 5 次失败本身即返回 429（而非第 6 次），协议表述“连续失败 5 次后被限制”可接受；成功后清空该 IP 计数。另一条“旧码失效后再次用旧码”会计入失败次数，属合理。
9. **【已关闭，Lead 补记 12:59】新 APK 的 assets 与根 locale 字节不一致（P3-9）**：12:58 时的 APK（`47618FD1…`）`assets/zh.json` 为 `44c37235…`、`en.json` 为 `e6b7a0b3…`，与根 locale（`4de64130…` / `3bcc7d72…`）差 1 个 Windows 专用文案 `windows.connect.address_hint`。lead 于 12:59 冻结 locale 后重新执行 Android 构建，最终 APK SHA-256 `F089994AF137A247844BC798E043B131E2ABBB832C1C64115F04ED862526560B`（8,436,791 B，37 单测通过），实测 APK 内两个 JSON 与根 locale 逐字节一致（`4de64130…` / `3bcc7d72…`），并由 `deploy.ps1` 复制到 `dist\LanClip-android.apk`、同步更新 README。**关闭**；以下旧哈希仅作历史证据保留。

## 三、已通过项清单（实测）

### 配对 / 限流（`qa_protocol.py pair`：20/20；`pair2`：7/7）
- `/api/ping` 200、`app/protocol/version/serverName` 正确；loopback 与 LAN 地址（192.168.137.1）均可达。
- 错误配对载荷（空对象、缺 deviceName、49 字符、全空白、platform=ios、code 为数字、畸形 JSON）→ 400 `bad_request`，且**不消耗**当前配对码（随后正确码仍成功）。
- 正确码配对 → 200，64 位小写 hex token、`d_`+16 hex deviceId、protocol=1/version=0.1.0/serverName=ZPW；token 可访问 `/api/info`；`platform=ANDROID` 大小写宽容。
- 配对成功后**旧码立即失效**（400 invalid_code）；从窗口 UI 读到的新码可配对第二台设备（`pair2`）；新码单次有效；两 token 并存且设备不同；同 `clientId` 在两台设备各自生成新 clip、同设备重放 200 原 clip（设备作用域幂等）。
- 限流：LAN 源 IP 第 1–4 次错码 → 400 invalid_code，第 5 次 → 429 rate_limited，紧接再试仍 429；同刻 loopback 仍返回 invalid_code（按 IP 隔离），已认证 API 不受影响。
- 错误码/限流/配对尝试日志不含配对码（`code not logged`）。

### 鉴权 / 信息（主跑 148 PASS）
- `/api/info`：无头、空 Bearer、63/65 位、非 hex、错 token、Basic、token+后缀、仅 query token → 全部 401 `unauthorized`；`bearer` 小写、token 前后空白 → 200；响应无 token/tokenHash 字段。
- `/api/clips` GET/POST、`/api/media/{id}` 无 token / 错 token → 401；媒体无鉴权带 If-None-Match → 401（鉴权先于 304）。
- `/api/ping` 带/不带 token 均 200；未鉴权不泄露历史。

### 历史游标 / 分页
- 无 after → 最新 limit 条升序，cursor=最后一条，latestSeq=最大 seq；`after=0` → 从 seq=1 起；`after=X&limit=2` → 最小 2 条 `seq>X` 升序、cursor=第 2 条；用 cursor 续页；`after=latest` → 空、cursor=after、latestSeq=after。
- `limit=0/101/-1/abc/1.5`、`after=-1/abc/溢出`、`wait=-1/26/abc` → 400 bad_request；`limit=100` 可用。
- 3 条新 clip seq 严格 +1、createdAt 毫秒时间戳合理、id `c_[0-9a-f]{16}`、`chars` UTF-16、`size` UTF-8 字节、`sha256` 一致、source=phone、sourceName=deviceName。

### 文字边界
- 100000 ASCII → 201；100001 → 413 too_large；50000 个 😀（100000 UTF-16 单元）→ 201，chars=100000、size=200000；50001 个 → 413；100000 汉字 → 201 chars=100000 size=300000。
- 首尾空格、Tab、`\r\n`/`\n`/`\r` 混排原文保留，Windows 剪贴板读回一致（含 CRLF）。
- 空/缺失/错类型 text、未知 kind、缺 kind、`[]`、`null`、空 body、畸形 JSON、尾逗号 → 400；`\u` 转义正确解码。

### 图片 / 媒体
- 合法 PNG（64×48）→ 201（mime/width/height/size/sha256/source 正确）；JPEG（40×30）→ 201；`media` 字节与上传逐字节一致；Content-Type 正确；ETag=`"<sha256>"`；`Cache-Control: private, max-age=31536000, immutable`。
- If-None-Match：精确 / `W/` 弱 / `*` / 列表 → 304 且无 body 带 ETag；不匹配 → 200；Range 被忽略返回完整 200。
- 媒体 404：未知 id、合法形状未知 id、文字 clip id、路径穿越 `..%2f`、编码斜杠、大写 id、过短/过长 id、POST 媒体 → 405；DELETE 媒体 → 405。
- 400：空/缺/错类型 dataBase64、缺 mime、image/gif、image/svg+xml、`image/png; charset=x`、非法 base64、非图片字节、PNG 仅签名、JPEG 签名+垃圾、40 B PNG；声明 png 实际 jpeg → 按嗅探的 image/jpeg 存储（宽松但安全，非缺陷）。
- 大小：10 MiB 正好（padded PNG）→ 201，媒体原样回读；10 MiB+1 → 413；>16 MiB 请求体 → 服务端 413（客户端可能见连接重置，见 P3-1）；<16 MiB 但 >100k 字符 → 413（字符校验优先）。
- 未发现通过媒体接口读取非图片/历史外文件（`IsSafeClipId` 18 位 `c_`+hex；取媒体只查已入历史的 image clip）。

### 幂等
- 同 clientId 重放 → 200 同 id/seq、不增历史、不再写剪贴板；不同 payload 仍重放原 clip（协议语义）；不同 clientId → 201；64 字符 clientId 可用、65 字符 → 400；前后空白 trim 后匹配；失败请求不污染 clientId（紧接着有效 POST → 201）；非字符串 clientId 被当未提供（P3-2）。

### 长轮询
- `wait` 不带 after → 立即返回（<1 s）；`after=latest&wait=2` → 约 2.0 s 空、cursor=after；有待取内容时立即返回。
- 3 个并发 waiters 在 POST 后全部被唤醒（<3 s，实测约 0.8 s）；PC 剪贴板复制唤醒长轮询在干净窗口 PASS（1.16 s，seq 77；`qa_pc_wake_probe.log`）。
- 客户端中途断开（raw socket 关闭）→ 服务端记录 `GET /api/clips cancelled by client`，无异常堆栈，服务继续健康；之后请求正常。
- `after > latest` 的等待行为：按“无新内容”挂起至超时，返回 cursor=after（观察项）。

### HTTP 语义 / 安全响应头
- 未知路由 `/api/nope`、`/nope` → 404 JSON `not_found`；POST `/api/ping`、PUT/DELETE `/api/clips`、GET `/api/pair`、POST `/api/info` → 405 JSON `method_not_allowed`；JSON `Content-Type: application/json; charset=utf-8`；无 `Server` 头；OPTIONS 预检 405 且无 CORS 放行头；无网页 UI（XSS/HTML 注入面为零，全部 JSON）。

### 剪贴板同步与隐私（旧构建，干净窗口 `qa_clipboard_rerun.log` 9/10）
- **敏感标记**：`CanIncludeInClipboardHistory=0`（DWORD 0）→ 跳过（clipboard.log `skip sync — sensitive clipboard marker detected`）；`ExcludeClipboardContentFromMonitorProcessing` → 跳过；`CanIncludeInClipboardHistory=1` → 正常捕获；标记之后普通复制仍正常（监听未卡死）。标记由真实 Win32 格式写入（`SetClipboardData` 注册格式）。
- 回环：手机文字/图片写入剪贴板后 2.6 s 内无 `source=pc` 回显；PC 端重复复制同一内容不产生第二条（文本/图片去重）；PC 文字/图片自动捕获（source=pc、96×64 PNG、sha 一致）；同一图片连贴不重复。
- 长轮询唤醒见上；PC-wake 的首次失败已定位为 lead 12:50:21.86 并发写剪贴板（seq 53–55），非产品缺陷，干净窗口通过。
- **日志脱敏**：扫描 QA 全部 `*.log*`（当时约 6 万字节，现 142 KB）：无 token（含 token2）、无配对码（旧码/新码）、无测试正文哨兵 `[QA qa-…]`、无 `dataBase64`、无 `Bearer <值>`；三文件首行均为 `yyyy-MM-dd HH:mm:ss.fff [LEVEL]`。历史/正文仅以字符数、字节数、sha256 前 12 位、seq 记录。
- **存储**：`devices.json` 2 台设备，字段仅 `id,name,platform,tokenHash,pairedAt,lastSeenAt`；`tokenHash=sha256(token)`，全文不含 token 明文。

### 持久化 / 恢复 / 上限 / 日志轮转（scratch 18768，`qa_persistence.log` 30 通过；见修正说明）
- 启动前剪贴板内容不会自动上传（3.2 s 后历史为空、history.json 不含该文本）；重启前剪贴板同样不上传。
- 重启后 token 有效、`latestSeq` 保留、4 条 clip（含图片）顺序/字段/媒体字节完整；新 clip seq 继续 +1；200 条时重启后仍 200，新 clip seq=latest+1。
- 200 条上限：补到 201 条 → 保留 200 条、最旧被裁掉（此轮 oldest=2，因此前幂等重放多出 1 条；断言写法已修正）、history.json 长度 200 且 nextSeq 正确；prune 后 oldest==latest-199。
- 损坏 history.json：可启动、latestSeq=0、`.broken` 保留；旧构建 seq 重置为 1（P2-2），新构建 seq.txt 生效。
- 日志轮转：server.log 预填 2,096,? B（<2 MiB）后启动 → 轮转为 `server.log.1`（原大小不变）、新 `server.log` 重新开始、仅 1 份备份、格式正确；app/clipboard/server 三文件格式正确；scratch 日志无 token / 测试正文。
- QA 18766 重启（`qa_restart_qa.log` 9/9）：token、latestSeq、78→最新历史条数、媒体（含早期图片与 10 MiB 大图）、2 台设备全保留；启动不上传重启前剪贴板；新 clip seq=latest+1；启动日志带 dataDir/pid；当前 `latestSeq=118`。

### Android 静态 / 单测（当前源码；无真机）
- JVM：`test-results/testDebugUnitTest` 8 类 **37 例全过**（ClipTest 4、ImageMathTest 3、LimitedReaderTest 7、LocaleCatalogTest 7、LocaleFilesTest 3、LogStoreTest 5、PairLinkTest 6、SensitiveContentTest 2）；`gradlew testDebugUnitTest` BUILD SUCCESSFUL（12:48 时为 28 例，12:53 新增 2 类后 37 例）。
- APK badging：`com.lanclip.app` v0.1.0/1，minSdk 26、targetSdk 36；权限仅 INTERNET、CAMERA（+ androidx 自动 `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`）；apksigner V2：`CN=Android Debug`（SHA-256 `9699026f…`）；`assembleDebug` 成功；APK 与 app-debug 哈希一致。
- Manifest：`allowBackup=false`、`usesCleartextTraffic=true`、FileProvider `exported=false`、ClipImageProvider 只读+canonical 校验（权衡见 P3-5）；主界面/设置/日志等 Activity `exported=false`，仅配对/主界面及 SYSTEM 分享 intent-filter 导出。
- 协议一致性（源码走查）：端点/字段/401 清配对回配对页（`MainActivity.handleUnauthorized`）/protocol!=1 提示/长轮询 50 条+wait=20+40s 读超时/`latestSeq<cursor` 重载/幂等 clientId/UTF-16 `String.length()`/base64 无换行/图片转码后 ≤10 MiB/二维码 `lanclip://pair` 参数校验/`Date` 本地化；`ApiClient` 日志仅方法+路径+状态+耗时+字节，无 body/token/正文；`LogStore` 2 MiB 一轮转（单测）。
- 文案：Java 中无硬编码中文（正则扫描）；`LocaleCatalogTest/LocaleFilesTest` 校验 key/占位符/回退/两端一致；APK 的 assets 与旧 locale 一致、与当前 locale 不一致（P2-8）。
- Android README 如实声明“无真机/模拟器，UI/相机/剪贴板/第三方粘贴未验证”，暴露 provider 导出权衡、明文 HTTP、debug 签名、EXIF 等未验证项。

### README / 文档 / 脚本
- 根 `README.md` 已存在且覆盖：项目路径与产物、五步上手、运行/部署（`deploy.ps1`、`scripts\build-windows.ps1`、`android\scripts\build-android.ps1`、`allow-firewall.ps1`）、语言开关位置与新增语言步骤、日志路径/格式/轮转/排障、验证范围与已知限制（含无真机、明文 HTTP、历史未加密、开机自启未成功验证）、协议摘要、测试命令、目录结构。`docs/PROTOCOL.md` 与实现总体一致（除 P3-2 的宽松处）。截图 `docs/screenshots/windows-main.png` 存在。
- 文档滞后项（12:58 最终已由 lead 更新）：root README 与 `dist\README.md` 现均写 37 单测 / 8 测试类、e2e 31 项、新 APK 哈希 `4761…` 与 QA 修复清单，两者字节一致；Android README 已更新为 8 类 37 例。仅剩 P3-9 的 assets 字节哈希在 README 中“共享词典哈希核对”的措辞与当前实际有一处 Windows 文案差异。
- `scripts/allow-firewall.ps1`、`scripts/build-windows.ps1`、`deploy.ps1`、`.gitignore` 已就位（本次未改动；未实际执行部署/防火墙脚本）。

## 四、未验证 / 局限

- **无 Android 真机 / 模拟器**：所有 UI 渲染、点击、相机扫码、权限弹窗、分享、系统剪贴板读写、`EXTRA_IS_SENSITIVE` 实际生效、ContentProvider 跨应用粘贴、图片转码真实路径均**未经运行验证**；仅有 JVM 单测与源码走查。
- **公网来源 IP → 403** 未用真实公网源动态验证（本机只能从 loopback/LAN 发起）；仅核对了 `NetworkGuard.IsLocalOrPrivate` 的网段判断（10/8、172.16/12、192.168/16、169.254/16、100.64/10、127/8、::1、fe80::/10、fc00::/7 接受，其余拒绝）与 LAN/loopback 实测可用。
- 未等 60 s 验证配对限流自动解封；未测 600 s 配对码自然过期换码（只测了配对成功/旧码失效/手动新码）；未做真正的并发配对竞态（两请求同时用同一正确码）——代码在 `_gate` 锁内验证并轮换，判定为安全，但未动态压测。
- 未做 Windows 端 UI 交互自动化（设置换端口回滚、清空历史、托盘菜单、开机自启实际登录启动仅代码走查 + 观察 lead 的界面状态）；未验证 Windows 防火墙规则实际生效。
- “小尺寸超限”以外的 DoS/压力（如 200 条 × 10 MiB 图片磁盘占用、并发长连接数）未做；200 条上限仅按条数、无总字节上限（旧/新构建均如此），已记录为设计选择。
- 新 dist 构建的 Android 相关修复、服务端 `UnicodeRanges.All` 响应大小未逐一动态复测（依据源码 + JVM 单测 + 旧构建量化证据）；新 Release 的完整回归由 lead 负责。
- 本报告中的“当前”状态截至 2026-12-17 12:59；之后 lead/android-dev 若继续改动，请以重建后的复测为准。

## 五、复现脚本与产物（均在 `tests\qa_*`，未改 `e2e_smoke.py`）

| 文件 | 用途 |
|---|---|
| `qa_protocol.py` | 可复跑黑盒测试。`pair`（配对/轮换/限流，消耗当前码，限流只作用于 LAN 源 IP）→ 从 UI 读新码写 `tests\qa_newcode.txt` → `pair2` → `main` → 可选 `clipboard`。`--base-url`/`--lan-url`/`--pair-code-file` 可配。 |
| `qa_protocol_main.log` / `qa_clipboard_rerun.log` / `qa_pc_wake_probe.log` | 主跑（148 PASS / 8 FAIL，逐条归类见上）、干净窗口剪贴板重跑（9 PASS / 1 FAIL=P2-1）、PC-wake 隔离复测（PASS） |
| `qa_persistence.py` | 独立 scratch 实例 18768：启动不上传、重启、幂等跨重启、200 上限、损坏 history、日志轮转；`--only-qa` 只重启并验证 18766。`qa_persistence.log`、`qa_restart_qa.log` |
| `qa_reverify_fixes.py` | 对 **最终 dist 构建（12:55:47）** 在 18769 / `.tmp\qa-data-new` 定点复测：12:53 中间构建为 16 PASS / 1 FAIL（P2-5）；12:57:36 最终构建 **17/17 PASS**（原生写入 6/6）；`qa_reverify_fixes.log` |
| `qa_probe_clip.py` / `qa_probe_trunc.py` / `qa_probe_pcwake.py` | 旧构建探针：原生写入捕获率 5/6、截断 PNG 接受情况、清晰窗口 PC-wake |
| `qa_apk_locale/` / `qa_apk_locale_new/` | 分别从旧 APK（0C9A…）与新 APK（4761…）解出的 zh/en，用于 assets↔根 locale 对比；新 APK 与根 locale 仅 `windows.connect.address_hint` 一个 Windows 专用值不同（P3-9） |
| `qa_state.json` | **含 QA 实例的测试 token（非生产）**；不要提交/外传。`qa_newcode.txt` 已删除。日志与报告均不含 token/配对码/正文。 |

复跑示例（QA 18766 旧构建在跑、token 在 `qa_state.json` 时）：
```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip
python .\tests\qa_protocol.py clipboard          # 剪贴板专项（会改剪贴板；需独占窗口约 30 s）
python .\tests\qa_persistence.py                 # scratch 18768（会改剪贴板；约 2 分钟）
python .\tests\qa_persistence.py --only-qa       # 重启 18766 并验证持久化（会改剪贴板一次）
python .\tests\qa_reverify_fixes.py              # 需 dist 新构建；18769，会改剪贴板
```
首次从零复跑：`qa_protocol.py pair --pair-code-file .tmp\qa-paircode.txt` → 用 CUA 读 18766 窗口新码写入 `tests\qa_newcode.txt` → `qa_protocol.py pair2 --pair-code-file tests\qa_newcode.txt` → `qa_protocol.py main`。

## 六、给 lead 的修复清单 —— 最终收尾状态

1. ~~P2-5：`ClipboardService` 空读重试~~ → **已修**（120 ms×4 UI Timer；`ClipboardService.cs:25-38/157-160`）。最终 dist 独立复测 **17/17 PASS**（原生写入 6/6、0 missed、`contains neither text nor an image` 0 次）。**关闭**。
2. ~~P2-8：重建 APK、复制到 dist、更新 README 哈希/单测数~~ → **已完成**：`dist\LanClip-android.apk` SHA-256 `47618FD1…`（8,436,791 B）；根/`dist` README 一致，已更新哈希、37 单测、31 项 e2e、QA 修复清单；旧 APK 0C9A… 已被替换。**关闭**。
3. ~~18766 旧 Debug 实例~~ → **不再作为交付物**（数据 `.tmp\qa-data` 留作复核；最终交付为 `dist\LanClip-win-x64` + `dist\LanClip-android.apk`）。
4. ~~P3-9：locale 冻结后重跑 `assembleDebug`/`deploy.ps1` 对齐 assets 哈希~~ → **已完成（Lead，12:59）**：最终 APK SHA-256 `F089994AF137A247844BC798E043B131E2ABBB832C1C64115F04ED862526560B`；assets/zh `4de64130…`、assets/en `3bcc7d72…` 与根 locale 逐字节相同；`dist\LanClip-android.apk` 与 README 已同步。**关闭，无残留阻塞项。**

---

## 七、Lead 最终交付核对（2026-12-17 12:59）

- 最终 APK：`dist\LanClip-android.apk`，8,436,791 B，SHA-256 `F089994AF137A247844BC798E043B131E2ABBB832C1C64115F04ED862526560B`；同次构建 `android\build\outputs\LanClip-android.apk`；`assets/zh.json` = 根 `locale/zh.json` = `4de64130f946e8a5fed5540dee898a40189981b74b71587c29e82526a9042327`，`assets/en.json` = 根 `locale/en.json` = `3bcc7d7290921d491bcd7b3ab7aaa0c940365b27be3d0774d1905dd524d46348`；37 个 JVM 单测通过。
- 最终 Windows：`dist\LanClip-win-x64\LanClip.exe`（自包含发布，30+ 运行库文件；由 `deploy.ps1` 于 12:57 后重建）；最终构建上 `tests/qa_reverify_fixes.py` 17/17、`tests/e2e_smoke.py` 31/31 通过；部署后再次以 `--minimized` 启动并成功响应 `/api/ping`（协议 1 / 0.1.0）。
- README/README dist/allow-firewall 副本已同步；`tests/qa_state.json` 等测试凭据不纳入提交；旧 QA 18766 Debug 实例仅作复核，不作为交付。
- 结论：**P0=0、P1=0、P2=8 全部关闭、P3 无阻塞项**；真机 Android 验证仍是唯一重大未验证范围（见第四节）。
5. （遗留观察，非阻塞）P3-1（>16 MiB 流式上传 413 可能表现为连接重置）、P3-2（clientId 非字符串、`limit=` 空值、after>latest、platform 缺省、配对码去非数字等宽松点）可择机写入协议附注或收紧；P3-3～P3-6 为 v1 已披露/可接受的边界。
