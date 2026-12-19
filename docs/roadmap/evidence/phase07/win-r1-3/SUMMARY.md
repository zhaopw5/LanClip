# R1-3 — Windows UI responsiveness under continuous sync (win-dev evidence)

Phase 07-R1 rework, item **R1-3**. Branch `feature/phase07-app-shell`, base commit `e12309e`
(`0.2.0-preview.1+e12309eac6c73ce8730ab2f70d034252664411c5`; the root will bump to preview.2).
No commit/push/deploy by win-dev; working tree changes are listed at the end.

## TL;DR

- **Unfixed baseline (with safety seam + telemetry only)** rebuilt `ClipboardHistoryView` **from scratch for
  every incoming clip** (101/101/103 full rebuilds for 100 messages; list rebuild avg 28 ms, max 60–62 ms at
  N≈100), reset the scroll position on every rebuild, and starved the 500 ms shell timer: **797 ms** max gap
  at the same ~14.3 msg/s replay rate, and **4500 ms** with `[WARN] UI timer stalled for 4500ms` in a burst
  replay (25 ms schedule, 21.5 msg/s accepted).
- **Fixed build** coalesces `HistoryChanged` into the existing 500 ms shell timer (≤2 refreshes/s), updates the
  list **incrementally** (only new cards are measured; unchanged wrapped lines/layout/thumbnails are reused and
  only shifted), preserves the reading position (scroll anchor) and the selected clip by id, and converts the
  sidebar/link controls to real owner-drawn `Button`s with stable `AutomationId`s (`nav-clipboard`, …).
  Same replays: **500 ms** max timer gap in every round / **0** `UI timer stalled` warnings; 2 full rebuilds +
  14–19 incremental updates (avg 5–6 ms, max 13 ms); **0** scroll resets, 17/17 scroll-preserved updates,
  **0** selection losses; 100/100 ordered, unique, SHA-256-matched clips; no echo, no OS clipboard access.
  Burst replay: 100 messages in 2654 ms (37.7 msg/s) with 500 ms max gap (baseline: 4646 ms, 4500 ms stall).
- The original **6890 ms** reading came from a non-safe QA run with real OS clipboard writes/echo events.
  In safe mode the same 14.3 msg/s replay did **not** reproduce 6890 ms (max 797 ms); the burst replay
  reproduced a **4500 ms `UI timer stalled`** warning of the same class on the unfixed build. We do not claim
  an exact reproduction of 6890 ms, and OS-clipboard write/echo cost is not measured in safe mode.

## Artifacts

| | before (seam+telemetry only, UI unchanged) | after (fixed) |
|---|---|---|
| directory | `%LOCALAPPDATA%\LanClipTrayAB\phase07\win-r1\artifact-before` | `%LOCALAPPDATA%\LanClipTrayAB\phase07\win-r1\artifact-after` |
| `LanClip.exe` SHA-256 | `5E55D7521C2820DE3CD3E8CB5AD1B95CB1CD867F666FAF9DB3BBF497831D8F1C` | same |
| `LanClip.dll` SHA-256 | `25BF8709F051CA9D09D0535EE706682D7F34C6FD9F4918B59960A16AE239D94E` | `F8E23D8666BC60E342E0A5D98E7C6F92B9C9B2DB31DCF6396A8E0D3CB5489876` |
| ProductVersion | `0.2.0-preview.1+e12309eac6c73ce8730ab2f70d034252664411c5` | same |
| build | `scripts\build-windows.ps1 -OutputDir …`; `dotnet build windows\LanClip.Windows.csproj -c Release` → 0 warnings / 0 errors | same |

Published from the same source tree; `LanClip.exe` is the apphost stub and is byte-identical. Each stress round
launches a fresh copy from its run root, a fresh data dir (synthetic device token + `settings.json`), and a
free loopback port with `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` and `LANCLIP_TEST_UI_TELEMETRY=1`.

## Method (safe, no OS clipboard access)

Harness: `tests/phase07/win-ui-stress.ps1`; docs: `tests/phase07/win-ui-stress.README.md`.

- Every run: 3 rounds × 100 synthetic `POST /api/clips` (text, 1–5 phrase repeats → 1–4 wrapped lines,
  unique text/clientId; SHA-256 compared with stored `history.json`), one round (the last) interleaves
  scrolling, click-selection/copy-from-history and page switches (文件传输→设备→剪贴板 at msg 35;
  设备→剪贴板 at msg 75) via posted Win32 messages on the real list/nav HWNDs.
- **Fixed-schedule replay**: 70 ms nominal interval → ~14.3 msg/s accepted in both builds (the recorded
  non-safe burst was 100 in 6.78 s = 14.7/s). The last round's action time restarts the schedule (no catch-up
  burst). `IntervalMs=25` was used as an extra burst/overload probe.
- No clipboard content API is used: only `GetClipboardSequenceNumber()` before/after (weak supporting
  evidence; unchanged in all rounds) plus the seam log lines (see README). The harness never calls
  `Get-Clipboard`/`Set-Clipboard` and does not run old `tests/phase07/*` scripts.
- Telemetry is written by the app only when `LANCLIP_TEST_UI_TELEMETRY=1`: `tick`, `clip_ui`, `history_changed`,
  `history_reload`, `list_set`, `list_update`, `list_relayout`, `list_scroll`, `list_select`, `list_copy`,
  `navigate`, `notice` (no text/content/tokens; verified by scanning all result/telemetry/log files — only
  `data\history.json`, the app's own synthetic history, contains the synthetic text).
- Both builds use the identical harness, data shape, pacing, settle (2.5 s) and close path
  (SC_CLOSE → `退出程序`; fallback own PID) and the identical telemetry hooks; the only difference is the UI fix.

## Fixed-rate result — 70 ms schedule, 3 rounds each

Rounds 1–2 pure continuous sync; round 3 interleaved (scroll + select + nav). `INT` = interleaved.

| metric | before R1 | before R2 | before R3 INT | after R1 | after R2 | after R3 INT |
|---|---|---|---|---|---|---|
| messages sent / HTTP 201 | 100 / 100 | 100 / 100 | 100 / 100 | 100 / 100 | 100 / 100 | 100 / 100 |
| send duration → rate | 7039 ms → 14.21/s | 7008 ms → 14.27/s | 9606 ms → 10.41/s | 6971 ms → 14.35/s | 6948 ms → 14.39/s | 9383 ms → 10.66/s |
| avg request ms | 37.7 | 37.1 | 36.2 | 7.7 | 7.3 | 7.2 |
| history count / ordered / sha matched | 100 / ✓ / 100 | 100 / ✓ / 100 | 100 / ✓ / 100 | 100 / ✓ / 100 | 100 / ✓ / 100 | 100 / ✓ / 100 |
| max tick gap (`gap_ms`) | **797 ms** | 562 ms | 531 ms | **500 ms** | 500 ms | 500 ms |
| `UI timer stalled` warnings | 0 | 0 | 0 | 0 | 0 | 0 |
| `history_reload` (per s; max/s bucket) | 101 (14.35/s; 15) | 101 (14.41/s; 15) | 103 (10.72/s; 15) | 16 (2.30/s; 2) | 16 (2.30/s; 2) | 21 (2.24/s; 2) |
| `list_set` full rebuilds (avg / max ms) | 101 (27.9 / 60) | 101 (27.8 / 51) | 103 (27.4 / 50) | 2 (1.5 / 2) | 2 (1.5 / 2) | 2 (1.5 / 2) |
| `list_update` incremental (avg / max ms) | — | — | — | 14 (5.5 / 13) | 14 (5.5 / 13) | 19 (5.0 / 13) |
| `clip_ui` age max (UI event lag) | 12 ms | 12 ms | 12 ms | 12 ms | 14 ms | 12 ms |
| `navigate` count / max handler ms | 0 / — | 0 / — | 5 / 53 | 0 / — | 0 / — | 5 / 65 |
| scroll events / select / copy | 0 / 0 / 0 | 0 / 0 / 0 | 24 / 3 / 3 | 0 / 0 / 0 | 0 / 0 / 0 | 24 / 3 / 3 |
| scroll resets after scroll (`scroll_before>4→scroll_after≤4`) | 0 | 0 | **3** | 0 | 0 | **0** |
| scroll-preserved updates | 0 | 0 | **0** | 0 | 0 | **17** |
| selection lost updates | 0 | 0 | 0 | 0 | 0 | 0 |
| acceptance | pass | pass | **FAIL: scroll preservation** | pass | pass | **pass** |

Fixed-rate acceptance summary: before `allPass=False` (R3 fails `scrollPreservedWhileUpdating`; R1/R2 pass),
after `allPass=True` (all 6 rounds pass; `-RequirePass` exit 0).

Per-round `result.json` also records top-5 tick gaps, per-second reload buckets, clipboard safety counters
(`listenerRegistered=0`, `echoIgnored=0`, `wroteToPcClipboard=0`, `serverAppliedToPc=0`,
`serverApplySuppressed=100`, `serverReceived=100`, `suppressedWrites=100+copy clicks`, `seamLogged=true`,
app/server WARN/ERROR=0), and `clipboardSeqUnchanged=true` in every round.

## Burst / overload probe — 25 ms schedule, 2 rounds each

Same harness; round 1 pure, round 2 interleaved. This is the safe reproduction of the timer-starvation class.

| metric | before R1 | before R2 INT | after R1 | after R2 INT |
|---|---|---|---|---|
| send duration → rate | 4646 ms → 21.52/s | 7221 ms → 13.85/s | **2654 ms → 37.68/s** | **5286 ms → 18.92/s** |
| avg request ms | 43.8 | 42.3 | 9.8 | 8.4 |
| history / ordered / sha matched | 100 / ✓ / 100 | 100 / ✓ / 100 | 100 / ✓ / 100 | 100 / ✓ / 100 |
| **max tick gap** | **4500 ms** | 1157 ms | **500 ms** | **500 ms** |
| `UI timer stalled` WARN | **1 × 4500 ms** (17:10:53.270) | 0 | 0 | 0 |
| `history_reload` (per s; max bucket) | 101 (21.74/s; 26) | 103 (14.26/s; 20) | 7 (2.64/s; 2) | 13 (2.46/s; 3) |
| `list_set` full (avg / max ms) | 101 (28.0 / 62) | 103 (28.0 / 62) | 2 (2.5 / 4) | 2 (3.0 / 5) |
| `list_update` (avg / max ms) | — | — | 5 (15.0 / 27) | 11 (6.9 / 22) |
| `clip_ui` age max | 15 ms | 14 ms | 21 ms | 13 ms |
| `navigate` count / max ms | 0 / — | 5 / 60 | 0 / — | 5 / 56 |
| scroll resets / preserved / sel lost | 0 / 0 / 0 | **3 / 0** / 0 | 0 / 0 / 0 | **0 / 10** / 0 |
| acceptance | **FAIL: max gap 4500 > 1500** | **FAIL: scroll preservation** | **pass** | **pass** |

Interpretation: with the unfixed build, each clip triggers a full O(n) list rebuild + full re-wrap of all text
cards (28 ms avg / 62 ms max at n≈100) on the UI thread; when messages queue faster than the UI can rebuild,
the 500 ms `WM_TIMER` is starved for seconds (4500 ms logged here; the original non-safe reading was 6890 ms).
After the fix the UI does ≤2 batched incremental updates per second (5–27 ms each, only new cards measured),
so the same overload keeps the timer at its 500 ms cadence and the app accepts the 100 messages much faster
(37.7 vs 21.5 msg/s; interleaved 18.9 vs 13.9 msg/s) — input is not throttled by the app.

## Behaviour of the fix (what changed)

1. `windows/UI/Pages/ClipboardPage.cs`
   - `OnHistoryChanged` now only marks `_historyDirty` (no immediate `RefreshView`); the existing 500 ms
     `ShellForm` timer performs one coalesced refresh (≤2/s). `OnActivated` still refreshes immediately when
     the page becomes visible again; `ApplyLocalization` forces one full rebuild (language switch).
   - Refresh uses `_list.UpdateClips(_clips)` for the normal path (full `SetClips` only for language switch
     or empty history); `history_reload` telemetry records `mode=update|full`, `get_ms`, `list_ms`.
   - `_forceFullList` only on localization; `ApplyLocalization` sets page `AccessibleName`; controls get stable
     `Name`/AutomationIds (below).
2. `windows/UI/Controls/ClipboardHistoryView.cs`
   - New `UpdateClips(IReadOnlyList<Clip>)`: detects a contiguous unchanged block (`added` new clips at the
     front, optional `removed` old clips at the tail for `MaxClips` pruning); reuses the existing `CardLayout`
     (wrapped lines, copy rect, thumbnail rect) for unchanged cards and only shifts their Y; measures only new
     cards (`MeasureLayout`, shared with `Relayout`); starts thumbnail loads only for new clips; disposes thumbs
     of pruned clips; updates `AutoScrollMinSize`/`_contentHeight`; falls back to `SetClips` when the change is
     not a prepend/tail-prune, when the viewport width changed, or when history is empty/first load.
   - Reading position: at the top (`scroll ≤ 4·scale`) stays at top so newest clips show; scrolled down keeps
     the clip being read at the same screen position (`scrollAfter = min(maxScroll, scrollBefore + shift)`;
     anchor mode logged `anchor=top|item`). Selection is preserved by clip id (if the selected clip is pruned
     it falls back to the newest). No auto-scroll on selection.
   - Full `SetClips` still rebuilds and resets scroll for clear/language/first load; it preserves selection by
     id as before. `Relayout` refactored to the shared `MeasureLayout`; no change to hit-testing/paint/copy/
     keyboard behaviour.
   - Telemetry added to `SetClips`, `UpdateClips`, `Relayout`, `OnScroll`, `ScrollBy`, `EnsureVisible`,
     `OnMouseClick`, `OnKeyDown` (see README).
3. `windows/UI/Controls/ShellControls.cs`
   - `NavItem` and `LinkButton` are now owner-drawn **`Button`** subclasses (was custom `Control`). Root cause
     observed: with a populated/scrollable history list, custom `Control`s were exposed by UI Automation as
     `ControlType.Pane` (nav items lost `Button`/`Hyperlink`, the list lost its Name); real Win32 `Button`s
     stayed `Button` regardless. Now verified with history (20 clips): all five nav items are `Button` with
     localized Name/AccessibleName and `AutomationId` = `nav-clipboard` / `nav-files` / `nav-devices` /
     `nav-settings` / `nav-logs`, non-zero HWND; `清空历史` `link-clear-history`, `管理设备` `link-manage-devices`.
   - Mouse/keyboard behaviour preserved: standard Button click, Tab focus, Enter/Space activation; pointer
     focus still suppresses the focus ring like native controls.
4. `windows/UI/Pages/DevicesPage.cs`, `FilesPage.cs`, `ClipboardPage.cs`, `ShellControls.TopBar`
   - Stable Names/AutomationIds: `btn-send-current`, `btn-language`, `btn-refresh-code`, `btn-copy-address`,
     `combo-address`, `pairing-qr`, `btn-unpair-<deviceId>`, `btn-back-clipboard`, `btn-view-devices`,
     `link-clear-history`, `link-manage-devices`, `link-pair-devices`; page `Name` = `page-clipboard` /
     `page-devices` / `page-files`; page `AccessibleName` = `剪贴板` / `用手机扫码配对` / `文件传输将在后续版本启用`
     (localized, updates on language switch) — gives QA page-unique markers that stay enumerable with
     populated history.
5. `windows/Core/TestSeams.cs` (new), `windows/Core/UiTelemetry.cs` (new), seam branches in
   `windows/Services/ClipboardService.cs`, `windows/Modules/Clipboard/ClipboardMessageWindow.cs`,
   `windows/Core/ClipServer.cs` (log wording in safe mode only), telemetry hooks in `windows/App/AppHost.cs`,
   `windows/UI/ShellForm.cs`, `windows/Modules/Clipboard/ClipboardController.cs`, pages/history view.
   Normal (unset env) behaviour is unchanged: same OS clipboard code paths, same 1500 ms timer warning and
   `UI timer stalled for Xms` text, same `navigate: page=…` log line/format, same HTTP/persist/order/dedupe.
   `HistoryStore`, `ClipServer` request handling, persistence, ordering, dedupe, echo-suppression semantics,
   the 1500 ms threshold and message pacing were **not** changed.

## UIA selector notes for QA R1-5 (verified on artifact-after with history)

- Sidebar: `nav-clipboard` / `nav-files` / `nav-devices` / `nav-settings` / `nav-logs` (Button; Name/AccessibleName
  = localized `剪贴板`/`文件传输`/`设备`/`设置`/`日志`; HWND non-zero). Empty/1/2/20-clip histories probed; QA
  R1-5 checks 0/1/115.
- Clipboard page markers: `发送当前剪贴板` Button `btn-send-current`; `清空历史` Button `link-clear-history`
  (visible when history > 0); `管理设备` Button `link-manage-devices`.
- Devices page: Pane `用手机扫码配对` (page `AccessibleName`, `page-devices`), Image `配对二维码` (`pairing-qr`),
  ComboBox `电脑地址` (`combo-address`), Buttons `换一个`/`复制地址`/`解除配对 手机A`.
- Files page: Pane `文件传输将在后续版本启用` (page `AccessibleName`, `page-files`), Buttons `返回剪贴板`
  (`btn-back-clipboard`), `查看设备配对` (`btn-view-devices`).
- The history list is a custom `ScrollableControl`: when populated it can still appear as an unnamed `Pane`
  with HWND-derived AutomationId. Do not locate it by UIA name; it is not needed for page markers. The harness
  locates it by geometry fallback.
- Old 0.1.4 binaries ignore the seam env vars; use the new build only.

## Checks run

- `dotnet build windows\LanClip.Windows.csproj -c Release` → 0 warnings / 0 errors (multiple times; final tree
  build after all edits). Note: the artifacts are `dotnet publish` output from `scripts\build-windows.ps1`
  (`--self-contained`, `DebugType=None`), which is why the plain-build DLL differs in size; re-running the
  publish script on the final tree (`artifact-after-recheck`, then removed) produced the **identical**
  `LanClip.dll` SHA-256 `F8E23D86…` — so `artifact-after` is exactly the current source + embedded locale state.
- Fixed-rate stress (3 rounds each) and burst stress (2 rounds each) on both artifacts — see tables; all runs
  kept under `%LOCALAPPDATA%\LanClipTrayAB\phase07\win-r1\` (run dirs `before-20261219-170842`,
  `after-20261219-170935`, `before-burst-20261219-171040`, `after-burst-20261219-171115`; earlier exploratory
  runs `before-20261219-165953`, `before-20261219-170137`, `after-20261219-170713`, `after-debug-…`,
  `before-debug-…` also remain).
- `tests\windows\test-tray-hwnd.ps1 -SourceDir artifact-after` → **OK: 33 checks passed** (with
  `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` in the parent env so the app also never touched the OS clipboard;
  isolated work root `%LOCALAPPDATA%\LanClipTrayAB\trayhwnd`).
- `tests\windows\test-tray-registration.ps1 -SourceDir artifact-after` → **OK: 41 checks passed (T1–T6)** (same
  env; isolated `%LOCALAPPDATA%\LanClipTrayAB\traytest`). Logs: `tray-hwnd-after.log`,
  `tray-registration-after.log` in this folder.
- QA's `verify-r1-5-new-windows.ps1` (100 round-trips = 200 switches, tray recovery, exit/reopen) is run by
  qa-reviewer on the same artifact in a separate window; see QA's evidence, not duplicated here. win-dev did
  not run any old tests that touch the OS clipboard (`tests/phase07/*`, old tray tests were not run).
- **QA R1-5 on `artifact-after` (qa-reviewer's final message, 17:23; QA's evidence is authoritative):**
  **all green in safe seam mode, 0 OS clipboard calls / 0 snapshots / no old program.** S1 locator selftest
  0/1/115 clips → 3/3 + 3/3 + 3/3 real switches PASS; S2 **100 real round-trips = 200 real page switches, 0
  failed** (clipboard↔files 50, ↔devices 50; telemetry `navigate` delta=200; start/end=clipboard; 20 synthetic
  phone texts during navigation, seq 2..21 contiguous/no dup/no PC echo/all seam-suppressed); S4
  disconnect/recover 10/10; S5 tray hide → second-launch restore **30/30** (same PID, tray HWND unchanged +
  live + GetRect S_OK); S6 exit/relaunch 10/10; S7 PASS. Evidence: `.tmp\phase07\logs\run-r1-5-after-1714\`
  (+ `run-r1-5-after-tray-1723\`, 9 passed / 0 failed). One QA-side hiccup fixed in their script: it counted
  the old single `showing main window on request…` line as the restore marker while this build logs both
  `activation request received…` and `showing main window on request…`; switching the assertion to the
  `activation request…` line made S5 30/30. Not a product change and not related to R1-3 (those two log
  lines already exist in `ShellForm`; win-dev did not touch the activation/tray path).
- **Final preview.2 package smoke (qa-reviewer, `run-r1-5-final-1730`, 18 PASS / 0 FAIL at 17:36:59):** the
  delivery artifact for commit `0f33a5a` (ProductVersion `0.2.0-preview.2+0f33a5a…`, FileVersion 0.2.0.2;
  `qa-r1-5-final-1730\app`): exe `7E4B0867343E354CB2911BA913D00605587A052CA7B96AD9922341A09353856B`, dll
  `98A2F02C7674CB8693F2EF1103877CC3EBCFCEB87D369236888C6E6CFAE94B7B` — differs from `artifact-after`'s
  `F8E23D86…` only by the preview.2 version bump; R1-3 source is commit `4dee790`. S1 0/1/115 (3/3 each),
  S2 100 round-trips = 200 switches (0 failed, telemetry delta=200), S3 20 texts seq 2..21 contiguous/unique/
  no echo/seam suppressed 20/20/single service+listener+window, S4 10/10, S5 30/30 (tray HWND 0x5506B2
  unchanged + live + GetRect S_OK; handles 715→817, threads 31→31 — same pre-existing order as the A/B
  control before 661→794 / after 664→784), S6 10/10, S7 PASS, 0 OS clipboard calls. QA also captured W1/W8
  from the final package: `docs\roadmap\evidence\phase07-r1\windows\{w1-clipboard-preview2,w8-files-preview2}.png`
  (PrintWindow window content only, synthetic data). Evidence: `.tmp\phase07\logs\run-r1-5-final-1730\`.

## Untested / limits / residual risk

1. **6890 ms not reproduced exactly.** The original reading came from a non-safe run (OS clipboard write +
  echo per clip). In safe mode at ~14.3 msg/s the unfixed build's max gap was 797/562/531 ms; at the 25 ms
  burst schedule it produced `UI timer stalled for 4500ms` + 4500 ms gap. The OS clipboard write/echo cost and
  clipboard contention are excluded by design and are not measured here. Root-cause attribution to the
  per-clip full list rebuild is supported by the direct correlation (101 rebuilds / 28 ms avg ↔ 4500 ms timer
  starvation, 2 rebuilds/s ↔ 500 ms max gap) and by the 4500 ms warning disappearing with only the UI change;
  the full 6890 ms may also include OS-clipboard/echo work that remains unmeasured in safe mode.
2. **Normal-mode clipboard behaviour** (real OS write, echo suppression, WM_CLIPBOARDUPDATE) was not
  re-exercised by these runs; seam branches are inert unless the env var is exactly `1` and the normal code is
  unchanged apart from added telemetry/no-op-safe branches. Regression coverage for normal mode comes from
  existing tests/QA/root re-validation, not from this harness.
3. **Selection at MaxClips pruning**: implemented (added+removed tail diff, selection falls back to newest if
  the selected clip was pruned) but the 100-clip rounds never reach `MaxClips=200`; not exercised.
4. **UI input** was posted Win32 messages (click/wheel/VScroll) as in QA's safe harness, not real foreground
   mouse/keyboard. Earlier phases verified real mouse/keyboard; QA R1-5 verifies UIA Invoke/PostClick nav.
5. The 500 ms coalescing adds up to ~0.5 s visual latency for new clips; measured `clip_ui` age ≤14 ms (event
   handling) and refresh ≤2/s. That latency/refresh cadence is intentional; if a shorter visible latency is
   required, the timer cadence would need revisiting (not changed: 1500 ms threshold and 500 ms timer intact).
6. Burst 25 ms is a stress probe, not a claim about a real phone's send rate; beyond 37.7 msg/s accepted in
   safe mode is untested.
7. A first-ever `设备` page activation in the after debug run showed `navigate elapsed_ms=295` once (later
   activations 22 ms; baseline first activation 60 ms); the final fixed-rate after run showed max 65 ms and
   burst after 56 ms. Likely first-activation/QR/tooltip/handle-creation cost unrelated to the list change;
   not investigated further; no timer gap >500 ms in those runs.
8. Tray tests ran with the OS-clipboard suppression env var (so the app did not register the clipboard
   listener); they only exercise tray/HWND/registration/main-window behaviour and passed 33/33 + 41/41.
9. **Handle growth after tray cycles is pre-existing, not R1-3.** qa-reviewer observed the main process
   handles 664→784 (+120, ~4/cycle) after 30 close→minimize-to-tray→second-launch-restore cycles on
   `artifact-after` (threads 36→32; observation only, not called a leak). A/B control run of the same QA
   tray-only S5 script on `artifact-before` (seam+telemetry, **no** R1-3 UI/nav changes):
   `runId=r1-5-before-tray-handle`, 30/30 cycles ok, **handles 661→794 (+133, ~4.4/cycle)**, threads 36→36,
   passed=8 failed=0. So the growth is the same on the unfixed build — it comes from the per-cycle
   close-dialog + main-HWND recreation (ShowInTaskbar toggle) path, not from the coalescing/incremental-list
   or NavItem=Button changes. Not attributed further (not called a leak); QA's evidence dir
   `.tmp\phase07\logs\run-r1-5-before-tray-handle\` holds the control result. (This was the only LanClip run
   win-dev did after QA's R1-5; run root was cleaned by the script, no process left.)

## Evidence index (this folder)

- `fixed70-before-20261219-170842-result.json`, `fixed70-after-20261219-170935-result.json` — complete metrics,
  acceptance flags, artifact hashes.
- `burst25-before-20261219-171040-result.json`, `burst25-after-20261219-171115-result.json`.
- `fixed70-before/after-transcript.log`, `burst25-before/after-transcript.log` — per-round console summaries.
- `fixed70-before-round3-ui-telemetry.log`, `fixed70-after-round3-ui-telemetry.log` — interleaved rounds:
  before: `list_select index=5 seq=15 scroll_y=400` → next `list_set mode=full count=21 scroll_before=400
  scroll_after=0 selected_seq_before=15 selected_seq_after=15` (scroll lost, selection kept); after:
  `list_select index=8 seq=12 scroll_y=799` → `list_update mode=incremental added=2 kept=20 shift_px=216
  scroll_before=799 scroll_after=1015 anchor=item selected_seq_before=12 selected_seq_after=12` (anchor and
  selection kept).
- `burst25-before-round1-ui-telemetry.log` + `burst25-before-round1-app.log` — the 4500 ms stall:
  last tick before at `t=4407`, next tick `t=8903 gap_ms=4500`; app.log `[WARN] UI timer stalled for 4500ms`;
  last `clip_ui seq=100` at `t=8824`, `history_reload count=100 list_ms=62`, then tick. `burst25-before-round1-clipboard.log`
  shows the seam lines (`clipboard format listener skipped…`, 100× `decision: test seam suppressed OS clipboard write…`,
  `clipboard format listener removal skipped…`) and no listener-registered/echo lines.
- `burst25-after-round1-ui-telemetry.log` + `burst25-after-round1-app.log` — 7 ticks, 7 reloads, 5 incremental
  updates, max gap 500 ms, no stall warning.
- `tray-hwnd-after.log`, `tray-registration-after.log` — 33/33 and 41/41 on the after artifact.
- Full per-round logs, `history.json` (synthetic clips only) remain under
  `%LOCALAPPDATA%\LanClipTrayAB\phase07\win-r1\<run>\round-N\data\` and are not copied here (history.json
  contains the synthetic message text; all copied logs/results/telemetry were scanned to contain no message
  text, tokens or user data).

## Reproduce

```
# baseline artifact (seam+telemetry only) and fixed artifact were published from the tree:
pwsh -NoProfile -File .\tests\phase07\win-ui-stress.ps1 -SourceDir "$env:LOCALAPPDATA\LanClipTrayAB\phase07\win-r1\artifact-before" -Label before -IntervalMs 70
pwsh -NoProfile -File .\tests\phase07\win-ui-stress.ps1 -SourceDir "$env:LOCALAPPDATA\LanClipTrayAB\phase07\win-r1\artifact-after"  -Label after  -IntervalMs 70 -RequirePass
# overload probe:
pwsh -NoProfile -File .\tests\phase07\win-ui-stress.ps1 -SourceDir <artifact> -Label before-burst -Rounds 2 -IntervalMs 25
pwsh -NoProfile -File .\tests\phase07\win-ui-stress.ps1 -SourceDir <artifact> -Label after-burst  -Rounds 2 -IntervalMs 25 -RequirePass
# tray regression on the fixed artifact (no other LanClip/tray test running):
$env:LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD='1'
pwsh -NoProfile -File .\tests\windows\test-tray-hwnd.ps1 -SourceDir "$env:LOCALAPPDATA\LanClipTrayAB\phase07\win-r1\artifact-after"
pwsh -NoProfile -File .\tests\windows\test-tray-registration.ps1 -SourceDir "$env:LOCALAPPDATA\LanClipTrayAB\phase07\win-r1\artifact-after"
```
The harness refuses to start if another `LanClip.exe` or a tray/nav test is running (tray-icon name conflict)
and waits up to `-WaitForClearSeconds`; do not run it concurrently with QA R1-5 or the tray tests. `artifact-before`
and `artifact-after` both remain under `%LOCALAPPDATA%\LanClipTrayAB\phase07\win-r1\` for re-runs/rollback; the
source diff is the rollback point (uncommitted at hand-off; root commits).

## Files changed by win-dev (uncommitted; root aggregates)

- new: `windows/Core/TestSeams.cs`, `windows/Core/UiTelemetry.cs`, `tests/phase07/win-ui-stress.ps1`,
  `tests/phase07/win-ui-stress.README.md`, `docs/roadmap/evidence/phase07/win-r1-3/*` (this folder).
- modified: `windows/App/AppHost.cs`, `windows/Core/ClipServer.cs`, `windows/Modules/Clipboard/ClipboardController.cs`,
  `windows/Modules/Clipboard/ClipboardMessageWindow.cs`, `windows/Services/ClipboardService.cs`,
  `windows/UI/Controls/ClipboardHistoryView.cs`, `windows/UI/Controls/ShellControls.cs`,
  `windows/UI/Pages/ClipboardPage.cs`, `windows/UI/Pages/DevicesPage.cs`, `windows/UI/Pages/FilesPage.cs`,
  `windows/UI/ShellForm.cs`.
- Other modified/untracked files in the working tree (android, locale, QA scripts, docs, install script) belong
  to other agents; win-dev did not touch them. No commit/push/deploy performed.
