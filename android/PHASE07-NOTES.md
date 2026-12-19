# Android · Phase 07-D / 07-E implementation notes (Signal Paper shell)

> 本文件由 Android 开发（android-dev）在 `feature/phase07-app-shell` 上编写，供 lead / root 汇总
> `docs/roadmap/07-*.md` 时引用。按本轮指令 **没有修改 `android/README.md`**（根目录文档由 root 写），
> 因此旧 README 仍描述 Phase 06 的界面/入口，请以本文件与最终根目录文档为准。
> 本轮 **没有 commit / push**；只改 `android/**` 和 `locale/zh.json` / `locale/en.json`（只追加 key）。

## 1. 基线（开始前观察，HEAD d1887e4086545ecdaa3d973183925aa1d0b15833）

- 分支：`feature/phase07-app-shell`；开始前 HEAD = `d1887e4086545ecdaa3d973183925aa1d0b15833`。
- 版本：`versionCode 5` / `versionName 0.1.4`，包名 `com.lanclip.app`，minSdk 26 / targetSdk 36 / compileSdk 37.1，
  AGP 8.13.2 + Gradle 8.13（wrapper 已随仓库），debug 签名（证书 SHA-256 `9699026f…`）。
- 入口与行为：
  - `PairActivity` 是 LAUNCHER；已配对时直接 `startActivity(MainActivity)` 并 finish；未配对显示扫码/手填配对页。
  - `MainActivity`（1123 行）同时是主界面与剪贴板业务持有者：持有 `SyncController`、`sendExecutor`、`RecyclerView`、
    历史列表、发送/复制/分享/pending/401/协议不符处理，布局 `activity_main.xml`；它自己只在前台 `onStart→controller.start()` /
    `onStop→controller.stop()`，没有底部导航，没有文件/设备页。
  - `SettingsActivity`（设备名、语言、日志入口、断开）、`LogsActivity`（日志查看/分享）、`PortraitCaptureActivity`（zxing 竖屏扫码）
    为次要 Activity；`Prefs` 使用 `lanclip_prefs`；`ClipImageProvider`（`com.lanclip.app.clipimages`）与 `FileProvider`（`com.lanclip.app.files`）
    保持不变；`MainActivity` 声明 ACTION_SEND `text/plain` / `image/*`。
  - `SyncController` 单实例由 `MainActivity` 创建/停止；`ClipboardReader`（含敏感标记）、`ImageProcessor`、`MediaStore`、
    `ApiClient`（JSON 上限 40 MiB / media 24 MiB）、`LogStore`（app.log/net.log，2 MiB 轮转）、`I18n`/`LocaleCatalog` 等共享能力已存在。
  - 旧界面是深蓝/浅蓝 Material 3 卡片风（`#14213D/#2563EB/#0D9488/#F4F7FB`），与 Signal Paper 不一致。
  - 旧布局：`activity_main.xml`（本轮删除，由 `activity_shell.xml` + 3 个 fragment 布局替代）、`activity_pair/settings/logs.xml`、
    `item_clip_text/image.xml`；旧 `MainActivity` 的 1100+ 行业务已拆到 `ClipboardFragment` + `ForegroundSession`。
- 构建基线：`android/scripts/build-android.ps1` = `assembleDebug` + `testDebugUnitTest`，自动复制 `build/outputs/LanClip-android.apk`。
- 无真机/模拟器：开始时 `adb devices` 为空（本轮结束再核对仍为空）。`C:\Android\Sdk` 只有 `platforms/android-37.1`、build-tools 36/37。

## 2. Phase 07-D 模块化（实际实现）

| 组件 | 文件 | 职责 |
|---|---|---|
| Shell | `MainActivity`、`activity_shell.xml` | 单 Activity 外壳：顶部品牌/状态胶囊/设置齿轮、固定底部导航（剪贴板/文件/设备）、`Fragment` 容器（三页 add 一次、show/hide 切换）、系统返回层级、ACTION_SEND 接收与路由、未配对分享暂存、401 跳配对、协议不符弹窗、系统栏/键盘 insets。**不再持有同步或剪贴板业务**。 |
| 导航 | `AppTab`、`ShellNavigation`、`ShellHost` | `AppTab`（CLIPBOARD/FILES/DEVICE + 文案 key）；纯 `ShellNavigation`：默认剪贴板、tab 选择、`restore(savedName)`、返回键（文件/设备→剪贴板，剪贴板→系统退出）；`ShellHost` 顶层接口隔离 Activity 与 fragment。 |
| 前台会话 | `ForegroundSession`、`ForegroundPolicy` | **进程唯一**（`get(context)` 懒创建，`LanClipApp` 字段缺省不启动）。拥有唯一 `SyncController`、内存 `ClipboardHistory`、状态、游标、serverName、监听者。`onShellStarted/onShellStopped/onShellDestroyed` 由 MainActivity 生命周期调用；`hold(reason, timeoutMs)` / `releaseHold(reason)` 仅给 SAF 选图（120s 上限）与权限/短时窗口，hold 时 onStop 不中断轮询；最后一个 hold 释放且 shell 不在前台 → 停。`reconnect(reason)` 重启单一 controller（刷新/重试/设备重连/协议恢复）。`reportUnauthorized()`（401：清配对+历史+图片缓存并通知 shell 回配对）、`disconnectAndForget()`（显式断开同上）、`addOwnClip`（服务端返回的 clip 合并去重）。`onShellDestroyed` 仅在 `isFinishing()` 时 release controller，语言重建不销毁会话。所有回调主线程。 |
| 剪贴板页 | `ClipboardFragment`、`fragment_clipboard.xml`、`ClipAdapter`、`item_clip_*.xml`、`ClipboardHistory` | A1/A2 全部旧业务：历史列表、长文本/图片、复制（文字 / ContentProvider URI）、发送手机剪贴板（text/URI/Intent + 敏感标记拦截）、相册 SAF、ACTION_SEND、配对后 pending 自动发送、反馈条、刷新/重试、离线提示、空状态、新内容 pill、前台说明。业务在页内，但网络生命周期完全交给 `ForegroundSession`。 |
| 设备页 | `DeviceFragment`、`fragment_device.xml` | 当前唯一电脑（名称/地址/真实连接状态）、重新连接、断开并更换电脑（确认→session 清理→PairActivity）；未配对时真实扫码/手动入口；界面语言（持久化→recreate 保持 tab）、运行日志→`LogsActivity`、连接与设置/手机名→`SettingsActivity`、局域网说明、版本页脚。 |
| 文件占位 | `FilesFragment`、`fragment_files.xml`、`FilesPlaceholderState` | A8：关闭占位；无选文件/发送/接收/进度/成功操作；无角标（`PENDING_INVITE_COUNT=0`，`showsBadge()==false`）；无收件箱条；剪贴板照常；底栏保留，可回剪贴板/设备。 |
| 设置/语言/日志 | `SettingsActivity`、`LogsActivity`、`BaseActivity`、`I18n`、`LogStore` | 既有能力保留（设备名、语言对话框、日志尾读/路径复制/分享导出）；`SettingsActivity` 断开改为走 `ForegroundSession.disconnectAndForget()`，确保配对、内存历史、`files/media` 一起清；Pair/Settings/Logs 均改为 Signal Paper 配色。 |
| 共享能力 | 未改契约：`Prefs`、`ApiClient`、`ApiException`、`Clip`、`ClipboardReader`、`ClipImageProvider`、`ImageProcessor`、`ImageMath`、`LimitedReader`、`ApiLimits`、`MediaStore`（新增 `clearAll()`）、`SyncController`（未改协议/长轮询逻辑）、`LogStore`、`I18n`、`LocaleCatalog`、`TimeText`、`Ui`、`PairLink`、`ServerAddress`、`SensitiveContent`、`PairActivity`（新增 3 个可选启动 extra） | 协议 v1、旧 key、日志格式、敏感拦截、图片压缩（JPEG 88/≤2560/透明 PNG/≤10MiB）、JSON 40 MiB 上限、错误映射全部保留。 |

### 2.1 生命周期 / 任务唯一性（设计 + 代码可核对点）

- 首次：`MainActivity.onCreate` 未配对 → 原逻辑（分享则暂存→PairActivity；否则直接 PairActivity）；已配对 → 建 shell，三 fragment 仅 add 一次。
- 前台：`MainActivity.onStart → session.onShellStarted()`；后台：`onStop → session.onShellStopped()`；`onDestroy && isFinishing() → session.onShellDestroyed()`。
- **切换 tab**：`selectTab()` 只 `hide/show` fragment，不调用 `ForegroundSession` 的 start/stop/reconnect，**不重启轮询，不新建连接**；隐藏的剪贴板 fragment 仍 attach 监听，列表不丢。
- **SAF 选图**：`ClipboardFragment.onPickImageClicked` 先 `hold("picker", 120_000)` 再 launch；`onImagePicked`/取消/异常/超时/`onDestroy` 释放；此时 `onStop` 不会停轮询，pick 完成且前台仍启动就继续同一 controller。
- **语言切换**：`BaseActivity.showLanguageDialog` 持久化后 `recreate()`；`MainActivity` 在 `onSaveInstanceState` 保存当前 tab，重建后恢复并重新 show/hide；`isFinishing()==false` 所以旧 Activity 不销毁 session；新 `onStart` 重新 `onShellStarted`（若之前已停则重启同一个 `SyncController` 实例/新 loop；进程内始终只有一个 controller）。
- **主界面旋转**：4 个页面仍 `screenOrientation=portrait` + `configChanges`（竖屏锁定；zxing 扫码页库自带 sensorLandscape 不变）；不重建 Activity。
- **401**：`SyncController.onUnauthorized`（或发送/复制/媒体请求的 401）→ `session.reportUnauthorized()`：停并清配对、`ClipboardHistory.clear()`、`MediaStore.clearAll()`、state=OFFLINE、通知 shell → Toast + `PairActivity` 清任务栈。二次调用因配对已清而 no-op。
- **协议不符**：`session` 设 OFFLINE + `onProtocolMismatch` → shell 弹 `error.protocol`；此后重试/重连/刷新走 `session.reconnect()` 可恢复。
- **安全**：未新增权限、服务、广播、通知、文件路由、8766 端口、文件存储/凭据、新 SharedPreferences 文件或新 prefs key；`files/pending` 旧逻辑保留；`files/media` 仍是图片缓存（断开/401 现在会 `MediaStore.clearAll()` 清除）。

## 3. Phase 07-E Signal Paper 新界面（真实可交互）

- 设计依据：`docs/design/phase-06/ui/android-states/a1-connected-clipboard.png`、`a2-disconnected.png`、`a8-transfer-disabled.png`、
  `android-board.png`、`docs/roadmap/06-ui-prototypes.md` §3/§4/§7/§9/§12、`docs/roadmap/06-architecture.md` §3.4/§4.2。
- 设计令牌（`res/values/colors.xml` + `themes.xml`）：paper `#F6F2EA`、card `#FFFDF8`、ink `#16262B`、deep `#10272C`、
  vermilion `#E4573B`、vermilion-btn `#C9482F`、vermilion-ink `#B1432A`、teal `#1B7F78`、teal-deep `#125C57`、success `#2E8B62`、
  warning `#B8731A`、danger `#C03D32`、border `#E4DCD0`、muted `#5E6B6E`；旧 token 名保留为别名（老引用兼容）。
- **品牌/图标**：新增内置 `ic_signal_brand.xml`（候选 F「双屏一线」：深墨圆角方 + 暖纸双屏 + 朱红连线，仅应用内顶栏/配对页使用）；
  **未修改** launcher 图标资源（`mipmap-anydpi-v26/ic_launcher*.xml`、`ic_launcher_foreground/background.xml` 未动；阶段 11 才替换）。
  新增线性导航/示意/勾选/信息图标；旧图标保留（部分经 `app:tint` 重着色）。
- **外壳（`activity_shell.xml`）**：暖纸顶栏 = F 标 + `LanClip` 字标 + 真实连接胶囊（青绿已连接 / 琥珀未连接・正在连接）+ 设置齿轮（`android.cd.settings`）；
  底部 `bg_footer` 卡片（顶部发丝线、`#FFFDF8`）固定三栏：剪贴板 / 文件 / 设备，选中项为软朱红圆角块 + `vermilion_ink` 图标/文字；
  `navFilesBadge` 由 `FilesPlaceholderState.showsBadge()` 控制，Phase 07 恒 GONE。
  **Insets**：根布局不整体加 padding；顶栏加 statusBar/cutout 顶部与左右 padding（纸色背景铺到状态栏后）；底栏卡片铺到屏幕底，
  内容 paddingBottom = `max(systemBars.bottom, ime.bottom)`（手势条/三键导航/键盘都不压按钮）；不写死 393×852 高度，页面高度全部 `0dp+weight` 或 ScrollView。
- **A1（`fragment_clipboard.xml` 的 `clipboardMain`）**：标题「剪贴板」+ `{count} 条` chip + 「不含文件」+ 刷新 icon；
  主操作「发送手机剪贴板」（朱红实心）+ 次操作「发送图片」（描边）；反馈条（成功=青绿软底 / 失败=危险软底 / 发送中=纸深）；
  离线横幅（警告软底 + 重试 + 「仅本次打开期间保留；离线期间不保存历史」）；RecyclerView 真实历史卡片（文字/图片，长文本最多 12 行换行、
  图片 `fitCenter` 保比例、复制 pill）；空状态卡（图标+标题+说明）；「收到 N 条新内容」pill（非顶部时出现）；底部小字前台限制说明。
  **不存在**文件邀请条、最近文件、离线持久化历史、假数据或角标；A1 = 已连接（或本进程已加载历史后暂时离线，沿用旧语义保留列表并明确标注）。
- **A2（`clipboardOffline` ScrollView，非连接且本会话没有已加载历史时显示）**：居中的暖纸 hero 卡（自绘 `ic_offline_link` 双屏+朱红虚线、标题「还没连上电脑」、
  说明、朱红「扫码连接」、描边「手动输入地址」）；「当前电脑 / 一次只连接一台」+ 电脑卡（真实名称、地址、离线/正在连接、[重试]）；
  虚线提示卡（「连接电脑后查看剪贴板历史」/「离线期间不保存历史；换电脑需断开后重新扫码。 / 电脑离线时不能发送文件，也不会排队。」）。
  扫码/手动入口在已配对时先弹「更换电脑？」确认（明确会清当前配对与本会话历史），确认后 `session.disconnectAndForget()` →
  `PairActivity`（带 prefill 地址 + auto-scan / focus-manual extra；旧配对流程与扫码页保留）。未配对状态代码也支持（无电脑卡显示「尚未连接电脑」、无重试）。
- **A8（`fragment_files.xml`，`FilesPlaceholderState` 单一真相）**：居中的图标块 + `NOT YET AVAILABLE · 暂未启用` + 标题「文件传输将在后续版本启用」+
  说明 + 两 chip（剪贴板照常可用 / 无需重新配对）+ 三行能力卡（剪贴板 已启用 / 文件传输 — 未启用 / 当前电脑 {name} · 仅剪贴板）+ 脚注；
  **没有任何按钮/选择/发送/接收/进度/成功操作**；无角标、无收件箱；底栏保留，返回键/底栏可回剪贴板或设备。
- **设备页（`fragment_device.xml`）**：标题/副标；当前电脑大卡（图标块、名称、地址、状态胶囊、真实提示、重新连接/断开并更换电脑；
  未配对时显示扫码/手动按钮）；「设备与设置」卡片四行：界面语言（显示当前语言名）、运行日志、连接与设置、这台手机的名称（均带 chevron）；
  局域网说明虚线卡；版本页脚（`0.2.0-preview.1 · 协议 v1`）。不提供多电脑列表。
- **设置 / 日志 / 配对页**：保留既有字段/流程/ID，仅重绘为 Signal Paper（暖纸底、墨字、朱红主按钮和选中、青绿状态/勾选、卡片边框 18–20dp、
  细线图标、描边次按钮、`TextInputLayout` 圆角+朱红聚焦边）。设备名（1–48）、语言 chip+卡片、日志尾读/路径复制/分享导出、断开确认、关于/安全说明全部保留。
- **适配**：所有页面以 `match_parent`/`wrap_content`/weight/ScrollView/RecyclerView 自适应；固定高度仅用于按钮/图标/导航行等触控目标；
  主要文字 `sp`；页面可滚动（A2/A8/设备/设置/日志）或列表独立滚动（A1）；长按/字体放大时卡片与按钮容器可增高（仅按钮/行有 44–56dp 固定触控高度，
  文字放大到一定程度仍可能被固定高度限制——**未真机/字体缩放实测**）。

## 4. 多语言（只追加，不修改已有 key）

- 在 `locale/zh.json` / `locale/en.json` 末尾追加 **38 个 `android.shell.*` key**（两侧同步、占位符一致）：
  clipboard_title, clip_count, not_files, connected_pill, connecting_pill, offline_title, offline_subtitle, scan_connect, manual_connect,
  current_computer, single_computer_once, offline_badge, no_computer_paired, offline_history_title, offline_history_body, offline_session_note,
  files_kicker, files_title, files_body, files_chip_clipboard, files_chip_no_pair, files_cap_clipboard, files_cap_enabled, files_cap_transfer,
  files_cap_disabled, files_cap_current_pc, files_cap_clipboard_only, files_tab, files_footnote, device_title, device_subtitle, reconnect,
  device_section, device_phone_name, device_hint, repoint_title, repoint_body, repoint_yes。
- 未改任何已有 key 值；未改 `_language_name`、`_language_code`。未动 `windows.*`。
- 新 UI 所有可见文案、Toast、对话框、contentDescription、空/离线/占位/错误文本均经 `I18n.t(...)`；动态值仍用具名占位符
  （`{name}`、`{count}`、`{version}`、`{protocol}`）。日期/时间仍由 `TimeText` 按系统 Locale 格式化；`common.retry` 等旧 key 复用。
- 新增 `android.shell.*` 均被 `LocaleFilesTest` 的 zh/en key 一致性、占位符一致性、`android.*` 非空检查覆盖（本轮 12 类 66 测试全过）。
- 语言入口：设备页「界面语言」行 / 设置页顶部 chip 与语言卡片 / 配对页右上 chip（旧）；选择持久化 → `recreate()`；MainActivity 保存并恢复当前 tab。
- 加新语言仍只需 `locale/<code>.json`；不改业务代码。

## 5. 兼容性

- 包名 `com.lanclip.app`、debug 签名证书（SHA-256 `9699026f…` 与旧版相同）、LAUNCHER `PairActivity`、`MainActivity` 的 ACTION_SEND 声明均保持；
  `android:allowBackup=false`、`usesCleartextTraffic=true`、`ClipImageProvider`/`FileProvider` 授权属性未变；权限仍仅 `INTERNET` + `CAMERA`。
- 协议 v1 完全未改：`ApiClient` / `SyncController` / 端点 / 长轮询 `wait=20` / 40s 读超时 / 退避 / cursor / 401 / 协议校验 / 40 MiB JSON 上限均沿用。
- 旧数据：`lanclip_prefs` 的 token/deviceId/serverName/host/port/deviceName/language/pending* 键与语义不变；未新增 prefs 文件或 key。
  `files/logs/{app,net}.log`、`.log.1`、`files/media/`、`files/pending/share_image.raw` 路径不变。旧配对升级后**无需重新配对**即可继续同步（代码路径相同）。
  新版本若回退旧版：旧版仍读同一 `lanclip_prefs`/日志/图片缓存；本轮没有新旧版本同时运行的迁移状态。
  **未做真实旧→新/新→旧互通运行测试**（无设备/无模拟器；Windows 侧由其他 agent 负责，本机未联调）。
- 配对 URI `lanclip://pair?host=&port=&code=&name=` 与 `PairLink` 未变；`PairActivity` 新增的 `EXTRA_AUTO_SCAN/EXTRA_FOCUS_MANUAL/EXTRA_PREFILL_ADDRESS`
  只影响由 shell 发起的启动，扫码/手填/换取码流程与错误映射不变。
- 分享：同一 manifest 过滤器；已配对 → MainActivity 转入 `ClipboardFragment.handleShareIntent`（敏感/无权限/不支持等反馈保留）；未配对 → 原 stash→PairActivity→
  配对后自动发送；`ClipboardReader` 敏感标记（`android.content.extra.IS_SENSITIVE`，ClipData/Intent/嵌套 ClipData）仍在提取前拦截、不读不上传不暂存。
- 复制图片：仍为 `ClipImageProvider` 只读导出的 `content://` URI + `ClipData.newUri`；`MediaStore.clearAll()` 只新增清理路径。
- 文件能力：本轮仅占位；不监听 8766、不建任何文件路由/凭据/任务/存储/权限/新目录；未改 `windows/`、`scripts/`、`tests/windows/`、`docs/`、`dist/`。

## 6. 构建 / 测试 / 静态检查（实际执行）

| 项 | 结果 |
|---|---|
| 分支 / HEAD | `feature/phase07-app-shell` @ `d1887e4086545ecdaa3d973183925aa1d0b15833`（未 commit/push；工作区有本轮 android/locale 修改 + 其他 agent 的 windows 修改） |
| 解释器 / JDK | Windows PowerShell 5.1（`powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-android.ps1`）；`C:\Android\jdk`，Temurin `21.0.13.1+1-LTS`；Gradle 8.13（`gradlew.bat`）；AGP 8.13.2 |
| SDK | `C:\Android\Sdk`，唯一平台 `platforms/android-37.1`；build-tools 35.0.0（AGP 自动）/36.0.0/37.0.0；compileSdk 37.1、minSdk 26、targetSdk 36 |
| 构建 | `assembleDebug` + `testDebugUnitTest` → **BUILD SUCCESSFUL**（`APK: … 8,603,620 bytes, 2026-12-19 15:35:10`；此前调试构建通过） |
| 单测 | **12 个测试类 / 66 个用例全部通过**（0 failures / 0 errors / 0 skipped）。原有 8 类 38 例全部保留并通过（`ClipTest` 4、`ImageMathTest` 3、`LocaleCatalogTest` 8、`LocaleFilesTest` 3、`LogStoreTest` 5、`PairLinkTest` 6、`LimitedReaderTest` 7、`SensitiveContentTest` 2）；新增 4 类 28 例：`ClipboardHistoryTest` 9、`ForegroundPolicyTest` 9、`ShellNavigationTest` 6、`FilesPlaceholderStateTest` 4。 |
| Lint | `lintDebug` BUILD SUCCESSFUL；**0 Error / 62 Warning**。Warning：UnusedResources 15（旧 palette/旧 drawable/旧 key 保留）、Overdraw 7、SmallSp 7（设计稿 9.5–10.5sp 微标签）、ContentDescription 6（`ImageButton`/`ivImage` 在代码运行时 `setContentDescription`）、ApplySharedPref 5（配对/pending commit 落盘）、DiscouragedApi 5 + LockedOrientationActivity 5（有意竖屏/扫码方向）、DisableBaselineAlignment 2、SetTextI18n 2（`地址 · 状态` 数据拼接）、UseCompoundDrawables 2、DataExtractionRules/ExportedContentProvider/NewerVersionAvailable/NotifyDataSetChanged/ObsoleteSdkInt/OldTargetApi 各 1。无 error。 |
| adb | `C:\Android\sdk\platform-tools\adb.exe devices` → `List of devices attached`（空）；**没有真机/模拟器；未安装/覆盖任何设备，未安装 emulator**。 |
| APK | `C:\Users\zpw\Desktop\myApps\lanclip\android\build\outputs\LanClip-android.apk`；8,603,620 bytes；SHA-256 `505E237A839E4CFCC9053EFE17F49F31993184F9B2B96230BA9443C5D71546D7`；修改时间 2026-12-19 15:35:10；`versionCode 6`、`versionName 0.2.0-preview.1`；package `com.lanclip.app`；minSdk 26 / targetSdk 36 / compileSdkVersion 37；label LanClip；launcher `PairActivity`；V2 debug 签名 `CN=Android Debug`（cert SHA-256 `9699026f…` 与旧版相同）。 |
| APK 权限 | 仅 `android.permission.INTERNET`、`android.permission.CAMERA`；另有 AndroidX 自动生成的签名级 `com.lanclip.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`。无存储/相册/通知/前台服务/网络状态权限。 |
| APK 内容核对 | `assets/` 仅 `en.json`、`zh.json`（SHA-256 与仓库 `locale/` 逐字节相同）；dex 中已确认 `ForegroundSession`/`ClipboardFragment`/`DeviceFragment`/`FilesFragment`/`ShellNavigation`/`FilesPlaceholderState`/`ForegroundPolicy`/`ClipboardHistory`；资源表含 `activity_shell`、`fragment_clipboard/device/files`、`ic_signal_brand`、`ic_offline_link`；合并清单：无新增组件/权限，`MainActivity` SEND filter、`ClipImageProvider`、FileProvider、`PortraitCaptureActivity` 保留。 |
| 隔离交付目录 | `C:\Users\zpw\AppData\Local\LanClipTrayAB\phase07\android\`（本轮新建；见其中 `SHA256SUMS.txt` / `build-info.txt`）；**未改 `dist/` 旧 APK**；未向公开仓库提交 APK。 |

新增测试覆盖点：
- `ClipboardHistoryTest`：初始未加载；`replace` newest-first 且 authoritative；`addAll` 对已有/批内去重；own-send seq 12 先到、旧轮询 seq 11 后到仍保持 `12,11,10` 且不重复（Phase 06 排序回归）；文字/图片字段与排序；`clear` 重置 loaded 且迟到批次不复活旧 id；snapshot 不可变；null/空批次安全。
- `ForegroundPolicyTest`：未启动不跑；shell start/stop；SAF hold 跨 onStop 保持、release 后停；shell 仍启动时 release 不停；多 hold 全部释放才停；重复/空白 hold 安全；reset；hold 单独不伪造 shellStarted；**已加载历史在后台/离线期间保留、仅显式 clear 才清**。
- `ShellNavigationTest`：默认剪贴板；选择/恢复；文件/设备返回键回剪贴板；剪贴板返回键交系统退出；save/restore + 非法值回退；三个 tab 文案 key 唯一。
- `FilesPlaceholderStateTest`：文件模块关闭、pending=0、角标隐藏、无任何文件动作、backTarget=剪贴板。

## 7. 未验证 / 风险 / 需要 root 或后续处理

- **无真机、无模拟器**（`adb devices` 空）：以下全部**未做运行验证**，只做了编译、纯逻辑 JVM 单测、Lint 与 APK 静态核对：
  - 所有页面实际渲染、字体/间距/颜色、A1/A2/A8 与设计稿的实际视觉对照、深浅背景对比、长文本/长设备名/空状态、滚动与固定底栏位置、三键导航/手势区/刘海/键盘 insets；
  - 小屏/大屏/字体缩放（130%+）、中英文切换后的实际布局、横屏（本轮竖屏锁定；大屏忽略锁定未测）、旋转/重建；
  - 真机 fragment 生命周期：语言切换/设置返回/后台恢复/进程回收后的列表与 tab 恢复、SAF hold 期间 onStop、分享冷启动/热启动、401 清栈、协议不符重试；
  - 相机扫码（含 A2 自动扫码 extra 与权限拒绝）、手动配对 prefill/focus、剪贴板读写（敏感标记、13+ URI/Intent、图片 URI 粘贴）、SAF、图片压缩、分享、日志分享；
  - 与 Windows 端真实联调、旧→新/新→旧互通、长轮询/断网退避/401 的实际时序、旧数据升级后的首启。
- 本轮**没有真实运行截图**；`docs/roadmap/07-visual-comparison.md` 的真实 Android 截图仍缺失（不能用原型/布局代替）。需要后续在模拟器/独立测试设备上运行并补 A1/A2/A8/设备/设置截图。
- 安装提示：APK 与旧版同包名、同 debug 签名；**直接安装到已有 0.1.4 的手机上会覆盖应用（保留 SharedPreferences/数据，但属于预览版）**。请仅在独立测试设备/模拟器安装，不要装到用户主力手机或覆盖正式版。版本号 `0.2.0-preview.1`（code 6）仅作预览标识；未做正式发布签名、未改 launcher icon（阶段 11）、未进入阶段 08 文件功能。
- 代码层风险（需真机确认）：
  - 三 fragment 的 `show/hide` + `commitNowAllowingStateLoss` 与 Activity 重建恢复是常规实现，但未在真机验证；如遇状态异常，回退方式是保留本文件描述的类，把页面改为 ViewPager2/单 Fragment 也可，不改协议/数据。
  - 固定触控高度（按钮 44–48dp、导航行 56dp、顶栏 44dp）在极大字体（≥200%）下可能限制文字；未验证。
  - `ContentDescription` 等由代码运行时设置，Lint 无法静态识别；若真机读屏有缺失，应在 XML 中补 `android:contentDescription`（不要写死文案，运行时覆盖或使用 `@null` + 代码设置）。
  - `bg_dashed_card` 虚线在部分硬件加速环境下可能退化为实线（仅装饰，不影响功能）。
  - 当前 `android/README.md` 仍是 Phase 06 描述（按指令未改）；`PHASE07-NOTES.md`（本文件）是 Android 侧事实记录，请 root 汇总进 `docs/roadmap/07-*.md` 并更新 README/CHANGELOG/HANDOFF。
  - 没有修改 `docs/`、`windows/`、`scripts/`、`tests/windows/`、`dist/`；工作区里 Windows 未提交修改来自其他 agent，与本轮 Android 改动无关。
- 需要 root/后续处理：更新 `docs/roadmap/07-*.md`、README、CHANGELOG、HANDOFF；在隔离设备/模拟器实测与补真实截图；是否将预览 APK 留作本地产物（未提交）；如需把 `android.shell.*` 同步到其他语言或改文案，只改 `locale/*.json` 即可；如需正式 `0.2.0` 版本号/签名/图标，按阶段 08+ 计划处理。

## 8. 改动清单（本轮，仅 android/** 与 locale）

**新增（main）**：`AppTab.java`、`ShellNavigation.java`、`ShellHost.java`、`FilesPlaceholderState.java`、`ForegroundPolicy.java`、`ClipboardHistory.java`、`ForegroundSession.java`、`ClipboardFragment.java`、`DeviceFragment.java`、`FilesFragment.java`、`PHASE07-NOTES.md`。
**新增（res）**：`layout/activity_shell.xml`、`layout/fragment_clipboard.xml`、`layout/fragment_device.xml`、`layout/fragment_files.xml`；`color/input_stroke.xml`；`drawable/{bg_chip,bg_dashed_card,bg_footer,bg_nav_active,bg_tile_card,bg_tile_teal,ic_check_circle,ic_check_small,ic_chevron_right,ic_edit,ic_info,ic_monitor,ic_nav_clipboard,ic_nav_device,ic_nav_files,ic_offline_link,ic_signal_brand}.xml`。
**修改**：`app/build.gradle`（versionCode 6 / versionName 0.2.0-preview.1）；`MainActivity.java`（重写为 shell）；`ClipAdapter.java`（Signal Paper 来源色）；`MediaStore.java`（+`clearAll()`）；`PairActivity.java`（+shell 启动 extras 与 onResume 一次性 auto-scan/focus-manual；扫码/手填/语言逻辑不变）；`SettingsActivity.java`（断开走 `ForegroundSession.disconnectAndForget()`）；`layout/activity_pair.xml`、`layout/activity_settings.xml`、`layout/activity_logs.xml`、`layout/item_clip_text.xml`、`layout/item_clip_image.xml`、`values/colors.xml`、`values/themes.xml`（Signal Paper）。
**删除**：`layout/activity_main.xml`（由 `activity_shell.xml` + fragment 布局取代）。
**新增（test）**：`ClipboardHistoryTest.java`、`ForegroundPolicyTest.java`、`ShellNavigationTest.java`、`FilesPlaceholderStateTest.java`（原有 8 个测试类未改、未删）。
**locale**：`locale/zh.json`、`locale/en.json` 仅末尾追加 38 个 `android.shell.*` key（未改已有 key）。
**未改**：`android/README.md`、`android/scripts/build-android.ps1`、`gradle*` 配置、`AndroidManifest.xml`、`mipmap*`/launcher icon 资源、`dist/`、`docs/`、`windows/`、`scripts/`、`tests/windows/`。


> **16:27 更新（root）**：为对齐共享 locale（Windows 文案在 APK 构建后变更），已重新运行 ndroid\scripts\build-android.ps1（BUILD SUCCESSFUL；JVM 12 类 66 例通过）；新 APK 8,603,620 B，SHA-256 505E237A839E4CFCC9053EFE17F49F31993184F9B2B96230BA9443C5D71546D7；ssets/zh.json/ssets/en.json 与根 locale 逐字节一致（417/417 keys）；SHA256SUMS/build-info 已同步。

---

# Phase 07-R1-2 返工：Android 防止旧分享被发到另一台电脑（2026-12-19，android-dev）

> 基线：`feature/phase07-app-shell` @ `e12309eac6c73ce8730ab2f70d034252664411c5`（未 commit/push；未部署；未进入 08）。
> 范围：`android/**`（+ `locale/zh.json`/`en.json` 仅追加 7 个 `android.share.*` key；+ 本文件与
> `android/PHASE07-R1-2-EVIDENCE.md`）。**未改** `android/README.md`、`docs/`、`windows/`、`scripts/`、`tests/windows/`、
> `HANDOFF/CHANGELOG/07 报告`。版本暂保持 `0.2.0-preview.1` / `versionCode 6`（root 统一 preview.2/7）。
> 完整失败/通过证据见 `android/PHASE07-R1-2-EVIDENCE.md`（先写失败用例、旧语义 seam 16 例中 12 例失败原文、修复后 16 类 113 例全过、验收点对照、未测项）。

## R1-2.1 结论

- 修复前（`e12309e`）：pending 记录无归属；进入剪贴板页无条件自动发送；工作线程在图片处理后才用
  `ApiClient.forStoredPairing()` 重读当前配对；401 回调不核对 binding；`reportUnauthorized()` 无 binding；
  `MediaStore` 旧下载/回调只按 clipId 管理。**用同一组 JVM 用例对旧行为 seam 实测：A 的旧文字/旧图片 pending
  在 401 或超时后切到 B，B 均收到 1 条**（详见证据文件 §2）。
- 修复后：**未重新确认时 B 收到 A 的旧文字 0 / 旧图片 0**；旧无绑定 pending 不自动发送；页面重建/进程重启不自动重发
  IN_FLIGHT；A 迟到成功/401 不改 B 历史、不断 B、不复活 A 缓存；首次配对后分享只发一次；同目标重试与向 B 主动新发保留。
- JVM：**16 类 / 113 例全过**（原 66 + 新 47：Delivery 22 / MediaCache 5 / Policy 10 / Prefs 10）。
- 构建：`scripts/build-android.ps1` BUILD SUCCESSFUL（APK 8,603,620 B @ 2026-12-19 17:00:57；SHA-256
  `FF2A4EFFFEBEC340AF9F191DCE7C5665B7E815223297EA2FBC67408FCDC6FB22`）；`lintDebug` 0 Error / 62 Warning；
  permissions 仍仅 INTERNET + CAMERA（+ AndroidX 签名级 receiver 权限）；`0.2.0-preview.1` / code 6；
  debug 签名证书不变；assets 与当前 locale 一致（424/424 keys；`android.share.*` 7 个）；dex 含新类。
- 无真机/模拟器（`adb devices` 空）：本项**仅 JVM（真实 `ApiClient` + 两个绑定 127.0.0.1 的本地假协议服务 + 受控线程/门）**
  验证；Android UI/真实 SharedPreferences/真实媒体位图/真机生命周期/真实 Windows 联调仍**未测**（见 R1-2.7）。

## R1-2.2 绑定标识与 pending 记录

- **`PairingBinding { receiverId, sessionId }`**（新纯 Java 类）：
  - `receiverId` = 规范化电脑地址 `host:port`（`ServerAddress.hostPort()`）；
  - `sessionId` = `savePairing()` 时新生成的随机 `p_<32 hex>`，**每次配对都轮换（即使同一电脑地址）**，
    `clearPairing()` 清除；旧版已配对但无 sessionId 的安装，在首次需要时生成并持久化一个稳定 id（不绑定任何旧 pending）；
  - **token 不在 PairingBinding/PendingShare 中，也不持久化副本**：token 仍只在 `lanclip_prefs.token`；
    `DeliveryCredentials{host,port,token}` 只在提交任务时从 Prefs 读入**内存**并交给该任务，从不落盘/不写日志（`toString` 掩码）。
- **`PendingShare`**（新纯 Java 模型）字段：`kind`（TEXT/IMAGE）、text/imagePath（沿用旧键）、`origin`、`binding`、
  `attempt`（IDLE/IN_FLIGHT）、`clientId`。
  - `origin = FIRST_SHARE`：本版本在**未配对时**收到分享后写入，明确表示「尚未选定接收方的新首次分享」；
  - `origin = BOUND`：已绑定 `(receiverId, sessionId)`；
  - `origin = LEGACY_UNKNOWN`：旧版只写了 `pendingKind/pendingText/pendingImagePath`（无新 key）→ 来源不明；
  - `attempt = IN_FLIGHT`：网络尝试前已把 claim（target + session + clientId）同步写入 Prefs；页面/进程重启不自动重发。
- **Prefs 新 key**（均只在本轮新增；旧 key 保留）：`pairingSessionId`、`pendingOrigin`、`pendingReceiverId`、
  `pendingSessionId`、`pendingAttempt`、`pendingClientId`。旧 `pendingKind/pendingText/pendingImagePath` 继续作为内容载体。
  新 pending 写入后 `pendingOrigin` 明确为 `first_share` / `bound`；旧记录缺 `pendingOrigin` → 读作 `LEGACY_UNKNOWN`。
  `savePairing()` 无 token 副本进 pending；`writePendingShare` 逐 key 清理不残留上一绑定字段；`clearPendingShare` 清全部新旧 pending key。
- **`PairActivity`**：`savePairing(...)` 成功后立即 `prefs.bindFirstShareAfterPairing()`——**只把 `FIRST_SHARE`+IDLE 的新首次分享**
  绑定到刚完成的这次配对；旧版/旧绑定记录绝不在这里重绑。`MainActivity.stashAndGoPair` 改为写
  `PendingShare.firstShareText/Image`（显式 FIRST_SHARE）。旧 `setPendingText/Image` 也写 FIRST_SHARE。
- **`PendingSharePolicy`**（纯决策）：
  | pending 状态 | 当前配对 | 决策 |
  |---|---|---|
  | null / FIRST_SHARE 且 current=null | — | `NONE` |
  | FIRST_SHARE（未绑定、IDLE） | 任意已配对 | `SEND_FIRST_SHARE`（claim 时绑定 current；PairActivity 已提前绑定则走 BOUND） |
  | BOUND 且 binding==current 且 IDLE | 同 receiver+同 session | `SEND_SAME_TARGET`（正常重试） |
  | BOUND 但 receiver 或 session 不匹配 / 已解除配对 | — | `CONFIRM_STALE_TARGET` |
  | LEGACY_UNKNOWN | — | `CONFIRM_LEGACY` |
  | IN_FLIGHT（任何 origin/binding） | — | `CONFIRM_UNFINISHED` |
  `bindFirstShareOnPairing` 只作用于 FIRST_SHARE+IDLE+无 binding；`claim` 固定 target、置 IN_FLIGHT、生成/复用 clientId；
  `restoreIdle` 同绑定恢复；`confirmToCurrent` 对「同绑定 IN_FLIGHT」保留 clientId（幂等重试），对旧目标/legacy 重置 clientId；
  `matchesClaim` 严格比对 kind + IN_FLIGHT + binding + clientId。

## R1-2.3 `ShareDeliveryEngine`（单一发送/pending 状态机）

`ClipboardFragment` 的发送、pending 自动发送、重试、401、提示全部委托给新纯 Java `ShareDeliveryEngine`（真实 `ApiClient` 为唯一 HTTP 实现；JVM 测试用同一 `ApiClient` 访问假服务）。关键不变量：

1. **提交时固定**：所有发送（直接分享/剪贴板发送/相册/自动 pending/显式确认）在 UI 线程先取 `store.currentBinding()`，
   再 `credentials.snapshot(binding)` 把 host/port/token 固定进 `DeliveryCredentials` 与 `Task`；**worker 不再读 Prefs/Store 取凭据**
   （只做 binding/claim 是否仍为当前的核对）。`ApiClient` 用捕获的 credentials 创建；旧任务即使越过检查也只会访问 A 的 host，不可能访问 B。
2. **网络前核对**：图片读取前、读取后、prepare 前/后、真正 POST 前都查 `isTaskValid`：`engine active && !task.cancelled &&
   currentBinding.equals(task.binding)`，且 pending 任务还要求 `store.pending` 仍是本次 claim（`matchesClaim`）。
   切换后旧 worker 停在 `return`（不向 A 或 B POST）；旧请求若已发出则只能到 A（原目标），不会到 B。
3. **回调 UI 前核对**：成功/失败/401/本地失败回调都在 UI 线程再次核对并移除 task；旧页面 `dispose()` 后 `active=false` 直接丢弃；
   非当前 binding 或 claim 已变 → 丢弃，**不改 pending、不加历史、不调用 listener、不处理 401**。
4. **pending 自动发送**：`onPageStarted` 只对 `SEND_SAME_TARGET` / `SEND_FIRST_SHARE` 调 `beginPendingAttempt`：
   先 `store.writePendingShare(claim{target, session, IN_FLIGHT, clientId})`（同步 commit）再提交任务；
   同一 engine 有 pending 任务在途时 `onPageStarted` 不重复开始。
   - 成功（仍当前且 claim 匹配）：清 pending、删除归属校验通过的 pending 图片、通知成功；
   - 可重试失败（NETWORK/TIMEOUT/SERVER）：`restoreIdle(stored)`（同 binding、保留 clientId）→ 下次进入页/重启可自动重试**同一目标**；
   - 401：先恢复 IDLE（保留旧 binding，供后续提示）→ `onUnauthorized(task.binding)` → Fragment 调
     `session.reportUnauthorized(binding)`；不会把 pending 清掉导致用户无提示，也不会自动发到新电脑；
   - 非重试失败/本地失败：清 claim + 归属校验删除 pending 图片；通知错误；
   - 绑定切换/claim 被改/页面销毁：不写 pending、不通知；pending 留在 IN_FLIGHT(old target) → 新配对下为 `CONFIRM_UNFINISHED` 提示。
5. **显式确认** `confirmPendingToCurrent()`：把 pending 重绑到当前 binding 并发起一次发送；同 binding 的 IN_FLIGHT 保留 clientId（服务端幂等），
   旧目标/legacy 用新 clientId；`discardPending()` 清记录 + 仅删除 `files/pending` 内归属校验通过的 `share_image*.raw`。
6. **取消**：`cancelInFlight()`（`onPairingInvalidated` 触发）对每个 task 置 `cancelled`、`future.cancel(true)`、`client.disconnectActive()`；
   `dispose()`（Fragment onDestroy）置 `active=false` + 取消 + 关线程池。pending 保持 IN_FLIGHT 供下次提示；不伪称已恢复。
7. **401 归属**：`ForegroundSession` 新增 `reportUnauthorized(PairingBinding from)`：先 `prefs.currentBinding()` 比对，
   不匹配则记日志忽略并返回 false；匹配才走原 `reportUnauthorized()`（清 pairing/历史/MediaStore）。原无参 `reportUnauthorized()`
   仅保留给 `SyncController`（其自身 generation/alive 已挡旧轮询回调）；任务路径全部走带 binding 版本。Fragment 的 `onUnauthorized(PairingBinding)`
   仅调用带 binding 版本；`copyImageToClipboard` 401 亦带请求时 binding。新增 `ForegroundSession.Listener.onPairingInvalidated()`，
   在 `reportUnauthorized`/`disconnectAndForget` 清理后通知（Fragment → `delivery.cancelInFlight()`；不通知 `onUnauthorized` 的显式断开只取消）。
8. **提示 UI（`ClipboardFragment`，字符串 7 个 `android.share.*`）**：`onPendingPrompt` → `MaterialAlertDialogBuilder`：
   - 标题「有一条分享还没发送 / An earlier share wasn't sent」；
   - STALE：原目标 `{target}` 与当前 `{current}` 明确写出，不会自动发送到当前电脑；
     LEGACY：来自旧版本、无法确认原定电脑，不会自动发送；
     UNFINISHED：上次发送到 `{target}` 未确认完成，不会自动重发到 `{current}`；
   - 负按钮「重新分享 / Share again」→ `delivery.discardPending()`（清记录 + 归属校验删除图片）→ 反馈 `android.share.pending_discarded`；
   - 正按钮「发送到当前电脑 / Send to this computer」→ 显式 `delivery.confirmPendingToCurrent()`（明确确认新目标，只发一次）；
   - 取消/返回键：保留 pending、不发送、键重置（下次 onStart 可再提示）；同一提示显示期间不重复弹；`onDestroyView/onDestroy` 释放 dialog。
   - `onPendingDiscarded` 只显示中性反馈；`onPageStarted` 对提示类绝不发起网络。
9. **旧 pending 升级**：Prefs 读旧 key → `LEGACY_UNKNOWN`；`PairActivity` 不绑定；`onPageStarted` 只弹 LEGACY 提示；
   用户「重新分享」或「发送到当前电脑」二选一。旧图片路径仍按 `files/pending/share_image.raw` 读取/清理；不存在的文件在用户确认时按本地失败处理（提示解码失败并清 claim）。
10. **旧版兼容/回退**：pending 内容仍是旧 `pendingKind/Text/ImagePath`，旧 APK 可读；但旧 APK 不识别绑定字段，会恢复其旧的自动发送缺陷——
    **回退到旧 APK 前必须先清除 pending**（旧版没有提示 UI）。新版本本身不会因旧 APK 写下的无绑定 pending 而自动投递。

## R1-2.4 `MediaStore` / 下载缓存代际（不复活旧缓存、不误删新回调）

- 新纯 Java **`MediaFileCache`** 承担下载/磁盘缓存；`MediaStore` 保留公开 API（`ensureFile/loadBitmap/invalidate/clearAll`、内存缩略图 LRU、Bitmap 解码）并委托它。
  - 请求时创建 `Fetcher`（`MediaStore` 的工厂在**调用线程** `ApiClient.forStoredPairing` 捕获凭据并固定 `ApiClient`；worker 不重读配对）。
  - 每次 `ensureFile` 一个 `Download{attemptId, generation, clipId, fetcher, callbacks}`；**同代**同 clipId 合并回调；`clearAll()`：
    generation++、清 waiting、对所有 active fetcher 调 `cancel()`（`ApiClient.disconnectActive()`）、删除**仅本应用 media 目录内直接普通文件**（子目录/外部文件不动）。
  - 下载写唯一临时文件 `clipId + ".part-" + attemptId + "-" + generation`；lock 内提交：若 `generation` 已变 → 仅删自己的 temp、不写 target、不碰等待表；
    提交后/错误/回调运行前都再查 generation；旧 `Download` 完成只按对象身份移除自己，`waiting.remove(clipId, d)` 不会移除新代同 id 的 Download；回调列表属于各自 Download。
  - `MediaStore.loadBitmap` 额外：捕获请求代际；解码后先查 generation 再 `memory.put`（`synchronized(memoryLock)`），主线程交付前再查；旧代不写缩略图、不删 B 的新缓存文件；
    decode 失败只删除仍属当前代际的文件。`clearAll()` 先 bump cache generation，再 evict memory（旧 decode 在锁内检查 generation 后不会回填）。
  - `ClipboardFragment.copyImageToClipboard`：`copying` 键改为 `sessionId|clipId`；回调再查 `prefs.currentBinding()` 是否仍为请求时的 binding；401 调 `session.reportUnauthorized(binding)`；
    `onHistoryCleared` 清 copying。MediaStore 已丢弃旧代回调；双重保护避免旧 A 拷贝写 B 剪贴板/提示。
  - 文件归属：pending 图片仅允许删除 `files/pending/` 直接子文件且名字为 `share_image.raw` / `share_image_*.raw`（`PendingShareFiles`，拒绝 `..`/外部/嵌套/其他名）；
    media 临时文件均在本应用 `files/media` 内以唯一名创建、只删自己（`MediaFileCacheTest` 断言 outside-keep.txt 与子目录保留）。

## R1-2.5 改动文件（仅本轮）

**新增 main（8）**：`PairingBinding.java`、`DeliveryCredentials.java`、`PendingShare.java`、`ShareStore.java`、`PendingSharePolicy.java`、`PendingShareFiles.java`、`ShareDeliveryEngine.java`、`MediaFileCache.java`。
**修改 main（7）**：`ClipboardFragment.java`（发送/pending/提示/复制接入 engine；remove 旧 submit/pending 代码）；`Prefs.java`（session + pending 新字段 + 同步 bind + `ShareStore` 实现 + 包内测试构造）；`PairActivity.java`（save 后 bindFirstShare）；`MainActivity.java`（stash 写 FIRST_SHARE marker）；`ForegroundSession.java`（`reportUnauthorized(binding)`、`onPairingInvalidated`）；`MediaStore.java`（委托 MediaFileCache + 缩略图代际）；`ApiClient.java`（`java.util.Base64` 替换 Android Base64 以便 JVM 真实 HTTP 测试；新增包内 timeout 构造，生产超时不变；协议不变）。
**新增 tests（8 个文件：4 个测试类 + 4 个夹具）**：`PendingShareDeliveryTest.java`(22)、`MediaFileCacheTest.java`(5)、`PendingSharePolicyTest.java`(10)、`PendingSharePrefsTest.java`(10) + `FakeClipServer.java`、`FakeSharedPreferences.java`、`InMemoryShareStore.java`、`ManualUiExecutor.java`。
**新增文档/证据（2）**：`android/PHASE07-R1-2-EVIDENCE.md`、本节（追加到 `PHASE07-NOTES.md`）。
**locale（2）**：`locale/zh.json`、`locale/en.json` 追加 7 个 `android.share.*` key（`pending_stale_title`、`pending_stale_body`、`pending_legacy_body`、`pending_unfinished_body`、`pending_send_here`、`pending_reshare`、`pending_discarded`）；未改已有 key；当前 424/424（`android.share.*` 7、`android.shell.*` 38）。
**未改**：`android/README.md`、`docs/**`、`windows/**`、`scripts/**`、`tests/windows/**`、`dist/**`、`AndroidManifest.xml`、gradle 配置/wrapper、launcher/mipmap、版本（仍 0.2.0-preview.1/code6）。

## R1-2.6 复验命令（本机实际执行）

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip\android
$env:JAVA_HOME='C:\Android\jdk'; $env:ANDROID_HOME='C:\Android\Sdk'; $env:ANDROID_SDK_ROOT='C:\Android\Sdk'
.\gradlew.bat testDebugUnitTest --console=plain       # 16 类 113 例全过（可先删 app\build\test-results 强制重跑）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-android.ps1
# APK: C:\Users\zpw\Desktop\myApps\lanclip\android\build\outputs\LanClip-android.apk
#      SHA-256 FF2A4EFFFEBEC340AF9F191DCE7C5665B7E815223297EA2FBC67408FCDC6FB22, 8,603,620 B, 2026-12-19 17:00:57
#      assets 与根 locale 一致（424/424）；versionCode 6 / 0.2.0-preview.1
.\gradlew.bat lintDebug --console=plain                # 0 Error / 62 Warning
adb devices                                             # 空 → 真机/模拟器未测
```
隔离交付（本轮新建，不覆盖 root 16:27 的 `phase07\android`）：
`C:\Users\zpw\AppData\Local\LanClipTrayAB\phase07-r1\android\`（APK、`SHA256SUMS.txt`、`build-info.txt`、`PHASE07-NOTES.md`、`PHASE07-R1-2-EVIDENCE.md`）。

## R1-2.7 未测 / 风险（必须保留，不得写成真机通过）

- **无真机/模拟器**（`adb devices` 空；未安装 emulator；未触真实系统剪贴板/真实配对/真实用户数据；未部署）。
- 仅 JVM 验证发送/pending/缓存核心（真实 `ApiClient` → 本地 127.0.0.1 假服务 + 受控门）；以下 **未运行验证**：
  - `ClipboardFragment` 提示 dialog 的实际显示/点击/中英文排版/隐藏 tab 上弹窗/与 Activity 销毁时序；
  - `ForegroundSession.reportUnauthorized(PairingBinding)`/`onPairingInvalidated` 的真实主线程调度与 `SyncController` 联调；
  - 真实 Android `SharedPreferences` 文件实现（用 `FakeSharedPreferences` 测同一 `Prefs` 映射；`commit()` 同步语义已按真实 API 模拟）；
  - `MediaStore` 的 Bitmap/LruCache 缩略图路径与 `ClipImageProvider` 真实读取（`MediaFileCache` 下载/清理有 JVM 测试；Bitmap 仅静态审阅）；
  - 真机 Android 进程被杀/重启后的恢复（用复制 store 到新 Harness 模拟重启）；真机 Fragment/Activity 重建（用 dispose + 新 engine 模拟页面重建）；
  - 相机配对、SAF 选图、系统分享/剪贴板、真实 URI、与 Windows 客户端端到端。
- **服务端幂等限制**：重试复用 clientId 依赖服务端幂等表；Windows `ClipServer.cs` 的 `_idempotency` 是进程内 map。若服务端重启后对「已成功但客户端未确认」的旧请求做显式重试，仍可能重复；本测试假服务模拟了幂等表。
- **降级风险**：旧 APK 不识别绑定字段，会按其旧逻辑自动发送 pending；回退旧版本前须先清除 pending（旧版无提示）。新版本不读取旧版未绑定的 pending 自动发送。
- `PendingSharePolicy` 保留 `SEND_FIRST_SHARE` 的兜底（若 FIRST_SHARE 未在 PairActivity 绑定而页面已配对 current，则绑定当前后发送）；正常流程 PairActivity 已在保存配对时绑定。若未来有其它配对入口，应在配对成功处调用同一个 `bindFirstShareAfterPairing()`。
- `ApiClient.java` 的 Base64 实现由 `android.util.Base64` 换成 `java.util.Base64`（minSdk 26 支持；无换行等价 NO_WRAP；协议字节不变）；新增包内 timeout 构造仅测试用。真实 Windows 服务联调未做。
- 版本未 bump（root 统一 preview.2/7）；`phase07\android` 旧交付目录保留 root 16:27 构建（SHA 505E…），本轮 R1 APK 在 `phase07-r1\android` 与 `android\build\outputs`；root 最终需用同一代码提交重建 preview.2 并更新 docs/HANDOFF/CHANGELOG/README 与截图（Android 截图仍缺）。
