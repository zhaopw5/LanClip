# LanClip for Android

> **Phase 07-R1 预览（2026-12-21，开发分支 `feature/phase07-app-shell`）**：07-D/E 模块化 + Signal Paper 新界面；R1-2 修复旧分享跨电脑误发（pending 绑定 receiver+session；旧来源不明 pending 不自动发送；JVM 16 类 113 例）。**最新版本 `0.2.0-preview.3` / versionCode 8**（Android 代码/UI 相对 preview.2 未改；共享 locale 新增 4 个 Windows 图片打开键，共 428/428；重打包对齐）。最新 APK：`%LOCALAPPDATA%\LanClipTrayAB\image-open\delivery\android\LanClip-android-0.2.0-preview.3.apk`（= `android\build\outputs\LanClip-android.apk`；7,280,445 B；SHA-256 `7A02176463D9B7E4C79A2B83872D8C7E28A5F89801D83BC3D0B22A727FCFF69F`）。**无真机/模拟器：全部真机 UI/弹窗/相机/SAF/前后台/旋转/互通未验证；Android 无“双击打开图片”改动（本次仅 Windows）；未部署；降级旧 APK 前须清 pending。** 详见 `PHASE07-R1-2-EVIDENCE.md`、`PHASE07-NOTES.md`、`docs/roadmap/07-r1-image-open.md`、`07-regression-matrix.md`。本文以下旧章节保留为历史基线。

LanClip 的 Android 客户端：和同一局域网内（同一 Wi‑Fi / 热点）的电脑端直连，长轮询同步剪贴板历史和图片；手机可以把当前剪贴板文字/图片、相册图片或系统分享内容发送到电脑，把电脑内容复制到手机剪贴板。不经过云端，没有账号、没有埋点、没有统计。

- 包名 / applicationId：`com.lanclip.app`
- 应用名：LanClip
- 版本：预览 `0.2.0-preview.2`（versionCode 7；R1 预览；见顶部说明）；旧正式基线 0.1.4 / versionCode 5（历史）
- `minSdk 26`，`targetSdk 36`，`compileSdk 37.1`
- 技术栈：Java 17 + AndroidX AppCompat / Material 3 / RecyclerView / ExifInterface + 原生 `HttpURLConnection` + `org.json`；扫码用 `com.journeyapps:zxing-android-embedded:4.3.0`
- 协议唯一约定：[`../docs/PROTOCOL.md`](../docs/PROTOCOL.md)
- 共享词典（只读，单一真相）：[`../locale/zh.json`](../locale/zh.json)、[`../locale/en.json`](../locale/en.json)

> ⚠️ 验证范围：本机没有连接真机/模拟器（`adb devices` 为空），因此**所有 UI 与交互行为都没有经过真机运行验证**。已做的是：完整 `assembleDebug` 构建成功、JVM 单元测试、APK 内容/清单静态检查、代码走查。详见文末「自测记录」与「未验证项」。不要把本文档当作真机验收结论。

---

## 1. 构建

### 环境（本机已验证）

| 项 | 值 |
|---|---|
| 项目目录 | `C:\Users\zpw\Desktop\myApps\lanclip\android` |
| JDK | `C:\Android\jdk`（Temurin 21；JDK 17 也可） |
| Android SDK | `C:\Android\Sdk`（`platforms/android-37.1`、build-tools 36.0.0 / 37.0.0） |
| Gradle | 8.13（`gradlew.bat` 已随仓库提供，wrapper 指向官方 `gradle-8.13-bin.zip`） |
| AGP | 8.13.2（`com.android.application`） |

`compileSdk 37.1` 用 AGP 8.13.2 的新 DSL 指定：

```groovy
compileSdk {
    version = release(37) {
        minorApiLevel = 1
    }
}
```

`gradle.properties` 中设置了 `android.suppressUnsupportedCompileSdk=37.1`（AGP 8.13 官方兼容表最高 36.1，但本机只有 android-37.1 平台，实测可正常编译/打包）。如果以后换用 AGP 9.x，可改用其标准的 minor API 写法并移除 suppress 项。

### 一条命令（推荐）

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip\android
powershell -ExecutionPolicy Bypass -File .\scripts\build-android.ps1
```

脚本做三件事：设置 `JAVA_HOME=C:\Android\jdk`、`ANDROID_HOME/ANDROID_SDK_ROOT=C:\Android\Sdk`，然后执行 `gradlew.bat assembleDebug testDebugUnitTest`，最后校验产物。可选参数：

```powershell
.\scripts\build-android.ps1 -Clean          # 先 clean 再构建 + 单测
.\scripts\build-android.ps1 -SkipTests      # 只构建 APK
.\scripts\build-android.ps1 -JavaHome 'C:\Android\jdk17' -AndroidSdk 'C:\Android\Sdk'
```

### 手动命令

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip\android
$env:JAVA_HOME = 'C:\Android\jdk'
$env:ANDROID_HOME = 'C:\Android\Sdk'
$env:ANDROID_SDK_ROOT = 'C:\Android\Sdk'
.\gradlew.bat assembleDebug --console=plain
.\gradlew.bat testDebugUnitTest --console=plain
```

- 首次构建会下载 AGP / AndroidX / Material / zxing 等依赖（本机已有大部分缓存），并可能由 AGP 自动安装 **build-tools 35.0.0**（当前 `build.gradle` 未显式指定 buildToolsVersion，AGP 8.13.2 使用默认 35.0.0）。
- 如果 wrapper 因网络无法下载 Gradle，可用本机缓存：`C:\Users\zpw\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat -p . assembleDebug`（`scripts/build-android.ps1` 在 `gradlew.bat` 缺失时也会回退到它）。
- 也可以用 Android Studio 打开本目录；`local.properties` 未被跟踪，Studio 会自行生成。

### 构建产物

| 路径 | 说明 |
|---|---|
| `android/build/outputs/LanClip-android.apk` | **交付 APK**（`assembleDebug` 结束后由 `copyDebugApk` 任务自动复制，debug 签名） |
| `android/app/build/outputs/apk/debug/app-debug.apk` | AGP 原始 debug 输出 |

`copyDebugApk` 通过 `assembleDebug.finalizedBy(...)` 挂接，所以直接跑 `assembleDebug` 也会更新交付路径。

---

## 2. 功能

### 2.1 配对（`PairActivity`）

- 启动页：已配对自动跳到主界面；未配对显示配对页。
- **扫码**：扫描电脑端二维码 `lanclip://pair?host=&port=&code=&name=`。先申请 `CAMERA` 运行时权限（仅扫码需要；拒绝/无相机时回退手动并显示本地化提示），通过 zxing `ScanContract` 打开自定义 `PortraitCaptureActivity`（竖屏、关闭红色激光线），prompt 用 `android.pair.scan_hint`。扫码后回填地址与 6 位码并自动调用配对接口；二维码不合法显示 `android.pair.qr_invalid`。
- **手动**：地址支持 `192.168.137.1:8765`、`192.168.137.1`（默认 8765）、`http://host:port/`、`[IPv6]:port`；配对码必须 6 位数字。校验失败显示 `android.pair.invalid_input`。
- `POST /api/pair`，`deviceName` 取本地设备名（默认 `Build.MANUFACTURER + " " + Build.MODEL`，最多 48 字符），`platform=android`。
- 校验响应 `protocol == 1`；成功后保存 `token / deviceId / serverName / host / port` 到 `SharedPreferences("lanclip_prefs")`，跳转主界面。**配对码与 token 不写日志**。
- 错误映射：`invalid_code`→`android.pair.invalid_code`，`rate_limited`→`android.pair.rate_limited`，`forbidden_network`→`android.pair.not_lan`，协议不符→`android.pair.unsupported`，坏响应→`android.pair.bad_response`，网络/超时→`android.pair.network_error`，服务端 5xx→`error.server` 等。
- 文案、输入框 hint、helperText、语言按钮、错误全部来自 `I18n.t(key)`；没有写死中文/英文 UI 文案。

### 2.2 主界面与同步（`MainActivity` + `SyncController` + `ApiClient`）

- 进入前台（`onStart`）才开始同步，退到后台（`onStop`）立刻停止并断开长轮询；**没有前台服务、没有通知、没有后台剪贴板监听**。
- 启动/重连流程：`GET /api/info`（验证旧 token、协议版本、更新 serverName）→ `GET /api/clips?limit=50` 取最新 50 条（按 `seq` 倒序显示，最新在前）→ 循环 `GET /api/clips?after=<cursor>&limit=50&wait=20`，HTTP 读超时 40s。
- 一次返回满 50 条或 `latestSeq > cursor` 时继续立即拉取（下一轮 `after` 命中新内容时服务端立即返回，不会等满 20s）。
- 断线：指数退避 1s → 2s → 4s → 8s → 16s → 30s 封顶（1s→30s），状态栏显示「连接中断，正在重试…」+ 离线提示 + 「立即重试」按钮；离线横幅期间手动重试会跳过剩余等待并中止当前挂起请求。
- 服务端历史被重置（`latestSeq < cursor`）时自动重新加载快照。
- `401`：清空本地配对信息（保留未发送的 pending share），提示 `android.main.unauthorized`，回到配对页（`NEW_TASK | CLEAR_TASK`）。
- `protocol != 1`：停止同步并弹出 `error.protocol` 升级提示（不直接展示服务端 `message` 字段）。
- 手动刷新（状态条刷新图标）：重新取最新 50 条并替换列表。
- 新内容到来：停留在列表顶部时自动插入并保持顶部；用户已向下滚动时在底部显示「收到 N 条新内容」按钮，点击回到最新。已按 `id` 去重（自己刚发送的 clip 与长轮询返回不会重复）。
- 卡片顶部显示来源标签（`来自电脑` / `来自这台手机` / `来自 {name}`）、类型（文字/图片）与本地化时间；时间用 `android.text.format.DateFormat` 的系统 Locale 与 12/24 小时制格式化（不足 1 分钟显示 `common.now`），没有写死日期格式。
- 卡片正文最多 12 行，省略号截断；**复制时始终写完整原文**。
- 图片卡片：`GET /api/media/{id}` 带 `Authorization: Bearer` 下载到 `filesDir/media/<id>`，认证缩略图 LRU + 单飞去重；加载中显示进度，失败显示 `android.main.image_failed`，点按图片重试，卡片/复制按钮仍可触发复制（会重新拉取）。`android.main.image_meta` 显示宽高。
- **响应上限**：JSON 响应（`/api/pair`、`/api/info`、`GET /api/clips`、`POST /api/clips`）读取上限 **40 MiB**（原 24 MiB 可能小于「50 条 × 每条约 10 万字符」的最坏响应：旧服务端逐字符 Unicode 转义约 15 MB、新服务端非转义 UTF-8 更小，40 MiB 留足余量）；`/api/media/{id}` 单独保持 24 MiB。读取由纯 Java 的 `LimitedReader` 完成，按实际字节计数、恰好等于上限时接受、一旦越界立即停止读取并只保留已读数据。超限时写一条 `net.log` ERROR（`METHOD path -> status response exceeded client limit: limit=… B, read=… B, elapsed=… ms; aborted`），随后走常规 `BAD_RESPONSE` 路径并显示本地化文案（配对 `android.pair.bad_response`、发送 `error.bad_response`、同步离线横幅 + 自动重试、图片复制 `android.main.copy_image_failed`）；不会 OOM、不会崩溃、不展示原始响应。

### 2.3 复制到手机剪贴板

- 文字：`ClipData.newPlainText` + `ClipboardManager.setPrimaryClip`，Toast `android.main.copied`；失败 `android.main.copy_failed`。
- 图片：`ClipData.newUri("content://com.lanclip.app.clipimages/image/<clipId>")` + `setPrimaryClip`，URI 由自定义 `ClipImageProvider` 提供；详见 §4。
- 点击卡片、点击图片区域或点「复制」按钮都会复制；图片尚未下载时先显示 `android.main.image_loading` 并等待下载/缓存。
- 复制前会通过 `ContentResolver.openFileDescriptor(uri, "r")` 自检 URI 可读，再写入剪贴板；失败会 Toast `android.main.copy_image_failed` 并写 app.log。
- 复制决策只记录 `clip.id / kind / mode`，不记录内容。

### 2.4 发送手机内容到电脑

三个入口，全部走 `POST /api/clips`，带 `clientId`（`a` + 32 位十六进制随机串，≤64 字符，幂等键）：

1. **发送手机剪贴板**（读剪贴板只能在应用前台由用户点击触发）：
   - `ClipboardManager.getPrimaryClip()` 在点击时主线程读取；兼容 `ClipData.Item` 的 **text**、**content URI**、**Intent** 三种形态（Android 13+ 剪贴板可能是 URI 或 Intent）；Intent 里会看 `EXTRA_TEXT` / `EXTRA_STREAM` / `EXTRA_HTML_TEXT` / `data` / 内嵌 `ClipData`。
   - URI 类型为 `text/*` 时按 UTF-8 读文本；为 `image/*` 时按图片处理；类型未知/`*/*`/`application/octet-stream` 时嗅探前 8 字节 PNG/JPEG 魔数。
   - 反馈：空→`android.main.clipboard_empty`；不支持的剪贴板内容→`android.main.clipboard_unsupported`；系统拒绝/无权限→`android.main.clipboard_no_access`；**带系统敏感标记→`android.main.clipboard_sensitive`（不发送，见下）**；文本 >100000 UTF-16 字符→`android.main.clipboard_too_large`；图片处理/读取失败→`error.image_decode` 或 `android.main.clipboard_too_large`；网络/服务端错误走 `error.*`；均同时显示在按钮下方的反馈条并 Toast，且写 app.log/net.log。
2. **发送图片**（相册）：`ActivityResultContracts.OpenDocument`（`image/*`，SAF，不申请存储权限）→ 读取 → 压缩 → 发送；取消选择无提示。
3. **系统分享 `ACTION_SEND`**：`MainActivity` 声明接收 `text/plain` 与 `image/*`。已配对时直接发送（文字/`EXTRA_STREAM`/ClipData URI 均支持）；**未配对**时把文字或图片原始字节暂存到 `filesDir/pending/share_image.raw`（`Prefs` 记类型），提示 `android.pair.pending_share` 后进入配对页；配对成功回到主界面时自动发送（网络类/401 失败会恢复 pending，下次进入前台再试；内容过大/解码失败等本地错误不恢复）。`ACTION_SEND_MULTIPLE` 不支持（只取第一条的实际入口是单条 `ACTION_SEND`）。
- 401：清配对回配对页（待发送的 pending 会先恢复）；413/`too_large`→`error.too_large` 或图片专用文案；`unsupported_media`→`error.image_decode`；网络/超时→`error.network` / `error.timeout`；`bad_response`/`protocol`/`server` 均有本地化映射；失败同时写日志、显示反馈条并 Toast，**不静默失败**。
- 发送成功后把服务端返回的 clip 立即插入列表顶部（去重），显示 `android.main.sent_text` / `android.main.sent_image`。

**敏感剪贴板保护（`SensitiveContent` + `ClipboardReader`）**：在提取任何内容之前先检查系统敏感标记 `android.content.extra.IS_SENSITIVE`（密码管理器等会设置；API 33+ 的公开常量是 `ClipDescription.EXTRA_IS_SENSITIVE`，源码使用同值字符串常量以兼容 minSdk 26）。检查覆盖：

- `ClipData` 的 `ClipDescription.getExtras()`（整条剪贴板/分享 ClipData 的标记）——覆盖 **text / URI / Intent** 三种读取路径；
- 每个 `ClipData.Item` 的 `Intent` 的 extras（`intent.getExtras().getBoolean("android.content.extra.IS_SENSITIVE", false)` 语义）；
- Intent 自带 `ClipData` 的 description extras 及嵌套 Intent（深度上限 3，防异常循环）。

命中时返回 `Kind.SENSITIVE`：不读取、不解码、不上传、不入 pending、不复制 URI；主界面显示反馈条 + Toast `android.main.clipboard_sensitive`（"剪贴板内容带敏感标记，已取消发送" / "Sensitive clipboard content detected — not sent"）；`app.log` 仅写脱敏决策（`clipboard send skipped: sensitive flag set (EXTRA_IS_SENSITIVE); content not read, not uploaded, not logged`，分享/暂存分别为 `share received: sensitive flag set; content not read, not sent` / `pending share not stashed: sensitive flag set; content not read`），**不记录正文、类型、URI 或 Intent 内容**。`fromShareIntent` 也检查 Intent / ClipData 上的同名标记（系统分享无统一标记，属于额外防护）；未配对分享命中时不会暂存。纯函数 `SensitiveContent.isFlagSet` 有 JVM 单测（只有显式 truthy 值才拦截）。

### 2.5 设置（`SettingsActivity`）

- 当前连接：电脑名称、地址（可选中复制）、本地设备名编辑（1–48 字符，非空校验，`android.settings.saved` / `invalid_name`）。
- 界面语言：顶部 chip 与「界面语言」卡片（见 §5）。
- 运行日志入口 → `LogsActivity`。
- 关于/隐私说明（`android.settings.about_*`）。
- 「断开并更换电脑」：确认对话框 → 清空配对信息 → 回配对页（清空任务栈）。
- 版本页脚：`LanClip {version} · 协议 v{protocol}`。

### 2.6 日志（`LogsActivity` + `LogStore`）

- 入口：主界面右上角日志图标、设置页「运行日志」。
- 显示 `app.log` / `net.log` 的绝对路径（可点按或按钮复制，`android.logs.copied_path`）、尾部日志（每个文件最近 400 行 / 256 KB）、说明 `android.logs.note`、刷新、分享日志（`android.logs.share`）。
- 分享：`LogStore.buildExport` 把 `app.log.1 / app.log / net.log.1 / net.log` 的尾部写成一个 UTF-8 文本包到 `cacheDir/logs/lanclip-logs-<时间>.txt`，经 `FileProvider`（`com.lanclip.app.files`，`FLAG_GRANT_READ_URI_PERMISSION` + `ClipData`）交给系统分享面板；失败提示 `android.logs.share_failed`。

### 2.7 视觉

- 浅色现代风格：背景 `#F4F7FB`，品牌深蓝 `#14213D`，主蓝 `#2563EB`，青绿 `#0D9488`；Material 3 主题、18dp 圆角卡片、1dp 浅描边、胶囊标签、渐变配对页头部、手写矢量图标与自适应启动图标。
- 根布局通过 `Ui.applyEdgeToEdge` 处理状态栏/导航栏/刘海/输入法 insets（适配 targetSdk 35+ 强制 edge-to-edge）；浅色状态栏图标。
- 空状态、离线横幅、发送反馈条、错误文案、大按钮、可点按的复制按钮、新内容提示。
- 未做深色主题（任务允许不必强求）；强制浅色。
- 手机端所有页面（含扫码页）锁定竖屏：扫码用 `PortraitCaptureActivity`（`screenOrientation="portrait"`）替代 zxing 默认的 `sensorLandscape` `CaptureActivity`；Android 16 在 `sw≥600dp` 大屏上可能忽略该锁定，平板上未做专门布局适配。

### 2.8 图片处理（`ImageProcessor` / `ImageMath`）

- 输入：剪贴板 URI / 相册 SAF URI / 分享 `EXTRA_STREAM` / pending 文件；统一读成字节（上限 96 MiB，超出报「图片太大」）后交给 `BitmapFactory`。
- 先只解边界，再按 2 的幂做 `inSampleSize` 采样（解码后最长边 ≤ 3840，避免直接解超大原图 OOM；极大原图因此可能得到略小于 2560 的长边，例如 5000px → 2500px，始终 ≤2560）。
- 读取 EXIF 方向（`androidx.exifinterface.media.ExifInterface`）并旋转/翻转纠正；再等比缩放到最长边 ≤2560（不放大）。
- 逐像素检测 alpha：只要存在非不透明像素就编码为 PNG；否则 JPEG，质量 88。JPEG 若超过 10 MiB 依次降到 80/70/60；透明 PNG 超过 10 MiB 则按 0.75 比例逐次缩小重编码（最多 5 次），仍超限则报 `android.main.image_too_large`。任何成功结果都 ≤10 MiB 且 MIME 为 `image/jpeg` 或 `image/png`。
- EXIF 方向/透明检测/JPEG 质量/真实 Android Bitmap 编码路径**没有在真机上验证**；纯算术（采样倍率、缩放尺寸、魔数识别）有 JVM 单测。

---

## 3. 目录结构

```
android/
├─ build.gradle / settings.gradle / gradle.properties / .gitignore
├─ gradlew / gradlew.bat / gradle/wrapper/…         Gradle 8.13 wrapper
├─ scripts/build-android.ps1                         一条命令构建 + 单测
├─ app/build.gradle                                  模块配置；assets 直接指向 ../locale
├─ app/src/main/AndroidManifest.xml                  Activity / Provider / 权限 / 分享入口
├─ app/src/main/java/com/lanclip/app/
│  ├─ LanClipApp.java           Application：日志初始化、崩溃日志、i18n 预热
│  ├─ BaseActivity.java         预置 prefs/i18n、语言对话框、切换语言后 recreate
│  ├─ PairActivity.java         扫码/手动配对
│  ├─ MainActivity.java         状态、历史、发送、复制、分享、pending、401 处理
│  ├─ SettingsActivity.java     连接与设置
│  ├─ LogsActivity.java         日志查看/复制路径/分享
│  ├─ SyncController.java       长轮询 / 重连退避 / 刷新 / 停止
│  ├─ ApiClient.java            协议 v1 全部 HTTP 端点 + 错误映射（net.log）
│  ├─ ApiException.java         类型化错误
│  ├─ Clip.java                 数据模型（纯 Java，可单测）
│  ├─ PairLink.java             lanclip://pair 解析（纯 Java）
│  ├─ ServerAddress.java        地址/端口规范化与校验（纯 Java）
│  ├─ ImageProcessor.java       解码/EXIF 方向/缩放/透明检测/JPEG 88 或 PNG/10 MiB 上限
│  ├─ ImageMath.java            采样、缩放、魔数识别（纯 Java）
│  ├─ MediaStore.java           图片磁盘缓存 + 内存缩略图 LRU + 单飞下载
│  ├─ ClipImageProvider.java    剪贴板图片 ContentProvider（只读）
│  ├─ ClipboardReader.java      剪贴板 / 分享 Intent 解析（text、URI、Intent）
│  ├─ ClipAdapter.java          文字/图片两种卡片
│  ├─ LocaleCatalog.java        词典解析、回退链、占位符（纯 Java）
│  ├─ I18n.java                 从 assets 发现语言、运行时取词、持久化
│  ├─ Prefs.java                SharedPreferences：配对、设备名、语言、pending share
│  ├─ LogStore.java             2 MiB 轮转日志、尾部读取、导出（纯 Java）
│  ├─ TimeText.java             系统 Locale 时间格式
│  └─ Ui.java                   insets、Toast、dp
├─ app/src/main/res/            layout / drawable / values / xml
├─ app/src/test/java/com/lanclip/app/   JVM 单测（见 §8）
└─ build/outputs/LanClip-android.apk    交付 APK（构建生成）
```

`app/build.gradle` 中 `sourceSets.main.assets.srcDirs = [rootProject.file('../locale')]`：**APK 里的 `assets/zh.json`、`assets/en.json` 直接来自仓库根 `locale/`，没有第二份字典副本。**

---

## 4. 剪贴板图片 URI 方案

- Provider：`ClipImageProvider`，authority `com.lanclip.app.clipimages`，URI 形如 `content://com.lanclip.app.clipimages/image/<clipId>`。
- 清单声明：`android:exported="true"`、`android:grantUriPermissions="true"`，无读权限要求。
- `openFile` 只允许 `mode="r"`，路径必须通过 `[A-Za-z0-9_-]{1,80}` 的 id 校验并解析到 `filesDir/media/` 直接子文件（canonical path 校验，防目录穿越）；`ParcelFileDescriptor.open(..., MODE_READ_ONLY)`。
- `getType` 按文件头返回 `image/png` 或 `image/jpeg`（其它→`application/octet-stream`），供 `ClipData.newUri` 生成正确的 MIME。
- 复制时：先确认原图已缓存（`MediaStore.ensureFile`）→ `ContentResolver.openFileDescriptor` 自检 → `ClipData.newUri` → `ClipboardManager.setPrimaryClip`。
- 关于 `FLAG_GRANT_READ_URI_PERMISSION`：Android 的 `ClipboardManager.setPrimaryClip(ClipData)` 没有 Intent flags 参数；Uri 授权由系统剪贴板服务向粘贴方传播。本实现同时把 provider 设为**只读导出**，因此即使个别 ROM 不传播剪贴板 URI 授权，目标应用仍可通过该 URI 读取（ID 是服务端随机生成的 `c_<16 hex>`，文件只含用户自己同步过的图片）。日志分享 Intent 则显式使用了 `FLAG_GRANT_READ_URI_PERMISSION`。
- 已知边界：只复制图片 URI，不附带文字 fallback；极少数只接受 `text/*` 或只识别位图 Intent 的目标应用可能无法粘贴图片（未在真机验证）。如果目标应用忽略 content URI，可在其内用「保存/分享」类操作替代。Provider 导出也意味着同设备上知道完整 URI 的其他应用可读该图片；如不接受此权衡，可改为 `exported=false` 仅依赖系统授权（未在真机验证）。

---

## 5. 多语言

- 词典：根目录 `locale/<code>.json`（`zh.json`、`en.json` 由 lead 维护，Android 端只读）。
- 运行时发现：`I18n` 通过 `AssetManager.list("")` 列出所有 `*.json`，文件名去掉 `.json` 即语言代码；`_language_name` 作为显示名；`zh` 固定排第一，其余按显示名排序。
- 0.1.1 起：**只有显式带 `_language_name`（非空）的词典才进入语言选择器**；缺失名称的 JSON（旧构建残留/依赖文件/测试词典）仍可用于回退取词，但会被隐藏并写入 `locale load failed: ...` 错误日志。显示名相同（trim + 忽略大小写）的条目只保留一个；`languageName()` 对未知 code 返回 code 本身，不再借用 zh 的「简体中文」。
- 回退链：`当前语言 → zh → key 原文`（空字符串视作缺失，不会显示空白）；占位符用 `{name}` / `{count}` / `{width}` / `{height}` / `{version}` / `{protocol}` 命名替换，缺参数安全保留占位符。
- 默认语言：已保存值 → 系统语言（若存在该词典）→ `zh`；用户选择写入 `Prefs`（key `language`），重启保留。
- 切换入口：配对页右上角 chip、主界面右上角 chip、设置页顶部 chip + 「界面语言」卡片。点开弹单选对话框（标题 `android.settings.language`，列出各语言 `_language_name`）；打开时写 `language picker opened; languages=[...]` 到 `app.log`；选择后立即 `i18n.setLanguage` → `recreate()`，所有可见文案重新取词。从设置页返回主界面时，`onStart/onResume` 检测到语言变化会自动 `recreate()` 主界面，避免残留旧语言。
- 日期/时间：`TimeText` 用系统 Locale 与系统 12/24 小时偏好格式（`android.text.format.DateFormat`），不硬编码「月/日/时:分」格式。
- 新增一门语言：只加 `locale/<code>.json`（**必须含非空 `_language_name`** 与现有 key）→ 重新构建 → 自动出现在语言列表；业务代码不用改。没有 `_language_name` 的文件不会出现在选择器里。
- 本轮新使用的 key（由 lead 已加入 zh/en）：`android.logs.share_failed`、`android.logs.copy_path`。
- 未使用的现有 key（例如自动复制 `android.settings.auto_copy*`、部分通用 key）保留未用，不影响构建。**「自动复制新内容」未实现**（设置项不展示）。

---

## 6. 日志

- 位置：`/data/data/com.lanclip.app/files/logs/`（应用私有数据目录；卸载即清除；界面中可查看/复制真实绝对路径与分享导出文件）。
- 文件：
  - `app.log`：启动/版本/语言/配对状态；配对尝试与结果（只记地址/服务器名，不记配对码/token）；连接状态变化；手动刷新/重试；发送/接收（字符数、字节数、尺寸、clipId、来源类型）；复制决策（id/kind/mode）；404/解码/权限等本地错误；未捕获异常堆栈。崩溃日志在 `LanClipApp` 的默认 `UncaughtExceptionHandler` 中先落盘再交给原处理器。
  - `net.log`：每个 HTTP 请求的 `METHOD path -> status (耗时 ms, 字节数)`、错误码；超时/IO 异常；断线重试序号与退避毫秒数；手动重试。
- 格式：`yyyy-MM-dd HH:mm:ss.SSS [INFO|WARN|ERROR] 消息`，UTF-8；消息中的换行替换为 ` | `（异常堆栈单行化，单条超长截断到约 12000 字符）。
- 轮转：每个文件超过 **2 MiB** 时把当前文件重命名为 `<name>.log.1`（覆盖旧的 `.1`），再写新文件；只保留 1 份备份。写入失败静默（不影响主流程、不崩溃）。
- 隐私：**不记录** token、Authorization 头、配对码、剪贴板正文、图片字节/Base64、上传请求体、服务端响应体、服务端 `message`；日志里只有长度、字节数、尺寸、id、地址、状态码、错误码与异常类名/堆栈。`ClipboardReader` 错误日志只记异常描述。
- 日志查看页：路径可复制、尾部日志（当前 `app.log` 与 `net.log` 各最近 400 行/256 KB）、刷新、分享（导出包含 `.1` 在内的尾部）。
- 出问题请说「看日志」：主界面右上角日志图标 / 设置 → 运行日志 → 分享日志，或给出 `files/logs/app.log`、`net.log`。

---

## 7. 权限与网络

| 权限 | 用途 | 说明 |
|---|---|---|
| `INTERNET` | 局域网 HTTP 配对/同步/上传/下载 | 必需 |
| `CAMERA` | 扫描电脑端二维码 | 仅点「扫描电脑二维码」时运行时申请；`uses-feature android.hardware.camera required=false`，无相机设备可手动配对 |

- **不申请**存储读写、相册、通知、前台服务、后台定位、`ACCESS_NETWORK_STATE` 等权限；zxing 库清单里的相机/特性声明会合并，但不会带来额外危险权限。
- 选图用 SAF（`ACTION_OPEN_DOCUMENT`），不请求存储权限。
- 明文 HTTP：`android:usesCleartextTraffic="true"`（协议 v1 为局域网明文 HTTP，无 TLS）；`android:allowBackup="false"`（避免 token 被云备份）。
- 自定义 Provider：`com.lanclip.app.clipimages`（exported=true，只读，见 §4）；`com.lanclip.app.files`（FileProvider，exported=false，仅分享日志用）。
- 无前台服务、无通知、无后台同步；同步线程只在 `MainActivity` 处于 started 状态时运行。

---

## 8. 自测记录

### 0.1.4（2026-12-18 18:50，Phase 05 隔离构建；**未发布到 dist/生产**）

- Phase 05 的 Windows 侧改动新增/更新 3 个状态与关闭提示词条（根 `locale/` 285 → **286 key**），Android 源码/逻辑未改，重新构建对齐；**未真机验证**。
- `assembleDebug + testDebugUnitTest` 通过；8 个测试类、**38/38** 用例通过；`aapt2`：`versionCode=5 / versionName=0.1.4`；APK **7,217,628 字节**，SHA-256 `2FA693C8B03E2E065AE0487C190D1FFB2471532B571530C9A51F975581F4FCAC`；`assets/` 仅 `zh.json`（20,153 B）/`en.json`（20,083 B），各 **286 key**，与根 `locale/` 对齐。
- 产物位于 `android\build\outputs\LanClip-android.apk`；本轮未复制到 `dist`（`dist\LanClip-android.apk` 仍为 0.1.3 旧包）。待复审/授权后再发布。

### 0.1.3（2026-12-17 22:00，上一发布版）locale 对齐重建

- 仅共享 `locale/` 改为 285 key（移除了 Windows 专用的管理员/UAC 提示文案；扫码与语言逻辑未改），因此重建 Android 对齐。
- `assembleDebug + testDebugUnitTest` 通过；8 个测试类、**38/38** 用例通过；APK **7,217,544 字节**，SHA-256 `A2D4F5919D3EF65AB7F5CA0F0C295BB28752A79AF54319A5D78891C19F066FA0`，`versionCode=4 / versionName=0.1.3`；`assets/` 仅 `zh.json`（20,041 B）/ `en.json`（19,948 B），各 285 key，与根 `locale/` 逐字节一致。
- **真机仍未验证**：扫码竖屏/去红线、语言选择器重复修复、相机/剪贴板交互需要你实际安装确认；本机无手机/摄像头。

### 0.1.2（2026-12-17 18:32）扫码竖屏去红线 + 语言去重收尾

- **扫码**：新增 `PortraitCaptureActivity extends CaptureActivity`；`initializeContent()` 调 `getViewFinder().setLaserVisibility(false)` 关闭滚动红线；清单声明 `screenOrientation="portrait"` + `@style/zxing_CaptureTheme`；`PairActivity` 用 `ScanOptions.setCaptureActivity(PortraitCaptureActivity.class)`（仍只扫 QR，`setOrientationLocked(true)`）。取景框/遮罩/提示保留。
- **构建**：`gradlew.bat assembleDebug testDebugUnitTest` → `BUILD SUCCESSFUL`；APK **7,225,039 字节**，SHA-256 `A5ECD84BB627F0994F715A03EAD036618CBB3BF85B81EABEF316743348CCCB88`；`versionCode=3`、`versionName=0.1.2`。
- **测试**：8 个测试类、**38/38** 用例通过。
- **静态核对**：合并清单 `PortraitCaptureActivity` 的 `screenOrientation=1`（portrait）、`theme` 存在、`exported=false`；dex 含 `PortraitCaptureActivity`、`setLaserVisibility`；`assets/` 仅 `zh.json`、`en.json`，各 **293 key**，与根 `locale/` 逐字节一致（en `9fc6aa82…`、zh `49d05a09…`）。
- **未真机验证**：竖屏取景、去红线后的实际画面、相机方向与扫码识别需你在手机上确认；本机无手机/摄像头。扫码解码逻辑未改。

### 0.1.1（2026-12-17 17:42）语言列表去重

- **现象**：语言选择器里出现好几个「简体中文」。
- **根因**：`languageName()` 对没有 `_language_name` 的任一 `*.json` 回退到 zh 的「简体中文」，选择器又列出 assets 中所有 `*.json`；旧构建里只要混入额外 JSON（残留/测试词典等）就会产生多个同名条目。
- **修复**：选择器只列有 `_language_name` 的词典、同名只保留一个、未知 code 不再借用 zh 名称；打开选择器与启动时把实际语言代码/名称写 `app.log`。
- **构建**：`android\scripts\build-android.ps1`（`assembleDebug` + `testDebugUnitTest`，增量）→ `BUILD SUCCESSFUL`；APK **7,216,752 字节**，SHA-256 `5DCC3F7788A7D460F3F8EC25F57EFEE5FF122A3B05E3884A6071EE4A60A3EBF7`（debug 签名，构建时间 2026-12-17 17:42:40）。
- **测试**：**8 个测试类、38 个用例全过**（0 failures / 0 errors / 0 skipped）；`LocaleCatalogTest` 新增「无 `_language_name` 的 JSON 被隐藏且不变成第二个简体中文」「同名显示名只列一次」，原「未知 code 回退到简体中文」测试已改为断言返回 code。
- **APK 静态核对**：`aapt2 dump badging` → `versionCode=2`、`versionName=0.1.1`；`assets/` 仅 `en.json`、`zh.json`，各 279 key，与根 `locale/` 逐字节一致（en `85511030…`、zh `0532b9da…`）；dex 中可见 `language picker opened`、`hidden from language picker` 等新字符串；权限/签名/组件未变。
- **未真机验证**：仍没有设备，需用户覆盖安装后点开右上角语言选择器确认只剩「简体中文」「English」；若仍重复，用日志里的 `languages=[...]` / `language picker opened; languages=[...]` 行排查。

> 下面「已执行」起为 **0.1.0** 的历史自测记录（37 用例、275 key、旧哈希 `F089…`）；当前版本与哈希以本小节及根 README 为准。

### 已执行

1. **完整构建**：`scripts/build-android.ps1`（wrapper `gradlew.bat assembleDebug testDebugUnitTest`，**未 clean**，增量重建）→ `BUILD SUCCESSFUL`；`copyDebugApk` 生成 `build/outputs/LanClip-android.apk`，**8,436,791 字节**，SHA-256 `F089994AF137A247844BC798E043B131E2ABBB832C1C64115F04ED862526560B`（QA 修复合入 + locale 冻结后重新打包；构建时间 2026-12-17 12:58:38，debug 签名；此前版本为 `47618FD1…` → `0C9AB9C8…`）。
2. **JVM 单元测试**：`gradlew.bat testDebugUnitTest` → **8 个测试类、37 个用例全部通过**（0 failures / 0 errors / 0 skipped）。
   - `LocaleCatalogTest`：语言动态发现/排序、`_language_name`、回退链 当前→zh→key、空值不显示空白、命名占位符、默认语言选择、坏 JSON 跳过并报错、空词典不崩。
   - `LocaleFilesTest`：直接读取仓库根 `locale/zh.json` 与 `en.json`（只读）——两份词典 key 集合一致（当前各 275 个 key，含 `android.main.clipboard_sensitive`）、逐 key 的 `{placeholder}` 集合一致、`android.*` 文案非空、可被 `LocaleCatalog` 解析。
   - `PairLinkTest`：协议示例 QR、URL 编码中文名、参数乱序、缺省 name；非 lanclip scheme / 错误 host / 缺参数 / 端口越界 / 非 6 位码 / 坏 host 拒绝；手动地址各种合法写法与非法输入；IPv6 方括号与 URL 生成。
   - `ClipTest`：文字/图片 Clip 字段解析、缺省字段、未知 kind/缺 id/缺 seq/null 拒绝。
   - `ImageMathTest`：最长边 2560 等比缩放（不放大）、采样倍率上限、PNG/JPEG 魔数识别。
   - `LogStoreTest`：毫秒时间戳+级别格式、单行化、2 MiB 轮转逻辑（小阈值测试只保留 1 份 `.1`）、`readTail` 行数限制/缺失文件、`buildExport` 内容、未初始化/非法目录时不抛异常。
   - `LimitedReaderTest`（QA 修复新增，7 例）：恰好等于上限接受、超 1 字节拒绝且 `bytesRead/limitBytes` 精确、跨越内部 16 KiB 缓冲边界计数正确、**25 MiB + 123 B 的响应能在 40 MiB 上限下完整读出（旧 24 MiB 上限不再截断）**、超过 40 MiB 即中止且不会缓冲远超上限、`MAX_JSON_BYTES=40 MiB` / `MAX_MEDIA_BYTES=24 MiB`、空/null 流安全。
   - `SensitiveContentTest`（QA 修复新增，2 例）：敏感标记 key 精确等于 `android.content.extra.IS_SENSITIVE`；只有显式 truthy（`Boolean.TRUE`、`"true"`、`"1"`、`1` 等）才拦截，`null`/`false`/`"0"`/其他对象不误伤。
3. **APK 静态检查**：`aapt2 dump badging` / `aapt2 dump permissions` / `apksigner verify --print-certs` / 解包校验：`package=com.lanclip.app`、`versionName=0.1.0`、`minSdk=26`、`targetSdk=36`、`compileSdkVersion=37`、`application-label=LanClip`；权限只有 `INTERNET`、`CAMERA`（外加 AndroidX 自动生成的 `com.lanclip.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` 签名级权限）；APK 内 `assets/` 仅 `en.json` 与 `zh.json`，其 SHA-256 与仓库 `locale/` 文件逐一相同（en `3BCC7D72…`、zh `4DE64130…`，275 key）；dex 中确认包含 `SensitiveContent` / `LimitedReader` / `ApiLimits` 与 `android.content.extra.IS_SENSITIVE`、`clipboard send skipped: sensitive flag set`、`response exceeded client limit` 字符串；合并清单确认 4 个 Activity（`configChanges` + `screenOrientation=portrait`）、`ClipImageProvider`（exported=true, grantUriPermissions=true）、FileProvider（exported=false）、zxing `CaptureActivity`（库自带、exported 默认 false、`sensorLandscape`）；V2 debug 签名 `CN=Android Debug`。
4. **Android Lint**：`gradlew.bat lintDebug` 跑通（`abortOnError=false`），最终 **0 Error / 35 Warning**。首轮发现并修复了 2 类实质问题：`URLDecoder.decode(String, Charset)` 在 minSdk 26 上不存在（API 33+，会 `NoSuchMethodError`，已改为 `decode(String, "UTF-8")`）；AppCompat `ImageButton` 必须用 `app:tint` 而非 `android:tint`（否则图标着色失效，已全部替换）。另改用 `androidx.exifinterface`、补 `<monochrome>` 图标、语言按钮改用 `app:drawableStartCompat/app:drawableTint`。剩余 warning：`ContentDescription`（ImageButton 在代码里运行时 setContentDescription）、`ApplySharedPref`（配对/pending 用 commit 保证落盘）、`LockedOrientationActivity`/`DiscouragedApi`（有意锁定竖屏）、`ExportedContentProvider`（剪贴板图片 URI 的设计取舍）、`SetTextI18n`（`电脑名 · 地址` 数据拼接）、`SmallSp`（10sp kicker）、`Overdraw`、`NotifyDataSetChanged`、`DataExtractionRules`、`ObsoleteSdkInt`、`UnusedResources`、`NewerVersionAvailable`、`OldTargetApi`。
5. **Locale 覆盖率检查**：扫描代码中所有形如 `android.* / error.* / common.* / app.*` 的 key 字面量（120+ 处，含间接传入 `showLocalError(...)` / `submitImage(loadingKey)` 的 key 与新增 `android.main.clipboard_sensitive`），除 2 个文件名误报（`app.log`、`app.log.1`）外，全部在 zh/en 中存在；其余未用 key 为 Windows 端或保留 key。

### QA 修复记录（task-4，2026-12-17）

- **敏感剪贴板不发送**：见 §2.4「敏感剪贴板保护」。`ClipboardReader` 在读取任何内容前检查 `ClipDescription` extras（返回 `PersistableBundle`）与 Intent extras/内嵌 ClipData 的 `android.content.extra.IS_SENSITIVE`；命中返回 `Kind.SENSITIVE`，主界面用 `android.main.clipboard_sensitive` 反馈条 + Toast，且不读取/不上传/不暂存；app.log 只记脱敏决策。覆盖剪贴板 text/URI/Intent 与未配对分享暂存路径。
- **JSON 响应上限 24 MiB → 40 MiB**：`ApiLimits.MAX_JSON_BYTES=40 MiB`；`/api/media/{id}` 仍 24 MiB；读取由 `LimitedReader` 做精确字节计数，越界立刻中止并写 `net.log` ERROR（含 limit/read/elapsed），随后按 `BAD_RESPONSE` 本地化提示；不 OOM、不崩溃。单测覆盖 25 MiB 响应与 40 MiB 上限。
- **新增文件**：`SensitiveContent.java`、`ApiLimits.java`、`LimitedReader.java`、`SensitiveContentTest.java`、`LimitedReaderTest.java`。
- **修改文件**：`ClipboardReader.java`、`MainActivity.java`、`ApiClient.java`、`README.md`。
- 仍在无真机/模拟器条件下：敏感标记的实际 ROM/密码管理器行为、40 MiB 真实响应下的内存峰值都没有设备验证。

### 未验证（没有真机/模拟器）

- 全部 UI 的真实渲染、点击、滚动、键盘/insets 表现与无障碍朗读。
- 扫码：相机权限流程、`PortraitCaptureActivity` 在本机 Android 版本上的启动/竖屏取景/返回/去红线效果（基于 zxing 旧 Camera API；本机无真机验证）。
- 长轮询真实网络时序：`wait=20` 挂起、`after/cursor` 推进、超时断开、断网退避、401 跳转、历史重置重载；本机未接 Windows 服务端做联调。
- 剪贴板：文字写入/读取、Android 13+ 剪贴板 URI/Intent 形态、图片 URI 在第三方应用中的实际粘贴；各厂商 ROM 对剪贴板/URI 授权的差异。
- 图片：EXIF 旋转、透明像素判定、PNG 保透明、JPEG 质量/体积、超大源图 OOM 降级；均只在 JVM 层验证纯算法，没有在 Android Bitmap 上跑集成测试。
- 系统分享 ACTION_SEND（已配对直发、未配对暂存→配对后自动发送）、SAF 选图、FileProvider 分享日志在真实接收应用中的表现。
- 语言切换后所有页面重建、系统 12/24 小时制与 Locale 日期格式的实际显示。
- 进程被杀/旋转/切后台时的 pending 发送、长轮询中断等生命周期边角（代码做了防护，未实测）。

### 其他已知限制 / 设计取舍

- **设备名**：设置里改名只影响本机显示（识别「来自这台手机」）、下次配对时上报的 `deviceName` 与服务器返回的 `sourceName`；协议 v1 没有重命名已配对设备的接口，旧 clip 的 `sourceName` 仍为旧名（会显示为「来自 {旧名}」）。
- 「来自这台手机」通过 `source == "phone"` 且 `sourceName` 与当前设备名（忽略大小写）相等判断；改名后旧内容可能显示成「来自 {旧名}」。
- 自动复制（`android.settings.auto_copy*`）未实现；剪贴板历史不落盘（仅在内存，重进应用重新拉最新 50 条；服务端仍保留完整历史，可用 `after` 继续拉取）。
- 扫码界面（取景框/遮罩、取消/闪光灯等）基于 zxing-android-embedded；自定义 `PortraitCaptureActivity` 继承 `CaptureActivity`，固定 portrait 并关闭激光线；库自带按钮/提示仍来自库的本地化资源，我们可控的扫描提示文案来自 `android.pair.scan_hint`。
- 图片缩略图在 `notifyDataSetChanged` 时可能短暂重绑（内存缓存命中后立即恢复）；没有使用图片加载库。
- 单条超长文本卡片只显示前 12 行（复制完整）；不渲染 HTML/Markdown，按纯文本显示。
- 分享只处理 `ACTION_SEND` 第一条内容；`ACTION_SEND_MULTIPLE` 不声明。
- 自动发送 pending 时若 Activity 恰在请求中途被销毁（旋转/杀进程），pending 可能丢失（正常完成后清理；网络/401 失败会恢复）；未做跨进程持久队列。
- 401 后清除配对、跳配对页；pending（如有）保留，重新配对成功后自动发送。
- 应用对局域网明文 HTTP 的信任边界：仅在可信局域网使用；同网段可抓包（`android.settings.about_security` 有提示）；不校验证书（无 TLS）。
- debug APK 使用 Android 默认 debug keystore 签名，不能作为正式发布包；正式发布需配置 release 签名（未提供，任务只要求 debug APK）。
- 本 APK 未做混淆/压缩（release `minifyEnabled false`）；debug 构建未启用 R8。
- AGP 8.13.2 对 compileSdk 37.1 是超出官方兼容表的组合（已 suppress），若未来升级 SDK/AGP 需要重新验证。

---

## 9. 协议对照速查

| 协议 | 实现 |
|---|---|
| `GET /api/ping` | 未使用（配对直接 `POST /api/pair`；连接验证用 `/api/info`） |
| `POST /api/pair` | `ApiClient.pair`：校验 token/deviceId/protocol，保存 host/port/serverName |
| `GET /api/info` | `ApiClient.info`：重连时先验证旧 token；`protocol != 1` → `PROTOCOL` |
| `GET /api/clips` | `ApiClient.getClips`：首次无 after 取最新 50；之后 `after=cursor&wait=20`；读超时 40s；`cursor` 只前进不回退；`latestSeq < cursor` 重载 |
| `POST /api/clips` | `postText` / `postImage`：`clientId` 幂等键；200/201 解析 `clip`；错误码映射 |
| `GET /api/media/{id}` | `ApiClient.getMedia`：带鉴权；校验 PNG/JPEG 魔数；最多 24 MiB；缓存到 `filesDir/media/<id>` |
| 错误格式 | 解析 `error` 字段映射到 `ApiException.Kind`；不展示服务端 `message`；日志只记错误码/HTTP 状态 |
