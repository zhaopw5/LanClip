# win-ui-stress.ps1 — Phase 07-R1 · R1-3 Windows continuous-sync UI responsiveness

Safe, repeatable before/after measurement for the "Windows UI responsiveness under continuous sync" rework.
**It never reads, writes, snapshots or restores the OS clipboard.** All input is synthetic clips sent over
the real v1 HTTP path (`POST /api/clips` with a synthetic paired-device token) into an isolated artifact copy
with its own data dir, port and run root.

```
pwsh -NoProfile -File .\tests\phase07\win-ui-stress.ps1 -SourceDir <artifact-dir> -Label before
pwsh -NoProfile -File .\tests\phase07\win-ui-stress.ps1 -SourceDir <artifact-dir> -Label after -RequirePass
```

Parameters: `-SourceDir` (artifact with `LanClip.exe`, required), `-Label` (run name), `-Rounds` (default 3),
`-MessagesPerRound` (default 100), `-IntervalMs` (default 70 → nominal ~14.3 msg/s, the same order as the
recorded 100-in-6.78 s phone burst), `-SettleMs` (default 2500), `-WaitForClearSeconds` (default 90),
`-RunRoot` (optional, must be under `%LOCALAPPDATA%\LanClipTrayAB\phase07\win-r1` or `.tmp\phase07\win-r1`),
`-RequirePass` (exit 1 if any acceptance flag is false; baseline runs omit it).

Run root (kept as evidence; never auto-deleted): `%LOCALAPPDATA%\LanClipTrayAB\phase07\win-r1\<label>-<stamp>\`
containing `app\` (artifact copy), `round-N\data\` (seeded data + logs), `round-N\metrics.json`,
`result.json`, `transcript.log`. The harness copies the artifact and only starts its own `runRoot\app\LanClip.exe`;
it refuses to start while another `LanClip.exe` or a tray/nav verification script runs (same-name tray icon
conflict), waits up to `-WaitForClearSeconds`, and only closes the PIDs it launched (SC_CLOSE → UIA/`PostMessage`
click `退出程序`, last resort `Stop-Process` only after verifying `ExecutablePath == runRoot\app\LanClip.exe`).
Per round it seeds `devices.json` (random 64-hex token, only its SHA-256 stored; the token is never written to
logs/results), `settings.json` (`language=zh`, free port, `serverName=R1-3-PC`), unique synthetic text
(`R1-3 synthetic round … msg … | …`, 1–5 phrase repeats → 1–4 wrapped lines) and a unique `clientId`.
Outputs contain only timings, counts, sequence numbers, SHA-256s and states — never clipboard text.

The last round (`-Rounds`) is the **interleaved** round: while the 100 messages are streaming (fixed schedule),
it scrolls the history list (8 × `WM_VSCROLL SB_LINEDOWN` + `WM_MOUSEWHEEL -360`), clicks a visible card
(`PostMessage` click → selects + copy-from-history), and cycles pages (文件传输 → 设备 → 剪贴板 at msg 35;
设备 → 剪贴板 at msg 75) using `PostMessage` clicks on the real nav HWNDs. Navigation is verified by waiting
for the `navigate: page=` app.log line; scroll/selection are verified from telemetry. Each action restarts the
send schedule so the delay is not caught up as a burst.

## Test-only safety seam (`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1`, exact value required)

Set by the harness in the child process environment only; normal runs never set it. Implemented in
`windows/Core/TestSeams.cs`; every OS clipboard entry point in `windows/Services/ClipboardService.cs` and
`windows/Modules/Clipboard/ClipboardMessageWindow.cs` has a guarded branch:

- `AddClipboardFormatListener` / `RemoveClipboardFormatListener` are **not called** (window still exists for
  UI-thread marshalling); `WM_CLIPBOARDUPDATE` is ignored.
- `Clipboard.Contains*/Get*/Set*` are **never called**: `CopyUiText` (copy address), "send current clipboard"
  (`CaptureCurrentClipboard`), `OnClipboardUpdate*` are no-ops that return success; `ApplyClipOnUi` returns
  success without any OS write; `IsSensitiveClipboard`/`TryReadClipboard` short-circuit.
- `POST /api/clips` still stores through `HistoryStore`, raises `ClipAdded`/`HistoryChanged`, persists, dedupes,
  and `ApplyFromRemoteAsync` still marshals through the UI thread (`ApplyClipOnUi`), so the HTTP handler,
  `ClipboardController`, `ShellForm`, `ClipboardPage` and `ClipboardHistoryView` all run the normal code path.
  Only the OS clipboard side effect is replaced by a log line.
- Log evidence (exact lines):
  - `app.log`: `test seams active: suppressOsClipboard=True; uiTelemetry=True (test-only; normal runs leave both unset)`
  - `app.log`: `clipboard message window created: hwnd=0x…; visible=False; independent of main window handle; osClipboardSuppressed=True`
  - `clipboard.log`: `clipboard format listener skipped: OS clipboard suppressed by test seam (LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1); host=dedicated-window hwnd=0x…`
  - `clipboard.log`: `decision: test seam suppressed OS clipboard write id=… seq=… kind=text (remote=True)` (one per remote clip; `remote=False` for a history-copy click)
  - `clipboard.log`: `clipboard format listener removal skipped: OS clipboard suppressed by test seam` (on exit)
  - `server.log`: `phone clip stored; OS clipboard apply suppressed by test seam: seq=… kind=text path_ok=True` (instead of `phone clip applied to PC clipboard`)
  - Absent in safe mode: `clipboard format listener registered`, `echo of our own clipboard write`, `wrote text/image to PC clipboard`, `phone clip applied to PC clipboard`.
- Old 0.1.4 binaries do not contain this code and ignore the env vars; they can only be run in an independent
  session/VM and are excluded from R1-3 (SKIP).
- The harness additionally reads `GetClipboardSequenceNumber()` before/after each round (no content access) as
  weak supporting evidence; the main evidence is the seam branches + the log lines above.

## Test-only UI telemetry (`LANCLIP_TEST_UI_TELEMETRY=1`, exact value required)

`windows/Core/UiTelemetry.cs`; `AppHost` initialises it on `<dataDir>\logs\ui-telemetry.log` (append, auto-flush,
UTF-8) and shuts it down in `Shutdown`. No content is ever written (seq/kind/counts/durations/indices/state/page
names only). Each line: `HH:mm:ss.fff t=<ms since telemetry start> event=<name> k=v …`.

| event | fields | when |
|---|---|---|
| `telemetry_start` / `telemetry_stop` / `app_exit` | `pid` | AppHost init / shutdown |
| `tick` | `gap_ms`, `page` | every 500 ms shell timer tick (the existing `UI timer stalled for Xms` warning and its 1500 ms threshold are unchanged) |
| `history_changed` | — | `ClipboardController.HistoryChanged` reaches `ClipboardPage` |
| `history_reload` | `count`, `get_ms`, `list_ms`, `mode=update\|full` | `ClipboardPage.RefreshView` reloaded the model (`GetClips` → reverse → list update) |
| `list_set` | `mode=full`, `count`, `scroll_before`, `scroll_after`, `selected_seq_before`, `selected_seq_after`, `elapsed_ms` | full list rebuild (`SetClips`: first clip, clear, language switch, resize fallback) |
| `list_update` | `mode=incremental\|noop`, `added`, `removed`, `kept`, `total`, `shift_px`, `scroll_before`, `scroll_after`, `anchor=top\|item`, `selected_seq_before`, `selected_seq_after`, `elapsed_ms` | incremental update (`UpdateClips`) |
| `list_relayout` | `count`, `reset_scroll`, `scroll_before`, `scroll_after`, `elapsed_ms` | full layout pass inside `SetClips` / resize |
| `list_scroll` | `y`, `via=scrollbar\|key\|ensure_visible` | scroll position changed |
| `list_select` | `index`, `seq`, `scroll_y`, `via=click\|key` | selection changed |
| `list_copy` | `seq`, `via=click\|key` | copy-from-history invoked (suppressed OS write in safe mode) |
| `clip_ui` | `seq`, `kind`, `age_ms` | `ClipboardController` posts `ClipAdded` to the UI thread (`age_ms` = time since the clip was stored) |
| `navigate` | `page`, `elapsed_ms` | `ShellForm.Navigate` handler duration (visibility switch + `OnActivated` refresh) |
| `notice` | `key`, `is_error` | clipboard notice posted to the UI (key only, no args) |

## What the harness checks per round (and `acceptance` in `result.json`)

- 100 POSTs → HTTP 201, 100 clips in `history.json`, seq 1..100 contiguous/ordered, unique seq/id/sha256,
  every stored `sha256` equals the expected synthetic text hash, no missing/extra; no response/parse errors.
- Safe-mode evidence: `listenerRegistered==0`, `echoIgnored==0`, `wroteToPcClipboard==0`, `serverAppliedToPc==0`,
  `serverApplySuppressed==100`, `serverReceived==100`, `suppressedWrites == 100 + list_copy count`,
  seam lines present, no app/server WARN/ERROR (except the expected `UI timer stalled` in a failing baseline).
- `max(tick gap_ms) ≤ 1500` and no `UI timer stalled` warning.
- UI path exercised: 100 `clip_ui`, list updates > 0, `history_reload` ≥ 1.
- Interleaved round: ≥2 scroll+select actions, ≥1 nav cycle, ≥2 `list_select`, ≥1 `list_scroll`, ≥5 `navigate`;
  **`scrollResetAfterScroll == 0`** and `scrollPreservedUpdates > 0`; **`selectedLostUpdates == 0`** (selection
  preserved by clip id).

`result.json` also records per-round `messages`, `telemetry` (tick gaps incl. top 5, refresh/reload counts and
per-second buckets, list set/update durations, `clipUiAgeMs`, navigate elapsed, scroll/selection flags, actions),
`clipboardSafety`, acceptance flags, artifact/exe/dll SHA-256 and ProductVersion.

## Measured result (see `docs/roadmap/evidence/phase07/win-r1-3/SUMMARY.md` for the full table)

Fixed 70 ms schedule (~14.3 msg/s), 3 rounds per artifact, last round interleaved; `artifact-before` =
seam+telemetry only (UI unchanged), `artifact-after` = coalesced refresh + incremental list update + preserved
scroll/selection + Button-based nav with AutomationIds (dll `F8E23D86…`):

- before: 101/101/103 full list rebuilds per 100 messages (one per clip), list rebuild avg ≈ 28 ms / max 60 ms,
  timer gaps max 797 / 562 / 531 ms, interleaved scroll reset 3/3, selection kept; R3 acceptance fails on scroll
  preservation. after: 16/16/21 history reloads (~2.3/s, ≤2/s bucket), full rebuilds 2/2/2 + incremental 14/14/19
  (avg 5–6 ms, max 13 ms), timer gaps 500 ms in every round, scroll resets 0, scroll preserved 17/17 updates,
  selection lost 0; all rounds accepted.
- burst with `-IntervalMs 25` (2 rounds): baseline R1 did 100 in 4646 ms (21.5 msg/s) and logged
  `[WARN] UI timer stalled for 4500ms` (measured gap 4500 ms); after-fix R1 did 100 in 2654 ms (37.7 msg/s)
  with max gap 500 ms and no warning (5 incremental updates, 7 reloads). So the fix does not slow input; it
  removes the stall while accepting messages faster.

## Untested / limits (also in SUMMARY.md)

Safe mode removes the OS clipboard write + `WM_CLIPBOARDUPDATE` echo path, so the original 6890 ms reading
(non-safe QA run) is not reproduced at the same 14.3 msg/s rate in safe mode (max gap 797 ms there); the
burst mode reproduces a 4500 ms `UI timer stalled` warning of the same class on the unfixed build. Real OS
clipboard contention / write time is not measured in safe mode, and normal-mode (non-seam) clipboard behaviour
was not re-exercised by these runs. Selection preservation when the selected clip is pruned at `MaxClips=200` is
implemented (fallback to newest) but not exercised by 100-clip rounds. UI interaction is driven by posted
Win32 messages (same as QA's safe harness), not real foreground mouse/keyboard; UIA `Invoke` navigation is
covered by QA's R1-5 script.
