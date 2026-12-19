# Phase 07-R1-2 · Android 旧分享隔离 — 失败用例与修复后证据

> 分支 `feature/phase07-app-shell`，基线 `e12309eac6c73ce8730ab2f70d034252664411c5`。
> 环境：Windows + JVM 单元测试（`C:\Android\jdk` Temurin 21.0.13.1+1-LTS / Gradle 8.13 / AGP 8.13.2），
> **无设备、无模拟器、无真实系统剪贴板、无外网**：两个仅绑定 `127.0.0.1:0` 的本地假协议 v1 服务
> （`FakeClipServer`，plain `ServerSocket`）、手动 UI 队列（`ManualUiExecutor`）、
> `CountDownLatch` 图片处理门与 HTTP 响应门。所有内容为合成字符串/字节。

## 1. 修复前静态定位（`e12309e`）

| 位置 | 旧行为 |
|---|---|
| `ClipboardFragment.java:538-543` `isRetryable` | `NETWORK/TIMEOUT/SERVER/UNAUTHORIZED` 都算可重试。 |
| `ClipboardFragment.java:769-784` `onSendFailure` | 先 `finishPendingFailure(isRetryable(error))`（401 也恢复 pending）再 `session.reportUnauthorized()`；worker 成功/失败回调不校验它属于哪个配对。 |
| `ClipboardFragment.java:878-909` `maybeSendPendingShare` | 读 `pendingKind/Text/ImagePath`，**先 clear 再无条件自动发送**；没有 receiver / session / origin / attempt 概念。 |
| `ClipboardFragment.java:629-745` `submitText/submitImage` | 工作线程在图片处理完成后才 `ApiClient.forStoredPairing(appContext)`（`:655`、`:694`）→ 切换电脑后旧内容读取 **B 的 host/port/token** 并被 POST 给 B。 |
| `Prefs.java:146-185` | pending 仅有 kind/text/imagePath；没有绑定、尝试状态、幂等 clientId；`clearPairing` 不清 pending。 |
| `ForegroundSession.java:264-280` `reportUnauthorized` | 无 binding 参数；任何晚到的 401 都可能清掉「当时的」配对（切换后即 B）。`clearLocalData` 不清 pending。 |
| `MediaStore.java:90-189, 284-304` | `waitingFiles` 只按 clipId；`clearAll()` 只清 map + 删文件；旧下载返回后仍写 target 并 `waitingFiles.remove(clipId)`，可能重建旧缓存、移除 B 的同 id 回调；worker 发送前重新 `forStoredPairing`。 |
| `PairActivity.java:308`、`MainActivity.java:500-570` | 配对仅保存 token/deviceId/...，分享暂存只写 kind/text/path；两者之间没有绑定步骤。 |

## 2. 先写失败用例（同一套 JVM 用例，对“旧行为等价 seam”运行）

为了能先用 JVM 复现旧行为，先把发送/pending 逻辑抽到 `ShareDeliveryEngine` 的可测试边界，**初版逐条保留旧语义**
（pending 无绑定、`onPageStarted` 无条件自动发送、worker 发送时重读当前配对凭据、401 用回调当时的配对、失败恢复 pending 等）；
没有改 Android UI/配对流程。用同一组期望安全的用例运行：

- 命令：`gradlew.bat -p android testDebugUnitTest --tests com.lanclip.app.PendingShareDeliveryTest`
- **修复前：16 tests completed, 12 failed**（4 条正向对照通过：首次文字/图片分享各一次、用户向 B 新发文字/图片）。
- 失败明细（JUnit 输出原文摘要；`before-fix` XML 当时复制为本地构建产物 `TEST-...PendingShareDeliveryTest.before-fix.xml`，随 `test-results` 目录在最终重跑前已清理，本文件保留原文）：

| 用例 | 修复前实测失败信息 |
|---|---|
| `textPending401_thenRepairToB_doesNotSendOldTextToB` | `B must receive 0 copies of A's old text expected:<0> but was:<1>` |
| `imagePending401_thenRepairToB_doesNotSendOldImageToB` | `B must receive 0 copies of A's old image expected:<0> but was:<1>`（该次旧代码另触发 17 字节图片内容；断言长度已修正为输入长度） |
| `textPendingTimeout_thenManualSwitchToB_doesNotSendOldTextToB` | `B must receive 0 copies after A timed out expected:<0> but was:<1>` |
| `imagePendingTimeout_thenManualSwitchToB_doesNotSendOldImageToB` | `B must receive 0 copies after A's image timed out expected:<0> but was:<1>` |
| `legacyPending_neverAutoSends_promptsAndExplicitConfirmSendsOnce` | `legacy pending must not be auto-delivered expected:<0> but was:<1>` |
| `legacyPendingImage_discardClearsOwnedFileWithoutSending` | `expected:<0> but was:<1>`（旧代码直接向 B 发送旧图） |
| `staleBoundPending_asksAndOnlyExplicitConfirmSendsToBOnce` | `expected:<0> but was:<1>`（旧代码直接向 B 发送绑定 A 的 pending） |
| `pendingImageProcessingSwitchToB_noPostAndBOnlyPrompts` | `expected:<0> but was:<1>`（图片处理中切 B，旧 worker 用 B 凭据 POST） |
| `directImageProcessingSwitchToB_neverReadsBCredentialsOrPostsToB` | `switch during image processing must not POST to B expected:<0> but was:<1>` |
| `lateSuccessFromA_afterSwitchToB_doesNotModifyBHistoryOrUi` | `A's late success must not call the success/UI callback` |
| `late401FromA_afterSwitchToB_doesNotDisconnectB` | `A's late 401 must not be reported as a current-session 401` |
| `sameTargetRetry_afterRetryableFailure_reusesClientIdAndSendsToAOnly` | `retry of the same pending must reuse the idempotency key expected:<a[…] > but was:<a[…] >`（旧代码每次重试新 clientId） |

正向对照在修复前即通过（说明测试夹具能走通真实 `ApiClient`/假服务，不是全盘失败）：
`firstShareAfterPairing_sendsExactlyOnceToA`、`firstShareImageAfterPairing_sendsExactlyOnceToA`、
`userNewSendToB_afterSwitch_succeedsAndNeverTouchesA`、`firstShareImageAfterPairing_newImageSendToBAlsoWorks`。

> 说明：这是把 `e12309e` 的发送/pending 行为**机械抽取**后的旧语义 seam，不是设备运行；旧代码的
> 行号见 §1。没有真实误发事故被观察到，也没有在真机/真实 Windows 配对数据上运行过这些用例。

## 3. 修复后结果（最终代码）

先运行 `PendingShareDeliveryTest` 16/16，随后扩展用例并全量运行：

| 测试类 | 例数 | 结果 |
|---|---|---|
| `PendingShareDeliveryTest`（真实 `ApiClient` → 两个本地假服务 + 受控等待点） | 22 | 全过 |
| `MediaFileCacheTest`（下载/clearAll 代际，受控 Fetcher 门） | 5 | 全过 |
| `PendingSharePolicyTest`（纯策略/归属） | 10 | 全过 |
| `PendingSharePrefsTest`（内存 SharedPreferences fake：旧 pending 升级/绑定/不复制 token） | 10 | 全过 |
| 既有 12 类（原有 66 例） | 66 | 全过 |
| **合计** | **16 类 / 113 例** | **113 pass / 0 fail / 0 error** |

最终命令与输出（2026-12-19）：
- `gradlew.bat -p android testDebugUnitTest`：删旧 test-results 强制重跑 → **BUILD SUCCESSFUL in 12s**；16 类 113 例。
- `powershell -NoProfile -ExecutionPolicy Bypass -File android\scripts\build-android.ps1` → **BUILD SUCCESSFUL in 12s**；
  APK 8,603,620 B @ 17:00:57。
- `gradlew.bat -p android lintDebug` → **BUILD SUCCESSFUL in 44s**；0 Error / 62 Warning（与 R1 前相同总数；新增的 `ApplySharedPref`
  为 pending 绑定/claim 故意同步 `commit()`，以确保写盘完成后再提交网络；其余为既有）。
- APK SHA-256：`FF2A4EFFFEBEC340AF9F191DCE7C5665B7E815223297EA2FBC67408FCDC6FB22`；
  `0.2.0-preview.1` / versionCode 6（按要求暂不 bump，root 统一 preview.2/7）；权限仍仅 INTERNET + CAMERA（+ AndroidX 签名级 receiver 权限）；debug 签名证书不变；assets 与当前 locale 一致（zh 424 / en 424，其中 `android.share.*` 7 个）。

## 4. 用例 → 验收点对照

| 验收点 | 覆盖用例 |
|---|---|
| A 的 pending（文字）401 → 重配 B → B 旧文字 = 0，且提示而非自动发送 | `textPending401_thenRepairToB_doesNotSendOldTextToB` |
| A 的 pending（图片）401 → 重配 B → B 旧图片 = 0，提示而非自动发送 | `imagePending401_thenRepairToB_doesNotSendOldImageToB` |
| A 超时后手动切 B：文字/图片 B 均 0；A 迟到响应不改 B/历史 | `textPendingTimeout_thenManualSwitchToB_doesNotSendOldTextToB`、`imagePendingTimeout_thenManualSwitchToB_doesNotSendOldImageToB` |
| 图片处理中切换：不读 B 凭据、不向 A/B POST、不写 UI/历史 | `directImageProcessingSwitchToB_neverReadsBCredentialsOrPostsToB`、`pendingImageProcessingSwitchToB_noPostAndBOnlyPrompts` |
| A 迟到成功：不改 B 历史/UI、不清 B 的 pending | `lateSuccessFromA_afterSwitchToB_doesNotModifyBHistoryOrUi`、`lateSuccessFromA_forPendingClaim_doesNotClearOrRebindPendingAfterSwitchToB` |
| A 迟到 401：不断 B、不改 B、不报当前会话 401 | `late401FromA_afterSwitchToB_doesNotDisconnectB`、`late401FromA_forPendingClaim_doesNotDisconnectBOrTouchPending` |
| 当前会话真实 401 仍按绑定清理 | `currentDirect401_reportsTheTasksOwnBindingOnly`（+ 401 用例的 `onUnauthorized` 断言） |
| 旧版无绑定 pending 不自动发送；显式确认才发送一次；可清除 | `legacyPending_neverAutoSends_promptsAndExplicitConfirmSendsOnce`、`legacyPendingImage_discardClearsOwnedFileWithoutSending` |
| 绑定到 A 的 pending 在 B 下不自动发送；显式确认发一次 | `staleBoundPending_asksAndOnlyExplicitConfirmSendsToBOnce` |
| 页面重建：IN_FLIGHT 不自动重发；旧页面回调不生效；显式重试复用 clientId 且幂等 | `pageRebuild_inFlightPendingIsNotAutoResent_andExplicitRetryIsIdempotent` |
| 进程重启：IN_FLIGHT 仅提示；同 A 的 BOUND+IDLE 只自动重试 A | `processRestart_inFlightPendingIsPromptedNotAutoSent_andExplicitRetryIsIdempotent`、`processRestart_boundIdlePendingAutoRetriesOnlyToSameComputer` |
| 旧 pending 升级（只有 pendingKind/Text/ImagePath）→ 来源不明、禁止绑定/自动发送 | `legacyPendingUpgradeIsOriginUnknown_andNeverBoundByPairing`、`legacyImagePendingUpgradeKeepsItsStashPath_originUnknown`、`oldBoundPending…`、`oldStyleSetters…` |
| 同目标重试保留且复用 clientId | `sameTargetRetry_afterRetryableFailure_reusesClientIdAndSendsToAOnly`、`pairingBindsTheNewFirstShareToItsReceiverAndSession` |
| 首次分享（文字/图片）配对后只发一次 | `firstShareAfterPairing_sendsExactlyOnceToA`、`firstShareImageAfterPairing_sendsExactlyOnceToA` |
| 用户主动向 B 新发文字/图片正常 | `userNewSendToB_afterSwitch_succeedsAndNeverTouchesA`、`firstShareImageAfterPairing_newImageSendToBAlsoWorks` |
| 下载中 clearAll：旧下载不重建 A 缓存、不误删 B 同 id 回调、不交付旧回调；B 内容正确 | `MediaFileCacheTest.oldDownloadReturningAfterClearAllCannotRebuildCacheOrRemoveNewSameIdCallbacks`、`oldDownloadErrorAfterClearAllIsDroppedAndDoesNotAffectNewDownload` |
| clearAll 尽力取消旧 fetcher；旧回调被抑制；无 stale temp | `clearAllCancelsActiveFetcherAndSuppressesItsCallbacks`、`concurrentCallersForSameClipInOneGenerationShareOneFetchAndAllCallbacksFire`、`cachedFileFastPathIsGenerationChecked` |
| 只清理自己的文件（路径/名字/父目录校验；外部/嵌套/其他名不动） | `PendingSharePolicyTest.pendingImageCleanupOnlyTouchesFilesInsideOurPendingDirectory`、`MediaFileCacheTest`（outside-keep.txt / subdir 断言） |
| 不额外持久化 token；pending 绑定 receiver/session/clientId | `PendingSharePrefsTest.newFirstShareRoundTripsAsUnboundFirstShare_withoutToken`、`pairingBindsTheNewFirstShareToItsReceiverAndSession`、`savePairingCreatesFreshSessionAndClearRemovesIt` |
| 纯策略决策/绑定/claim/确认/归属 | `PendingSharePolicyTest` 10 例 |

## 5. 未验证（无设备/模拟器，如实列出）

- 所有 Android 运行时路径：`ClipboardFragment` 的 alert dialog 实际显示/按钮点击、中文/英文排版；
  `Prefs` 真实 `SharedPreferences` 文件落盘（JVM 用内存 fake 验证映射，不等于 Android 文件实现）；
  `ForegroundSession.reportUnauthorized(PairingBinding)` 与 `onPairingInvalidated` 的真实主线程/Handler 调度；
  `MediaStore` 的 Bitmap 内存缩略图代际路径（`LruCache`/`BitmapFactory` 无法在纯 JVM 运行；仅静态审阅 + 下载缓存
  `MediaFileCache` 有 JVM 测试）；`ApiClient` 对真实 Windows 服务器（仅本地假服务）。
- 真机上的分享冷/热启动、SAF 选图、剪贴板敏感标记、系统 URI、相机配对、Android 进程被系统杀死后的
  真实 `SharedPreferences` 恢复（本测试用「复制 store 快照到新 Harness」模拟重启）。
- 真实服务器幂等：重试复用 clientId 依赖服务端幂等缓存（Windows `ClipServer.cs` 的 `_idempotency` 为进程内；
  服务端重启/清空缓存后，极端情况下「已成功但客户端未确认」的显式重试仍可能重复；本测试的假服务模拟了幂等表）。
- 旧版本回退：若降级回 0.2.0-preview.1 旧 APK，旧代码仍只读 `pendingKind/Text/ImagePath` 且不识别新绑定字段，
  会把 pending 自动发给当时配对——这是旧二进制的已知缺陷，本轮无法在旧二进制内修复；回退前应先清除 pending。
- 未改协议 v1、明文 HTTP、包名、权限、文件功能；未改 `windows/`、`scripts/`、`tests/windows/`、`docs/`、README/HANDOFF/CHANGELOG；
  未 commit/push；未部署；未在真实用户数据上运行。
