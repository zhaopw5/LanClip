package com.lanclip.app;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.appcompat.app.AlertDialog;
import androidx.core.content.ContextCompat;
import androidx.fragment.app.Fragment;
import androidx.recyclerview.widget.LinearLayoutManager;
import androidx.recyclerview.widget.RecyclerView;

import com.google.android.material.button.MaterialButton;
import com.google.android.material.dialog.MaterialAlertDialogBuilder;

import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.Executors;

/**
 * A1/A2 clipboard page (Phase 07-D/E) with Phase 07-R1-2 pending-share isolation.
 *
 * <p>All send/pending state lives in {@link ShareDeliveryEngine}: tasks pin receiver + pairing
 * session + an in-memory credential snapshot at submission; late callbacks from an old computer
 * are dropped. This page only maps engine events to UI and shows the explicit
 * "send to this computer / share again" prompt for legacy, stale or unfinished pending shares.
 * It never auto-sends such a pending record.</p>
 */
public class ClipboardFragment extends Fragment
        implements ForegroundSession.Listener, ShareDeliveryEngine.Listener {

    private static final int TONE_NEUTRAL = 0;
    private static final int TONE_SUCCESS = 1;
    private static final int TONE_ERROR = 2;

    private static final String HOLD_PICKER = "picker";
    private static final long PICKER_HOLD_MS = 120_000L;

    // A1 views
    private LinearLayout clipboardMain;
    private View clipboardOffline;
    private TextView tvHistoryTitle;
    private TextView tvCountChip;
    private TextView tvHistoryNote;
    private View btnRefresh;
    private MaterialButton btnSendClipboard;
    private MaterialButton btnPickImage;
    private TextView tvFeedback;
    private LinearLayout offlineBanner;
    private TextView tvOfflineHint;
    private TextView tvOfflineSessionNote;
    private MaterialButton btnRetryNow;
    private RecyclerView rvClips;
    private LinearLayout emptyState;
    private TextView tvEmptyTitle;
    private TextView tvEmptyBody;
    private MaterialButton btnNewItems;
    private TextView tvForegroundNote;

    // A2 views
    private TextView tvOfflineTitle;
    private TextView tvOfflineSubtitle;
    private MaterialButton btnScanConnect;
    private MaterialButton btnManualConnect;
    private TextView tvCurrentComputer;
    private TextView tvSingleComputer;
    private TextView tvComputerName;
    private TextView tvComputerStatus;
    private MaterialButton btnOfflineRetry;
    private TextView tvOfflineHistoryTitle;
    private TextView tvOfflineHistoryBody;

    private ClipAdapter adapter;
    private LinearLayoutManager layoutManager;
    private MediaStore mediaStore;
    private final Handler uiHandler = new Handler(Looper.getMainLooper());

    private ForegroundSession session;
    private ShellHost host;
    private Prefs prefs;
    private I18n i18n;
    private ShareDeliveryEngine delivery;
    private ActivityResultLauncher<String[]> openDocumentLauncher;
    private boolean started;

    private AlertDialog pendingPromptDialog;
    private String pendingPromptKey;

    private final Set<String> copying = new HashSet<>();
    /** UI mirror of the session history, always sorted by seq descending (newest first). */
    private final List<Clip> currentClips = new ArrayList<>();
    private int pendingNewCount;
    private int inFlightSends;

    // ------------------------------------------------------------------ lifecycle

    @Override
    public void onAttach(@NonNull Context context) {
        super.onAttach(context);
        if (context instanceof ShellHost) {
            host = (ShellHost) context;
        }
    }

    @Override
    public void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Context context = requireContext();
        prefs = Prefs.get(context);
        i18n = I18n.get(context);
        session = ForegroundSession.get(context);
        mediaStore = MediaStore.get(context);
        File pendingDir = new File(context.getFilesDir(), "pending");
        delivery = new ShareDeliveryEngine(prefs, prefs::snapshotCredentials, new ShareDeliveryEngine.ImagePreparer() {
            @Override
            public ShareDeliveryEngine.PreparedImage prepare(byte[] raw, String sourceTag)
                    throws ShareDeliveryEngine.PrepareFailure {
                try {
                    ImageProcessor.Prepared prepared = ImageProcessor.prepare(raw);
                    return new ShareDeliveryEngine.PreparedImage(
                            prepared.bytes, prepared.mime, prepared.width, prepared.height);
                } catch (ImageProcessor.ImageTooLargeException e) {
                    throw new ShareDeliveryEngine.PrepareFailure(
                            ShareDeliveryEngine.PrepareFailure.Reason.TOO_LARGE, e.getMessage());
                } catch (ImageProcessor.ImageDecodeException e) {
                    throw new ShareDeliveryEngine.PrepareFailure(
                            ShareDeliveryEngine.PrepareFailure.Reason.DECODE, e.getMessage());
                } catch (RuntimeException e) {
                    throw new ShareDeliveryEngine.PrepareFailure(
                            ShareDeliveryEngine.PrepareFailure.Reason.DECODE, LogStore.describe(e));
                }
            }
        }, Executors.newSingleThreadExecutor(), runnable -> uiHandler.post(runnable),
                pendingDir, this);
        openDocumentLauncher = registerForActivityResult(new ActivityResultContracts.OpenDocument(),
                uri -> onImagePicked(uri));
    }

    @Nullable
    @Override
    public View onCreateView(@NonNull LayoutInflater inflater, @Nullable ViewGroup container,
                             @Nullable Bundle savedInstanceState) {
        return inflater.inflate(R.layout.fragment_clipboard, container, false);
    }

    @Override
    public void onViewCreated(@NonNull View view, @Nullable Bundle savedInstanceState) {
        super.onViewCreated(view, savedInstanceState);
        bindViews(view);
        applyTexts();
        wireActions();
        setupList();
        updateUi();
    }

    @Override
    public void onStart() {
        super.onStart();
        started = true;
        session.addListener(this);
        // Auto-sends only current-session bound retries / new first shares; everything else prompts.
        delivery.onPageStarted();
    }

    @Override
    public void onStop() {
        started = false;
        session.removeListener(this);
        super.onStop();
    }

    @Override
    public void onDestroyView() {
        dismissPendingPrompt();
        super.onDestroyView();
        adapter = null;
    }

    @Override
    public void onDestroy() {
        if (session != null && session.isHeld(HOLD_PICKER)) {
            session.releaseHold(HOLD_PICKER);
        }
        dismissPendingPrompt();
        if (delivery != null) {
            delivery.dispose();
        }
        super.onDestroy();
    }

    private void bindViews(View view) {
        clipboardMain = view.findViewById(R.id.clipboardMain);
        clipboardOffline = view.findViewById(R.id.clipboardOffline);
        tvHistoryTitle = view.findViewById(R.id.tvHistoryTitle);
        tvCountChip = view.findViewById(R.id.tvCountChip);
        tvHistoryNote = view.findViewById(R.id.tvHistoryNote);
        btnRefresh = view.findViewById(R.id.btnRefresh);
        btnSendClipboard = view.findViewById(R.id.btnSendClipboard);
        btnPickImage = view.findViewById(R.id.btnPickImage);
        tvFeedback = view.findViewById(R.id.tvFeedback);
        offlineBanner = view.findViewById(R.id.offlineBanner);
        tvOfflineHint = view.findViewById(R.id.tvOfflineHint);
        tvOfflineSessionNote = view.findViewById(R.id.tvOfflineSessionNote);
        btnRetryNow = view.findViewById(R.id.btnRetryNow);
        rvClips = view.findViewById(R.id.rvClips);
        emptyState = view.findViewById(R.id.emptyState);
        tvEmptyTitle = view.findViewById(R.id.tvEmptyTitle);
        tvEmptyBody = view.findViewById(R.id.tvEmptyBody);
        btnNewItems = view.findViewById(R.id.btnNewItems);
        tvForegroundNote = view.findViewById(R.id.tvForegroundNote);

        tvOfflineTitle = view.findViewById(R.id.tvOfflineTitle);
        tvOfflineSubtitle = view.findViewById(R.id.tvOfflineSubtitle);
        btnScanConnect = view.findViewById(R.id.btnScanConnect);
        btnManualConnect = view.findViewById(R.id.btnManualConnect);
        tvCurrentComputer = view.findViewById(R.id.tvCurrentComputer);
        tvSingleComputer = view.findViewById(R.id.tvSingleComputer);
        tvComputerName = view.findViewById(R.id.tvComputerName);
        tvComputerStatus = view.findViewById(R.id.tvComputerStatus);
        btnOfflineRetry = view.findViewById(R.id.btnOfflineRetry);
        tvOfflineHistoryTitle = view.findViewById(R.id.tvOfflineHistoryTitle);
        tvOfflineHistoryBody = view.findViewById(R.id.tvOfflineHistoryBody);
    }

    private void applyTexts() {
        tvHistoryTitle.setText(i18n.t("android.shell.clipboard_title"));
        tvHistoryNote.setText(i18n.t("android.shell.not_files"));
        btnSendClipboard.setText(i18n.t("android.main.send_clipboard"));
        btnPickImage.setText(i18n.t("android.main.pick_image"));
        btnPickImage.setContentDescription(i18n.t("android.cd.send_image"));
        btnRefresh.setContentDescription(i18n.t("android.cd.refresh"));
        tvEmptyTitle.setText(i18n.t("android.main.empty_title"));
        tvEmptyBody.setText(i18n.t("android.main.empty_body"));
        tvForegroundNote.setText(i18n.t("android.main.foreground_note"));
        btnNewItems.setContentDescription(i18n.t("android.main.scroll_to_top"));
        tvOfflineHint.setText(i18n.t("android.main.offline_hint"));
        btnRetryNow.setText(i18n.t("android.main.retry_now"));
        tvOfflineSessionNote.setText(i18n.t("android.shell.offline_session_note"));

        tvOfflineTitle.setText(i18n.t("android.shell.offline_title"));
        tvOfflineSubtitle.setText(i18n.t("android.shell.offline_subtitle"));
        btnScanConnect.setText(i18n.t("android.shell.scan_connect"));
        btnManualConnect.setText(i18n.t("android.shell.manual_connect"));
        tvCurrentComputer.setText(i18n.t("android.shell.current_computer"));
        tvSingleComputer.setText(i18n.t("android.shell.single_computer_once"));
        tvOfflineHistoryTitle.setText(i18n.t("android.shell.offline_history_title"));
        tvOfflineHistoryBody.setText(i18n.t("android.shell.offline_history_body"));
        btnOfflineRetry.setText(i18n.t("common.retry"));
    }

    private void wireActions() {
        btnSendClipboard.setOnClickListener(v -> onSendClipboardClicked());
        btnPickImage.setOnClickListener(v -> onPickImageClicked());
        btnRefresh.setOnClickListener(v -> {
            LogStore.appInfo("clipboard page: manual refresh requested");
            session.reconnect("clipboard refresh");
        });
        btnRetryNow.setOnClickListener(v -> {
            LogStore.netInfo("clipboard page: manual retry requested from offline banner");
            session.reconnect("offline banner retry");
        });
        btnNewItems.setOnClickListener(v -> {
            pendingNewCount = 0;
            btnNewItems.setVisibility(View.GONE);
            rvClips.scrollToPosition(0);
        });
        btnScanConnect.setOnClickListener(v -> {
            if (host != null) {
                host.requestPairing(true, false);
            }
        });
        btnManualConnect.setOnClickListener(v -> {
            if (host != null) {
                host.requestPairing(false, true);
            }
        });
        btnOfflineRetry.setOnClickListener(v -> {
            LogStore.netInfo("clipboard page: manual reconnect requested from offline computer card");
            session.reconnect("offline computer retry");
        });
    }

    private void setupList() {
        adapter = new ClipAdapter(requireContext(), new ClipAdapter.Listener() {
            @Override
            public void onCopyRequested(Clip clip) {
                onCopyRequestedInternal(clip);
            }
        });
        layoutManager = new LinearLayoutManager(requireContext());
        rvClips.setLayoutManager(layoutManager);
        rvClips.setAdapter(adapter);
        rvClips.setItemAnimator(null);
        rvClips.addOnScrollListener(new RecyclerView.OnScrollListener() {
            @Override
            public void onScrolled(RecyclerView recyclerView, int dx, int dy) {
                if (pendingNewCount > 0 && isAtTop()) {
                    pendingNewCount = 0;
                    btnNewItems.setVisibility(View.GONE);
                }
            }
        });
    }

    // ------------------------------------------------------------------ session callbacks

    @Override
    public void onSessionState(ForegroundSession.State state) {
        updateUi();
    }

    @Override
    public void onServerName(String serverName) {
        updateUi();
    }

    @Override
    public void onPairingInvalidated() {
        if (delivery != null) {
            delivery.cancelInFlight();
        }
        inFlightSends = 0;
        updateSendBusyUi();
        dismissPendingPrompt();
    }

    @Override
    public void onClipsReset(java.util.List<Clip> clips, boolean loaded) {
        if (adapter == null) {
            return;
        }
        currentClips.clear();
        currentClips.addAll(clips);
        pendingNewCount = 0;
        btnNewItems.setVisibility(View.GONE);
        adapter.setItems(new ArrayList<>(currentClips));
        updateUi();
        if (!currentClips.isEmpty()) {
            rvClips.scrollToPosition(0);
        }
    }

    @Override
    public void onClipsAdded(java.util.List<Clip> fresh) {
        if (adapter == null || fresh == null || fresh.isEmpty()) {
            updateUi();
            return;
        }
        boolean atTop = isAtTop();
        // Remember the item the user is reading so a re-sort does not jump the viewport.
        String anchorId = null;
        int anchorOffset = 0;
        if (!atTop && layoutManager != null) {
            int first = layoutManager.findFirstVisibleItemPosition();
            if (first != RecyclerView.NO_POSITION) {
                anchorId = adapter.getClipIdAt(first);
                View firstView = layoutManager.findViewByPosition(first);
                if (firstView != null) {
                    anchorOffset = firstView.getTop() - rvClips.getPaddingTop();
                }
            }
        }
        currentClips.addAll(fresh);
        Collections.sort(currentClips, ClipboardHistory.NEWEST_FIRST);
        adapter.setItems(new ArrayList<>(currentClips));
        updateUi();
        if (atTop) {
            rvClips.scrollToPosition(0);
            pendingNewCount = 0;
            btnNewItems.setVisibility(View.GONE);
        } else {
            if (anchorId != null && layoutManager != null) {
                int newIndex = indexOfClip(anchorId);
                if (newIndex >= 0) {
                    layoutManager.scrollToPositionWithOffset(newIndex, anchorOffset);
                }
            }
            pendingNewCount += fresh.size();
            btnNewItems.setText(i18n.t("android.main.new_items", "count", String.valueOf(pendingNewCount)));
            btnNewItems.setVisibility(View.VISIBLE);
        }
    }

    @Override
    public void onHistoryCleared() {
        copying.clear();
        if (adapter == null) {
            return;
        }
        currentClips.clear();
        pendingNewCount = 0;
        btnNewItems.setVisibility(View.GONE);
        adapter.setItems(new ArrayList<Clip>());
        updateUi();
    }

    // ------------------------------------------------------------------ share delivery callbacks

    @Override
    public void onSendStarted(String kind, String sourceTag, boolean pending) {
        if (!isAdded() || getView() == null) {
            return;
        }
        beginSend(i18n.t("image".equals(kind) ? "android.main.image_reading" : "common.sending"));
    }

    @Override
    public void onSendSuccess(Clip clip, String kind, String sourceTag) {
        endSend();
        if (!isAdded() || getView() == null || getContext() == null) {
            return;
        }
        // The engine only calls this for a still-current binding and after clearing pending.
        session.addOwnClip(clip);
        pendingNewCount = 0;
        btnNewItems.setVisibility(View.GONE);
        updateUi();
        if (adapter != null && adapter.getItemCount() > 0) {
            rvClips.scrollToPosition(0);
        }
        String message = "image".equals(kind)
                ? i18n.t("android.main.sent_image") : i18n.t("android.main.sent_text");
        setFeedback(message, TONE_SUCCESS);
        Ui.toast(requireContext(), message);
    }

    @Override
    public void onSendFailure(ApiException error, String kind, String sourceTag, boolean pending) {
        endSend();
        if (!isAdded() || getView() == null || getContext() == null) {
            return;
        }
        String message = sendErrorMessage(error, kind, sourceTag);
        setFeedback(message, TONE_ERROR);
        Ui.toast(requireContext(), message);
    }

    @Override
    public void onLocalFailure(String messageKey, String kind, String sourceTag) {
        endSend();
        if (!isAdded() || getView() == null || getContext() == null) {
            return;
        }
        String message = i18n.t(messageKey);
        setFeedback(message, TONE_ERROR);
        Ui.toast(requireContext(), message);
    }

    @Override
    public void onUnauthorized(@NonNull PairingBinding binding) {
        endSend();
        // Defensive double-check: the session only clears the pairing if this binding is current.
        if (session.reportUnauthorized(binding)) {
            LogStore.appWarn("send rejected with 401; pairing cleared for the task's own binding");
        } else {
            LogStore.appInfo("send 401 ignored: binding is no longer current");
        }
    }

    @Override
    public void onPendingPrompt(PendingShare pending, PendingSharePolicy.AutoDecision reason) {
        if (!isAdded() || getView() == null || getContext() == null) {
            return;
        }
        showPendingPrompt(pending, reason);
    }

    @Override
    public void onPendingDiscarded() {
        if (!isAdded() || getView() == null || getContext() == null) {
            return;
        }
        setFeedback(i18n.t("android.share.pending_discarded"), TONE_NEUTRAL);
    }

    // ------------------------------------------------------------------ pending prompt UI

    private String pendingPromptKey(PendingShare pending, PendingSharePolicy.AutoDecision reason) {
        return reason + "|" + pending.describeForLog() + "|" + pending.clientId;
    }

    private void showPendingPrompt(PendingShare pending, PendingSharePolicy.AutoDecision reason) {
        String key = pendingPromptKey(pending, reason);
        if (pendingPromptDialog != null && pendingPromptDialog.isShowing() && key.equals(pendingPromptKey)) {
            return;
        }
        dismissPendingPrompt();
        String target = pending.binding == null ? "" : pending.binding.receiverId;
        PairingBinding current = prefs.currentBinding();
        String currentReceiver = current == null ? "" : current.receiverId;
        String body;
        if (reason == PendingSharePolicy.AutoDecision.CONFIRM_LEGACY) {
            body = i18n.t("android.share.pending_legacy_body");
        } else if (reason == PendingSharePolicy.AutoDecision.CONFIRM_UNFINISHED) {
            body = i18n.t("android.share.pending_unfinished_body",
                    "target", target.isEmpty() ? i18n.t("common.unknown") : target,
                    "current", currentReceiver.isEmpty() ? i18n.t("common.unknown") : currentReceiver);
        } else {
            body = i18n.t("android.share.pending_stale_body",
                    "target", target.isEmpty() ? i18n.t("common.unknown") : target,
                    "current", currentReceiver.isEmpty() ? i18n.t("common.unknown") : currentReceiver);
        }
        pendingPromptKey = key;
        pendingPromptDialog = new MaterialAlertDialogBuilder(requireContext())
                .setTitle(i18n.t("android.share.pending_stale_title"))
                .setMessage(body)
                .setNegativeButton(i18n.t("android.share.pending_reshare"), (dialog, which) -> {
                    pendingPromptDialog = null;
                    pendingPromptKey = null;
                    delivery.discardPending();
                })
                .setPositiveButton(i18n.t("android.share.pending_send_here"), (dialog, which) -> {
                    pendingPromptDialog = null;
                    pendingPromptKey = null;
                    delivery.confirmPendingToCurrent();
                })
                .setOnCancelListener(dialog -> {
                    pendingPromptDialog = null;
                    pendingPromptKey = null;
                })
                .show();
    }

    private void dismissPendingPrompt() {
        AlertDialog dialog = pendingPromptDialog;
        pendingPromptDialog = null;
        pendingPromptKey = null;
        if (dialog != null) {
            try {
                dialog.setOnCancelListener(null);
                dialog.dismiss();
            } catch (RuntimeException ignored) {
                // view already gone
            }
        }
    }

    // ------------------------------------------------------------------ A1 / A2 switching

    private void updateUi() {
        if (getView() == null || session == null || adapter == null) {
            return;
        }
        boolean hasHistory = session.isInitialLoaded() && session.clipCount() > 0;
        boolean showMain = session.state() == ForegroundSession.State.CONNECTED || hasHistory;
        clipboardMain.setVisibility(showMain ? View.VISIBLE : View.GONE);
        clipboardOffline.setVisibility(showMain ? View.GONE : View.VISIBLE);
        if (showMain) {
            int count = adapter.getItemCount();
            if (count > 0) {
                tvCountChip.setText(i18n.t("android.shell.clip_count", "count", String.valueOf(count)));
                tvCountChip.setVisibility(View.VISIBLE);
                tvHistoryNote.setVisibility(View.VISIBLE);
            } else {
                tvCountChip.setVisibility(View.GONE);
                tvHistoryNote.setVisibility(View.GONE);
            }
            boolean offline = session.state() != ForegroundSession.State.CONNECTED;
            offlineBanner.setVisibility(offline ? View.VISIBLE : View.GONE);
            if (offline) {
                // Already-loaded history stays visible for this process only; say so honestly.
                tvOfflineHint.setText(session.state() == ForegroundSession.State.CONNECTING
                        ? i18n.t("android.main.connecting") : i18n.t("android.main.offline"));
                tvOfflineSessionNote.setVisibility(View.VISIBLE);
            }
            boolean showEmpty = count == 0 && session.state() == ForegroundSession.State.CONNECTED;
            emptyState.setVisibility(showEmpty ? View.VISIBLE : View.GONE);
            rvClips.setVisibility(showEmpty ? View.GONE : View.VISIBLE);
            if (showEmpty) {
                btnNewItems.setVisibility(View.GONE);
            }
        } else {
            updateOfflineUi();
        }
    }

    private void updateOfflineUi() {
        boolean paired = session.isPaired();
        ForegroundSession.State state = session.state();
        String server = session.getServerName();
        String address = prefs.addressText();
        if (!paired) {
            tvComputerName.setText(i18n.t("android.shell.no_computer_paired"));
            tvComputerStatus.setText(i18n.t("android.main.disconnected"));
            btnOfflineRetry.setVisibility(View.GONE);
            return;
        }
        String name = server.isEmpty() ? (address.isEmpty() ? i18n.t("common.unknown") : address) : server;
        tvComputerName.setText(name);
        String stateText = state == ForegroundSession.State.CONNECTING
                ? i18n.t("android.main.connecting") : i18n.t("android.shell.offline_badge");
        if (!address.isEmpty() && !address.equals(name)) {
            tvComputerStatus.setText(address + " · " + stateText);
        } else {
            tvComputerStatus.setText(stateText);
        }
        btnOfflineRetry.setVisibility(View.VISIBLE);
    }

    // ------------------------------------------------------------------ list helpers

    private boolean isAtTop() {
        if (layoutManager == null) {
            return true;
        }
        int position = layoutManager.findFirstVisibleItemPosition();
        return position == RecyclerView.NO_POSITION || position == 0;
    }

    private int indexOfClip(String clipId) {
        if (clipId == null) {
            return -1;
        }
        for (int i = 0; i < currentClips.size(); i++) {
            if (clipId.equals(currentClips.get(i).id)) {
                return i;
            }
        }
        return -1;
    }

    // ------------------------------------------------------------------ feedback + send state

    private void setFeedback(String message, int tone) {
        if (message == null || message.isEmpty()) {
            tvFeedback.setVisibility(View.GONE);
            return;
        }
        int bg;
        int fg;
        if (tone == TONE_SUCCESS) {
            bg = R.color.success_soft;
            fg = R.color.success_ink;
        } else if (tone == TONE_ERROR) {
            bg = R.color.danger_soft;
            fg = R.color.danger;
        } else {
            bg = R.color.paper_deep;
            fg = R.color.ink;
        }
        tvFeedback.setText(message);
        tvFeedback.setTextColor(ContextCompat.getColor(requireContext(), fg));
        tvFeedback.setBackgroundTintList(ColorStateList.valueOf(ContextCompat.getColor(requireContext(), bg)));
        tvFeedback.setVisibility(View.VISIBLE);
    }

    private void showLocalError(String key) {
        String message = i18n.t(key);
        setFeedback(message, TONE_ERROR);
        Ui.toast(requireContext(), message);
    }

    private void beginSend(String neutralMessage) {
        inFlightSends++;
        updateSendBusyUi();
        if (neutralMessage != null) {
            setFeedback(neutralMessage, TONE_NEUTRAL);
        }
    }

    private void endSend() {
        inFlightSends = Math.max(0, inFlightSends - 1);
        updateSendBusyUi();
    }

    private void updateSendBusyUi() {
        boolean busy = inFlightSends > 0;
        if (btnSendClipboard != null) {
            btnSendClipboard.setEnabled(!busy);
        }
        if (btnPickImage != null) {
            btnPickImage.setEnabled(!busy);
        }
    }

    private ShareDeliveryEngine.ImageBytesProvider uriImageProvider(final Uri uri, final String sourceTag) {
        final Context appContext = requireContext().getApplicationContext();
        return new ShareDeliveryEngine.ImageBytesProvider() {
            @Override
            public byte[] read() throws ShareDeliveryEngine.ImageReadFailure {
                try {
                    return ImageProcessor.readUri(appContext.getContentResolver(), uri);
                } catch (ImageProcessor.ImageTooLargeException e) {
                    throw new ShareDeliveryEngine.ImageReadFailure("clipboard".equals(sourceTag)
                            ? "android.main.clipboard_too_large" : "android.main.image_too_large");
                } catch (SecurityException e) {
                    throw new ShareDeliveryEngine.ImageReadFailure("clipboard".equals(sourceTag)
                            ? "android.main.clipboard_no_access" : "error.image_decode");
                } catch (IOException e) {
                    throw new ShareDeliveryEngine.ImageReadFailure("error.image_decode");
                } catch (RuntimeException e) {
                    throw new ShareDeliveryEngine.ImageReadFailure("error.image_decode");
                }
            }
        };
    }

    // ------------------------------------------------------------------ clipboard -> computer

    private void onSendClipboardClicked() {
        if (inFlightSends > 0 || getContext() == null || delivery == null) {
            return;
        }
        ClipboardReader.Payload payload = ClipboardReader.readPrimaryClip(requireContext());
        if (payload.kind == ClipboardReader.Kind.TEXT) {
            LogStore.appInfo("clipboard send: kind=text chars=" + payload.text.length());
            delivery.sendText(payload.text, ShareDeliveryEngine.SOURCE_CLIPBOARD);
        } else if (payload.kind == ClipboardReader.Kind.IMAGE) {
            LogStore.appInfo("clipboard send: kind=image uri-scheme="
                    + (payload.imageUri == null ? "-" : payload.imageUri.getScheme()));
            delivery.sendImage(uriImageProvider(payload.imageUri, ShareDeliveryEngine.SOURCE_CLIPBOARD),
                    ShareDeliveryEngine.SOURCE_CLIPBOARD);
        } else if (payload.kind == ClipboardReader.Kind.SENSITIVE) {
            // Redacted decision log: only the fact that the OS sensitive flag blocked the send.
            // Never log the text, URI, Intent or even the content type of a sensitive clip.
            LogStore.appInfo("clipboard send skipped: sensitive flag set (EXTRA_IS_SENSITIVE);"
                    + " content not read, not uploaded, not logged");
            showLocalError("android.main.clipboard_sensitive");
        } else if (payload.kind == ClipboardReader.Kind.NO_ACCESS) {
            LogStore.appInfo("clipboard send skipped: no access");
            showLocalError("android.main.clipboard_no_access");
        } else if (payload.kind == ClipboardReader.Kind.UNSUPPORTED) {
            LogStore.appInfo("clipboard send skipped: unsupported content");
            showLocalError("android.main.clipboard_unsupported");
        } else {
            LogStore.appInfo("clipboard send skipped: empty");
            showLocalError("android.main.clipboard_empty");
        }
    }

    private void onPickImageClicked() {
        if (inFlightSends > 0 || !started) {
            return;
        }
        // SAF picker: keep the single sync alive across the picker's onStop for a bounded time.
        session.hold(HOLD_PICKER, PICKER_HOLD_MS);
        try {
            openDocumentLauncher.launch(new String[]{"image/*"});
        } catch (RuntimeException e) {
            session.releaseHold(HOLD_PICKER);
            LogStore.appError("could not open image picker", e);
            showLocalError("error.image_decode");
        }
    }

    private void onImagePicked(Uri uri) {
        session.releaseHold(HOLD_PICKER);
        if (uri == null || !isAdded() || getContext() == null || delivery == null) {
            return;
        }
        LogStore.appInfo("gallery image picked; reading and compressing");
        delivery.sendImage(uriImageProvider(uri, ShareDeliveryEngine.SOURCE_PICKER),
                ShareDeliveryEngine.SOURCE_PICKER);
    }

    private String sendErrorMessage(ApiException e, String kind, String sourceTag) {
        switch (e.kind) {
            case TIMEOUT:
                return i18n.t("error.timeout");
            case NETWORK:
                return i18n.t("error.network");
            case TOO_LARGE:
                if ("image".equals(kind)) {
                    return i18n.t("android.main.image_too_large");
                }
                if ("clipboard".equals(sourceTag)) {
                    return i18n.t("android.main.clipboard_too_large");
                }
                return i18n.t("error.too_large");
            case UNSUPPORTED_MEDIA:
                return i18n.t("error.image_decode");
            case FORBIDDEN_NETWORK:
                return i18n.t("error.forbidden_network");
            case RATE_LIMITED:
                return i18n.t("android.pair.rate_limited");
            case SERVER:
                return i18n.t("error.server");
            case BAD_RESPONSE:
                return i18n.t("error.bad_response");
            case PROTOCOL:
                return i18n.t("error.protocol");
            case UNAUTHORIZED:
                return i18n.t("error.unauthorized");
            case NOT_PAIRED:
                return i18n.t("android.main.not_connected");
            default:
                return i18n.t("error.network");
        }
    }

    // ------------------------------------------------------------------ share intent (paired)

    /** Called by the shell for ACTION_SEND while paired. Content is sent automatically. */
    public void handleShareIntent(Intent intent) {
        if (!isAdded() || getContext() == null || intent == null || delivery == null) {
            return;
        }
        ClipboardReader.Payload payload;
        try {
            payload = ClipboardReader.fromShareIntent(requireContext(), intent);
        } catch (RuntimeException e) {
            LogStore.appError("share intent extraction failed", e);
            showLocalError("error.image_decode");
            return;
        }
        if (payload.kind == ClipboardReader.Kind.TEXT) {
            LogStore.appInfo("share received: kind=text chars=" + payload.text.length());
            delivery.sendText(payload.text, ShareDeliveryEngine.SOURCE_SHARE);
        } else if (payload.kind == ClipboardReader.Kind.IMAGE) {
            LogStore.appInfo("share received: kind=image");
            delivery.sendImage(uriImageProvider(payload.imageUri, ShareDeliveryEngine.SOURCE_SHARE),
                    ShareDeliveryEngine.SOURCE_SHARE);
        } else if (payload.kind == ClipboardReader.Kind.SENSITIVE) {
            LogStore.appInfo("share received: sensitive flag set; content not read, not sent");
            showLocalError("android.main.clipboard_sensitive");
        } else if (payload.kind == ClipboardReader.Kind.NO_ACCESS) {
            LogStore.appInfo("share received: no access");
            showLocalError("android.main.clipboard_no_access");
        } else if (payload.kind == ClipboardReader.Kind.UNSUPPORTED) {
            LogStore.appInfo("share received: unsupported content");
            showLocalError("android.main.clipboard_unsupported");
        } else {
            LogStore.appInfo("share received: empty");
            showLocalError("android.main.clipboard_empty");
        }
    }

    // ------------------------------------------------------------------ copy to phone clipboard

    private void onCopyRequestedInternal(Clip clip) {
        if (clip == null || getContext() == null) {
            return;
        }
        if (clip.isImage()) {
            copyImageToClipboard(clip);
        } else {
            copyTextToClipboard(clip);
        }
    }

    private void copyTextToClipboard(Clip clip) {
        try {
            Context context = requireContext();
            ClipboardManager manager = (ClipboardManager) context.getSystemService(Context.CLIPBOARD_SERVICE);
            if (manager == null) {
                throw new IllegalStateException("ClipboardManager unavailable");
            }
            ClipData data = ClipData.newPlainText(i18n.t("common.text"), clip.text);
            manager.setPrimaryClip(data);
            LogStore.appInfo("copy decision: id=" + clip.id + " kind=text mode=clipdata-text chars="
                    + clip.text.length());
            Ui.toast(context, i18n.t("android.main.copied"));
        } catch (RuntimeException e) {
            LogStore.appError("copy text failed: id=" + clip.id, e);
            if (getContext() != null) {
                Ui.toast(requireContext(), i18n.t("android.main.copy_failed"));
            }
        }
    }

    private void copyImageToClipboard(final Clip clip) {
        final PairingBinding binding = prefs.currentBinding();
        if (binding == null) {
            if (getContext() != null) {
                Ui.toast(requireContext(), i18n.t("android.main.not_connected"));
            }
            return;
        }
        final String key = binding.sessionId + "|" + clip.id;
        if (!copying.add(key)) {
            return;
        }
        LogStore.appInfo("copy image requested: id=" + clip.id + " target=" + binding.receiverId);
        Ui.toast(requireContext(), i18n.t("android.main.image_loading"));
        mediaStore.ensureFile(clip.id, new MediaStore.FileCallback() {
            @Override
            public void onFile(File file) {
                copying.remove(key);
                if (!isAdded() || getView() == null || getContext() == null) {
                    return;
                }
                // MediaStore already drops callbacks after clearAll; this is a second guard so a
                // stale cache result can never write a new computer's clipboard or UI.
                PairingBinding now = prefs.currentBinding();
                if (now == null || !now.equals(binding)) {
                    return;
                }
                if (setImageClip(clip)) {
                    LogStore.appInfo("copy decision: id=" + clip.id + " kind=image mode=content-uri authority="
                            + ClipImageProvider.AUTHORITY);
                    Ui.toast(requireContext(), i18n.t("android.main.copied"));
                } else {
                    LogStore.appWarn("copy image failed: id=" + clip.id + " (clipboard write or provider check failed)");
                    Ui.toast(requireContext(), i18n.t("android.main.copy_image_failed"));
                }
            }

            @Override
            public void onError(ApiException error) {
                copying.remove(key);
                if (!isAdded() || getView() == null || getContext() == null) {
                    return;
                }
                if (error.kind == ApiException.Kind.UNAUTHORIZED) {
                    // Only the binding that started this download may be logged out by its 401.
                    session.reportUnauthorized(binding);
                    return;
                }
                PairingBinding now = prefs.currentBinding();
                if (now == null || !now.equals(binding)) {
                    return;
                }
                LogStore.appWarn("copy image download failed: id=" + clip.id + " " + error.describeForLog());
                Ui.toast(requireContext(), i18n.t("android.main.copy_image_failed"));
            }
        });
    }

    /**
     * Put a content:// URI on the clipboard. The URI points at ClipImageProvider (exported,
     * grantUriPermissions=true, read-only), so pasting apps can open the cached image even though
     * ClipData itself has no Intent flags. We verify the URI resolves through ContentResolver
     * before claiming success.
     */
    private boolean setImageClip(Clip clip) {
        try {
            Context context = requireContext();
            Uri uri = ClipImageProvider.uriFor(clip.id);
            ContentResolver resolver = context.getContentResolver();
            try (ParcelFileDescriptor pfd = resolver.openFileDescriptor(uri, "r")) {
                if (pfd == null) {
                    return false;
                }
            }
            ClipData data = ClipData.newUri(resolver, i18n.t("common.image"), uri);
            ClipboardManager manager = (ClipboardManager) context.getSystemService(Context.CLIPBOARD_SERVICE);
            if (manager == null) {
                return false;
            }
            manager.setPrimaryClip(data);
            return true;
        } catch (IOException | RuntimeException e) {
            // SecurityException is a RuntimeException subclass and is covered here too.
            LogStore.appError("writing image clip to clipboard failed: id=" + clip.id, e);
            return false;
        }
    }
}
