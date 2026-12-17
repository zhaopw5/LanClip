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
import android.view.View;
import android.widget.ImageButton;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.content.ContextCompat;
import androidx.recyclerview.widget.LinearLayoutManager;
import androidx.recyclerview.widget.RecyclerView;

import com.google.android.material.button.MaterialButton;
import com.google.android.material.dialog.MaterialAlertDialogBuilder;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Main screen: long-poll history, copy-to-clipboard, send clipboard/gallery/share content.
 * Sync only runs while this Activity is started (onStart..onStop); there is no background
 * service and no background clipboard listener.
 */
public class MainActivity extends BaseActivity implements SyncController.Listener {

    private static final int TONE_NEUTRAL = 0;
    private static final int TONE_SUCCESS = 1;
    private static final int TONE_ERROR = 2;

    private static final Comparator<Clip> SEQ_DESC = new Comparator<Clip>() {
        @Override
        public int compare(Clip a, Clip b) {
            int bySeq = Long.compare(b.seq, a.seq);
            return bySeq != 0 ? bySeq : a.id.compareTo(b.id);
        }
    };

    private View root;
    private TextView tvBrand;
    private TextView tvKicker;
    private TextView tvStatus;
    private TextView tvServer;
    private TextView tvOfflineHint;
    private TextView tvSendClipboardSub;
    private TextView tvPickImageSub;
    private TextView tvFeedback;
    private TextView tvHistoryTitle;
    private TextView tvCount;
    private TextView tvEmptyTitle;
    private TextView tvEmptyBody;
    private TextView tvForegroundNote;
    private TextView btnLanguage;
    private ImageButton btnLogs;
    private ImageButton btnSettings;
    private ImageButton btnRefresh;
    private MaterialButton btnSendClipboard;
    private MaterialButton btnPickImage;
    private MaterialButton btnRetryNow;
    private MaterialButton btnNewItems;
    private View statusDot;
    private LinearLayout offlineBanner;
    private LinearLayout emptyState;
    private RecyclerView rvClips;
    private LinearLayoutManager layoutManager;

    private ClipAdapter adapter;
    private SyncController controller;
    private MediaStore mediaStore;
    private ExecutorService sendExecutor;
    private final Handler uiHandler = new Handler(Looper.getMainLooper());
    private ActivityResultLauncher<String[]> openDocumentLauncher;

    private final Set<String> knownIds = new HashSet<>();
    private final Set<String> copying = new HashSet<>();
    /** Authoritative list shown by the adapter; always sorted by seq descending (newest first). */
    private final List<Clip> currentClips = new ArrayList<>();
    private boolean uiReady;
    private boolean initialLoaded;
    private boolean unauthorizedHandled;
    private boolean protocolDialogShown;
    private boolean stashInProgress;
    private int pendingNewCount;
    private int inFlightSends;
    private SyncController.State lastState = SyncController.State.CONNECTING;
    private String appliedDeviceName = "";

    // Pending share that was stashed while unpaired and is currently being sent automatically.
    private boolean pendingShareInFlight;
    private String pendingInFlightKind;
    private String pendingInFlightText;
    private String pendingInFlightPath;

    /** Source for image bytes to send: gallery URI, clipboard URI, share URI or pending file. */
    private interface ImageSource {
        byte[] read() throws IOException, ImageProcessor.ImageTooLargeException;
    }

    // ------------------------------------------------------------------ lifecycle

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (!prefs.isPaired()) {
            if (isSendIntent(getIntent())) {
                stashAndGoPair(getIntent());
            } else {
                startActivity(new Intent(this, PairActivity.class));
                finish();
            }
            return;
        }

        setContentView(R.layout.activity_main);
        root = findViewById(R.id.root);
        applyInsets(root);
        bindViews();
        applyTexts();

        mediaStore = MediaStore.get(this);
        sendExecutor = Executors.newSingleThreadExecutor();
        adapter = new ClipAdapter(this, new ClipAdapter.Listener() {
            @Override
            public void onCopyRequested(Clip clip) {
                onCopyRequestedInternal(clip);
            }
        });
        layoutManager = new LinearLayoutManager(this);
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

        controller = new SyncController(this, this);
        appliedDeviceName = prefs.getDeviceName();
        uiReady = true;

        openDocumentLauncher = registerForActivityResult(new ActivityResultContracts.OpenDocument(),
                uri -> onImagePicked(uri));

        wireActions();
        lastState = SyncController.State.CONNECTING;
        updateStatus(lastState);
        refreshEmptyState();
        updateCount();

        if (isSendIntent(getIntent())) {
            handleShareIntent(getIntent());
        }
    }

    @Override
    protected void onStart() {
        super.onStart();
        if (!uiReady) {
            return;
        }
        if (!ensureLanguageCurrent()) {
            return;
        }
        if (!prefs.isPaired()) {
            goToPairingCleared();
            return;
        }
        if (controller != null) {
            controller.start();
        }
        maybeSendPendingShare();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (!uiReady) {
            return;
        }
        if (!ensureLanguageCurrent()) {
            return;
        }
        updateServerLine();
        String currentName = prefs.getDeviceName();
        if (!currentName.equals(appliedDeviceName)) {
            appliedDeviceName = currentName;
            if (adapter != null) {
                adapter.notifyDataSetChanged();
            }
        }
    }

    @Override
    protected void onStop() {
        if (controller != null) {
            controller.stop();
        }
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        if (controller != null) {
            controller.release();
        }
        if (sendExecutor != null) {
            sendExecutor.shutdownNow();
        }
        super.onDestroy();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        if (intent == null) {
            return;
        }
        setIntent(intent);
        if (isSendIntent(intent)) {
            if (!prefs.isPaired()) {
                stashAndGoPair(intent);
            } else {
                handleShareIntent(intent);
            }
        }
    }

    private static boolean isSendIntent(Intent intent) {
        return intent != null && Intent.ACTION_SEND.equals(intent.getAction());
    }

    private void bindViews() {
        tvBrand = findViewById(R.id.tvBrand);
        tvKicker = findViewById(R.id.tvKicker);
        tvStatus = findViewById(R.id.tvStatus);
        tvServer = findViewById(R.id.tvServer);
        tvOfflineHint = findViewById(R.id.tvOfflineHint);
        tvSendClipboardSub = findViewById(R.id.tvSendClipboardSub);
        tvPickImageSub = findViewById(R.id.tvPickImageSub);
        tvFeedback = findViewById(R.id.tvFeedback);
        tvHistoryTitle = findViewById(R.id.tvHistoryTitle);
        tvCount = findViewById(R.id.tvCount);
        tvEmptyTitle = findViewById(R.id.tvEmptyTitle);
        tvEmptyBody = findViewById(R.id.tvEmptyBody);
        tvForegroundNote = findViewById(R.id.tvForegroundNote);
        btnLanguage = findViewById(R.id.btnLanguage);
        btnLogs = findViewById(R.id.btnLogs);
        btnSettings = findViewById(R.id.btnSettings);
        btnRefresh = findViewById(R.id.btnRefresh);
        btnSendClipboard = findViewById(R.id.btnSendClipboard);
        btnPickImage = findViewById(R.id.btnPickImage);
        btnRetryNow = findViewById(R.id.btnRetryNow);
        btnNewItems = findViewById(R.id.btnNewItems);
        statusDot = findViewById(R.id.statusDot);
        offlineBanner = findViewById(R.id.offlineBanner);
        emptyState = findViewById(R.id.emptyState);
        rvClips = findViewById(R.id.rvClips);
    }

    private void applyTexts() {
        tvBrand.setText(i18n.t("app.name"));
        tvKicker.setText(i18n.t("android.main.kicker"));
        btnLanguage.setText(i18n.currentLanguageName());
        btnLanguage.setContentDescription(i18n.t("android.cd.language"));
        btnLogs.setContentDescription(i18n.t("android.cd.logs"));
        btnSettings.setContentDescription(i18n.t("android.cd.settings"));
        btnRefresh.setContentDescription(i18n.t("android.cd.refresh"));
        tvSendClipboardSub.setText(i18n.t("android.main.send_clipboard_sub"));
        tvPickImageSub.setText(i18n.t("android.main.pick_image_sub"));
        tvHistoryTitle.setText(i18n.t("android.main.history_title"));
        tvEmptyTitle.setText(i18n.t("android.main.empty_title"));
        tvEmptyBody.setText(i18n.t("android.main.empty_body"));
        tvForegroundNote.setText(i18n.t("android.main.foreground_note"));
        tvOfflineHint.setText(i18n.t("android.main.offline_hint"));
        btnRetryNow.setText(i18n.t("android.main.retry_now"));
        btnNewItems.setContentDescription(i18n.t("android.main.scroll_to_top"));
        offlineBanner.setBackgroundTintList(ColorStateList.valueOf(
                ContextCompat.getColor(this, R.color.warning_soft)));
        btnSendClipboard.setText(i18n.t("android.main.send_clipboard"));
        btnPickImage.setText(i18n.t("android.main.pick_image"));
    }

    private void wireActions() {
        btnLanguage.setOnClickListener(v -> showLanguageDialog());
        btnSettings.setOnClickListener(v -> startActivity(new Intent(this, SettingsActivity.class)));
        btnLogs.setOnClickListener(v -> startActivity(new Intent(this, LogsActivity.class)));
        btnRefresh.setOnClickListener(v -> {
            LogStore.appInfo("manual refresh requested from main");
            if (controller != null) {
                // start() cleanly aborts any in-flight request and reloads the latest 50;
                // it also revives polling if a protocol mismatch had stopped the loop.
                controller.start();
            }
        });
        btnRetryNow.setOnClickListener(v -> {
            LogStore.netInfo("manual retry requested from offline banner");
            if (controller != null) {
                // Restarting immediately skips the remaining backoff delay.
                controller.start();
            }
        });
        btnSendClipboard.setOnClickListener(v -> onSendClipboardClicked());
        btnPickImage.setOnClickListener(v -> onPickImageClicked());
        btnNewItems.setOnClickListener(v -> {
            pendingNewCount = 0;
            btnNewItems.setVisibility(View.GONE);
            rvClips.scrollToPosition(0);
        });
    }

    // ------------------------------------------------------------------ status + list

    @Override
    public void onState(SyncController.State state) {
        lastState = state;
        updateStatus(state);
        refreshEmptyState();
    }

    @Override
    public void onInitialClips(List<Clip> clips, long cursor) {
        initialLoaded = true;
        List<Clip> sorted = new ArrayList<>(clips);
        Collections.sort(sorted, SEQ_DESC);
        knownIds.clear();
        for (Clip clip : sorted) {
            knownIds.add(clip.id);
        }
        currentClips.clear();
        currentClips.addAll(sorted);
        pendingNewCount = 0;
        btnNewItems.setVisibility(View.GONE);
        adapter.setItems(new ArrayList<>(currentClips));
        updateCount();
        refreshEmptyState();
        if (!sorted.isEmpty()) {
            rvClips.scrollToPosition(0);
        }
    }

    @Override
    public void onNewClips(List<Clip> clips) {
        List<Clip> fresh = new ArrayList<>();
        for (Clip clip : clips) {
            if (knownIds.add(clip.id)) {
                fresh.add(clip);
            }
        }
        if (fresh.isEmpty()) {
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
        // Merge + full sort instead of blind prepend: an own-send clip may already sit above
        // older clips returned later by the long poll, so seq order must be authoritative.
        currentClips.addAll(fresh);
        Collections.sort(currentClips, SEQ_DESC);
        adapter.setItems(new ArrayList<>(currentClips));
        updateCount();
        refreshEmptyState();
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
    public void onServerName(String serverName) {
        updateServerLine();
    }

    @Override
    public void onUnauthorized() {
        handleUnauthorized();
    }

    @Override
    public void onProtocolMismatch() {
        if (isFinishing() || isDestroyed() || protocolDialogShown) {
            return;
        }
        protocolDialogShown = true;
        LogStore.appError("protocol mismatch with the computer; showing upgrade hint");
        // The sync loop stopped; surface the offline banner so "retry now"/refresh can revive it
        // after the computer has been upgraded.
        lastState = SyncController.State.OFFLINE;
        updateStatus(lastState);
        refreshEmptyState();
        new MaterialAlertDialogBuilder(this)
                .setTitle(i18n.t("app.name"))
                .setMessage(i18n.t("error.protocol"))
                .setPositiveButton(i18n.t("common.ok"), (dialog, which) -> protocolDialogShown = false)
                .setOnCancelListener(dialog -> protocolDialogShown = false)
                .show();
    }

    private void updateStatus(SyncController.State state) {
        int dotColor;
        String text;
        if (state == SyncController.State.CONNECTED) {
            dotColor = ContextCompat.getColor(this, R.color.brand_teal);
            text = i18n.t("android.main.connected");
        } else if (state == SyncController.State.OFFLINE) {
            dotColor = ContextCompat.getColor(this, R.color.warning);
            text = i18n.t("android.main.offline");
        } else {
            dotColor = ContextCompat.getColor(this, R.color.brand_blue);
            text = i18n.t("android.main.connecting");
        }
        statusDot.setBackgroundTintList(ColorStateList.valueOf(dotColor));
        tvStatus.setText(text);
        boolean offline = state == SyncController.State.OFFLINE;
        offlineBanner.setVisibility(offline ? View.VISIBLE : View.GONE);
        if (offline) {
            tvOfflineHint.setText(i18n.t("android.main.offline_hint"));
            btnRetryNow.setText(i18n.t("android.main.retry_now"));
        }
        updateServerLine();
    }

    private void updateServerLine() {
        String server = prefs.getServerName();
        String address = prefs.addressText();
        if (server == null || server.isEmpty()) {
            tvServer.setText(address);
        } else {
            tvServer.setText(server + " · " + address);
        }
    }

    private void updateCount() {
        int count = adapter == null ? 0 : adapter.getItemCount();
        tvCount.setText(count > 0 ? i18n.t("android.main.history_count", "count", String.valueOf(count)) : "");
    }

    private void refreshEmptyState() {
        boolean isEmpty = adapter == null || adapter.getItemCount() == 0;
        boolean showEmpty = isEmpty && (initialLoaded || lastState == SyncController.State.OFFLINE);
        emptyState.setVisibility(showEmpty ? View.VISIBLE : View.GONE);
        rvClips.setVisibility(showEmpty ? View.GONE : View.VISIBLE);
    }

    private boolean isAtTop() {
        if (layoutManager == null) {
            return true;
        }
        int position = layoutManager.findFirstVisibleItemPosition();
        return position == RecyclerView.NO_POSITION || position == 0;
    }

    private void addOwnClip(Clip clip) {
        if (clip == null) {
            return;
        }
        if (knownIds.add(clip.id)) {
            currentClips.add(clip);
            Collections.sort(currentClips, SEQ_DESC);
            adapter.setItems(new ArrayList<>(currentClips));
            updateCount();
            refreshEmptyState();
        }
        pendingNewCount = 0;
        btnNewItems.setVisibility(View.GONE);
        rvClips.scrollToPosition(0);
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
            bg = R.color.brand_teal_soft;
            fg = R.color.brand_teal_dark;
        } else if (tone == TONE_ERROR) {
            bg = R.color.danger_soft;
            fg = R.color.danger;
        } else {
            bg = R.color.brand_blue_soft;
            fg = R.color.brand_navy;
        }
        tvFeedback.setText(message);
        tvFeedback.setTextColor(ContextCompat.getColor(this, fg));
        tvFeedback.setBackgroundTintList(ColorStateList.valueOf(ContextCompat.getColor(this, bg)));
        tvFeedback.setVisibility(View.VISIBLE);
    }

    private void showLocalError(String key) {
        String message = i18n.t(key);
        setFeedback(message, TONE_ERROR);
        Ui.toast(this, message);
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

    private static String newClientId() {
        return "a" + UUID.randomUUID().toString().replace("-", "");
    }

    private boolean isRetryable(ApiException e) {
        return e.kind == ApiException.Kind.NETWORK
                || e.kind == ApiException.Kind.TIMEOUT
                || e.kind == ApiException.Kind.SERVER
                || e.kind == ApiException.Kind.UNAUTHORIZED;
    }

    private void finishPendingFailure(boolean restore) {
        if (restore && pendingInFlightKind != null && !prefs.hasPendingShare()) {
            if ("text".equals(pendingInFlightKind)) {
                prefs.setPendingText(pendingInFlightText);
                LogStore.appInfo("pending text share restored for a later retry");
            } else if ("image".equals(pendingInFlightKind)) {
                prefs.setPendingImage(pendingInFlightPath);
                LogStore.appInfo("pending image share restored for a later retry");
            }
        }
        pendingShareInFlight = false;
        pendingInFlightKind = null;
        pendingInFlightText = null;
        pendingInFlightPath = null;
    }

    // ------------------------------------------------------------------ clipboard -> computer

    private void onSendClipboardClicked() {
        if (inFlightSends > 0) {
            return;
        }
        ClipboardReader.Payload payload = ClipboardReader.readPrimaryClip(this);
        if (payload.kind == ClipboardReader.Kind.TEXT) {
            LogStore.appInfo("clipboard send: kind=text chars=" + payload.text.length());
            submitText(payload.text, "clipboard");
        } else if (payload.kind == ClipboardReader.Kind.IMAGE) {
            LogStore.appInfo("clipboard send: kind=image uri-scheme="
                    + (payload.imageUri == null ? "-" : payload.imageUri.getScheme()));
            final Uri uri = payload.imageUri;
            submitImage(new ImageSource() {
                @Override
                public byte[] read() throws IOException, ImageProcessor.ImageTooLargeException {
                    return ImageProcessor.readUri(getContentResolver(), uri);
                }
            }, "clipboard", "android.main.image_reading");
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
        try {
            openDocumentLauncher.launch(new String[]{"image/*"});
        } catch (RuntimeException e) {
            LogStore.appError("could not open image picker", e);
            showLocalError("error.image_decode");
        }
    }

    private void onImagePicked(Uri uri) {
        if (uri == null || isFinishing() || isDestroyed()) {
            return;
        }
        LogStore.appInfo("gallery image picked; reading and compressing");
        final Uri picked = uri;
        submitImage(new ImageSource() {
            @Override
            public byte[] read() throws IOException, ImageProcessor.ImageTooLargeException {
                return ImageProcessor.readUri(getContentResolver(), picked);
            }
        }, "picker", "android.main.image_reading");
    }

    private void submitText(final String text, final String sourceTag) {
        if (text == null || text.trim().isEmpty()) {
            if ("pending".equals(sourceTag)) {
                finishPendingFailure(false);
            }
            showLocalError("android.main.clipboard_empty");
            return;
        }
        if (text.length() > ClipboardReader.MAX_TEXT_CHARS) {
            if ("pending".equals(sourceTag)) {
                finishPendingFailure(false);
            }
            showLocalError("android.main.clipboard_too_large");
            return;
        }
        beginSend(i18n.t("common.sending"));
        try {
            sendExecutor.execute(new Runnable() {
                @Override
                public void run() {
                    try {
                        ApiClient client = ApiClient.forStoredPairing(MainActivity.this);
                        Clip clip = client.postText(text, newClientId());
                        LogStore.appInfo("send text: chars=" + text.length() + " bytes="
                                + text.getBytes(StandardCharsets.UTF_8).length + " source=" + sourceTag
                                + " clipId=" + clip.id);
                        uiHandler.post(() -> onSendSuccess(clip, "text", sourceTag));
                    } catch (ApiException e) {
                        LogStore.appWarn("send text failed: " + e.describeForLog() + " chars=" + text.length()
                                + " source=" + sourceTag);
                        uiHandler.post(() -> onSendFailure(e, "text", sourceTag));
                    } catch (RuntimeException e) {
                        LogStore.appError("send text crashed", e);
                        uiHandler.post(() -> onSendFailure(
                                new ApiException(ApiException.Kind.NETWORK, "unexpected error"), "text", sourceTag));
                    }
                }
            });
        } catch (RuntimeException e) {
            endSend();
            if ("pending".equals(sourceTag)) {
                finishPendingFailure(false);
            }
            LogStore.appError("could not queue text send", e);
            showLocalError("error.network");
        }
    }

    private void submitImage(final ImageSource source, final String sourceTag, final String loadingKey) {
        beginSend(i18n.t(loadingKey));
        try {
            sendExecutor.execute(new Runnable() {
                @Override
                public void run() {
                    try {
                        byte[] raw = source.read();
                        ImageProcessor.Prepared prepared = ImageProcessor.prepare(raw);
                        ApiClient client = ApiClient.forStoredPairing(MainActivity.this);
                        Clip clip = client.postImage(prepared.mime, prepared.bytes, newClientId());
                        LogStore.appInfo("send image: " + prepared.width + "x" + prepared.height + " "
                                + prepared.mime + " bytes=" + prepared.bytes.length + " source=" + sourceTag
                                + " clipId=" + clip.id);
                        uiHandler.post(() -> onSendSuccess(clip, "image", sourceTag));
                    } catch (ImageProcessor.ImageTooLargeException e) {
                        LogStore.appWarn("send image rejected: too large: " + e.getMessage()
                                + " source=" + sourceTag);
                        final String key = "clipboard".equals(sourceTag)
                                ? "android.main.clipboard_too_large" : "android.main.image_too_large";
                        uiHandler.post(() -> onLocalFailure(key, "image", sourceTag));
                    } catch (ImageProcessor.ImageDecodeException e) {
                        LogStore.appWarn("send image rejected: decode failed: " + e.getMessage()
                                + " source=" + sourceTag);
                        uiHandler.post(() -> onLocalFailure("error.image_decode", "image", sourceTag));
                    } catch (SecurityException e) {
                        LogStore.appWarn("send image rejected: access denied source=" + sourceTag + " "
                                + LogStore.describe(e));
                        final String key = "clipboard".equals(sourceTag)
                                ? "android.main.clipboard_no_access" : "error.image_decode";
                        uiHandler.post(() -> onLocalFailure(key, "image", sourceTag));
                    } catch (IOException e) {
                        LogStore.appWarn("send image rejected: read failed source=" + sourceTag + " "
                                + LogStore.describe(e));
                        uiHandler.post(() -> onLocalFailure("error.image_decode", "image", sourceTag));
                    } catch (ApiException e) {
                        LogStore.appWarn("send image failed: " + e.describeForLog() + " source=" + sourceTag);
                        uiHandler.post(() -> onSendFailure(e, "image", sourceTag));
                    } catch (OutOfMemoryError e) {
                        LogStore.appError("send image ran out of memory; source=" + sourceTag);
                        final String key = "clipboard".equals(sourceTag)
                                ? "android.main.clipboard_too_large" : "android.main.image_too_large";
                        uiHandler.post(() -> onLocalFailure(key, "image", sourceTag));
                    } catch (RuntimeException e) {
                        LogStore.appError("send image crashed", e);
                        uiHandler.post(() -> onSendFailure(
                                new ApiException(ApiException.Kind.NETWORK, "unexpected error"), "image", sourceTag));
                    }
                }
            });
        } catch (RuntimeException e) {
            endSend();
            if ("pending".equals(sourceTag)) {
                finishPendingFailure(false);
            }
            LogStore.appError("could not queue image send", e);
            showLocalError("error.network");
        }
    }

    private void onSendSuccess(Clip clip, String kind, String sourceTag) {
        endSend();
        if ("pending".equals(sourceTag)) {
            finishPendingFailure(false);
        }
        if (isFinishing() || isDestroyed()) {
            return;
        }
        addOwnClip(clip);
        String message = "image".equals(kind)
                ? i18n.t("android.main.sent_image") : i18n.t("android.main.sent_text");
        setFeedback(message, TONE_SUCCESS);
        Ui.toast(this, message);
    }

    private void onSendFailure(ApiException error, String kind, String sourceTag) {
        endSend();
        if ("pending".equals(sourceTag)) {
            finishPendingFailure(isRetryable(error));
        }
        if (isFinishing() || isDestroyed()) {
            return;
        }
        if (error.kind == ApiException.Kind.UNAUTHORIZED) {
            handleUnauthorized();
            return;
        }
        String message = sendErrorMessage(error, kind, sourceTag);
        setFeedback(message, TONE_ERROR);
        Ui.toast(this, message);
    }

    private void onLocalFailure(String messageKey, String kind, String sourceTag) {
        endSend();
        if ("pending".equals(sourceTag)) {
            finishPendingFailure(false);
        }
        if (isFinishing() || isDestroyed()) {
            return;
        }
        String message = i18n.t(messageKey);
        setFeedback(message, TONE_ERROR);
        Ui.toast(this, message);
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

    // ------------------------------------------------------------------ share intent

    private void handleShareIntent(Intent intent) {
        // Consume the share intent so a recreate (language switch/rotation) does not re-send it.
        setIntent(new Intent(this, MainActivity.class));
        ClipboardReader.Payload payload;
        try {
            payload = ClipboardReader.fromShareIntent(this, intent);
        } catch (RuntimeException e) {
            LogStore.appError("share intent extraction failed", e);
            showLocalError("error.image_decode");
            return;
        }
        if (payload.kind == ClipboardReader.Kind.TEXT) {
            LogStore.appInfo("share received: kind=text chars=" + payload.text.length());
            submitText(payload.text, "share");
        } else if (payload.kind == ClipboardReader.Kind.IMAGE) {
            LogStore.appInfo("share received: kind=image");
            final Uri uri = payload.imageUri;
            submitImage(new ImageSource() {
                @Override
                public byte[] read() throws IOException, ImageProcessor.ImageTooLargeException {
                    return ImageProcessor.readUri(getContentResolver(), uri);
                }
            }, "share", "android.main.image_reading");
        } else if (payload.kind == ClipboardReader.Kind.SENSITIVE) {
            // Shared content may also carry EXTRA_IS_SENSITIVE; refuse it without reading.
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

    /** Share arrived while not paired: stash bytes/text, then open pairing. */
    private void stashAndGoPair(Intent intent) {
        if (stashInProgress) {
            return;
        }
        stashInProgress = true;
        LogStore.appInfo("share received while not paired; stashing pending content");
        final Intent shareIntent = intent;
        new Thread(() -> {
            String errorKey = null;
            try {
                ClipboardReader.Payload payload = ClipboardReader.fromShareIntent(getApplicationContext(), shareIntent);
                if (payload.kind == ClipboardReader.Kind.TEXT) {
                    if (payload.text.trim().isEmpty()) {
                        errorKey = "android.main.clipboard_empty";
                    } else if (payload.text.length() > ClipboardReader.MAX_TEXT_CHARS) {
                        errorKey = "android.main.clipboard_too_large";
                    } else {
                        prefs.setPendingText(payload.text);
                        LogStore.appInfo("pending share stashed: kind=text chars=" + payload.text.length());
                    }
                } else if (payload.kind == ClipboardReader.Kind.IMAGE) {
                    byte[] raw = ImageProcessor.readUri(getContentResolver(), payload.imageUri);
                    File dir = new File(getFilesDir(), "pending");
                    if (!dir.exists() && !dir.mkdirs()) {
                        throw new IOException("cannot create pending directory");
                    }
                    File file = new File(dir, "share_image.raw");
                    try (FileOutputStream out = new FileOutputStream(file, false)) {
                        out.write(raw);
                    }
                    prefs.setPendingImage(file.getAbsolutePath());
                    LogStore.appInfo("pending share stashed: kind=image sourceBytes=" + raw.length);
                } else if (payload.kind == ClipboardReader.Kind.SENSITIVE) {
                    // Never stash sensitive content for a later automatic upload.
                    errorKey = "android.main.clipboard_sensitive";
                    LogStore.appInfo("pending share not stashed: sensitive flag set; content not read");
                } else if (payload.kind == ClipboardReader.Kind.NO_ACCESS) {
                    errorKey = "android.main.clipboard_no_access";
                } else if (payload.kind == ClipboardReader.Kind.UNSUPPORTED) {
                    errorKey = "android.main.clipboard_unsupported";
                } else {
                    errorKey = "android.main.clipboard_empty";
                }
            } catch (ImageProcessor.ImageTooLargeException e) {
                errorKey = "android.main.image_too_large";
                LogStore.appWarn("share stash rejected: too large: " + e.getMessage());
            } catch (OutOfMemoryError e) {
                errorKey = "android.main.image_too_large";
                LogStore.appError("share stash ran out of memory");
            } catch (SecurityException e) {
                errorKey = "error.image_decode";
                LogStore.appWarn("share stash access denied: " + LogStore.describe(e));
            } catch (IOException e) {
                errorKey = "error.image_decode";
                LogStore.appWarn("share stash failed: " + LogStore.describe(e));
            } catch (RuntimeException e) {
                errorKey = "error.image_decode";
                LogStore.appError("share stash crashed", e);
            }
            final String finalErrorKey = errorKey;
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) {
                    return;
                }
                String message = finalErrorKey != null
                        ? i18n.t(finalErrorKey) : i18n.t("android.pair.pending_share");
                Ui.toast(getApplicationContext(), message);
                startActivity(new Intent(MainActivity.this, PairActivity.class));
                finish();
            });
        }, "lanclip-stash").start();
    }

    private void maybeSendPendingShare() {
        if (pendingShareInFlight || !prefs.hasPendingShare()) {
            return;
        }
        final String kind = prefs.getPendingKind();
        final String text = prefs.getPendingText();
        final String path = prefs.getPendingImagePath();
        prefs.clearPendingShare();
        pendingShareInFlight = true;
        pendingInFlightKind = kind;
        pendingInFlightText = text;
        pendingInFlightPath = path;
        LogStore.appInfo("pending share detected after pairing: kind=" + kind + "; sending automatically");
        if ("text".equals(kind)) {
            submitText(text, "pending");
        } else if ("image".equals(kind)) {
            final File file = new File(path == null ? "" : path);
            submitImage(new ImageSource() {
                @Override
                public byte[] read() throws IOException, ImageProcessor.ImageTooLargeException {
                    if (!file.isFile()) {
                        throw new IOException("pending image file is missing");
                    }
                    try (FileInputStream in = new FileInputStream(file)) {
                        return ImageProcessor.readBytes(in, ImageProcessor.MAX_SOURCE_BYTES);
                    }
                }
            }, "pending", "android.main.image_reading");
        } else {
            finishPendingFailure(false);
        }
    }

    // ------------------------------------------------------------------ copy to phone clipboard

    private void onCopyRequestedInternal(Clip clip) {
        if (clip == null) {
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
            ClipboardManager manager = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
            if (manager == null) {
                throw new IllegalStateException("ClipboardManager unavailable");
            }
            ClipData data = ClipData.newPlainText(i18n.t("common.text"), clip.text);
            manager.setPrimaryClip(data);
            LogStore.appInfo("copy decision: id=" + clip.id + " kind=text mode=clipdata-text chars="
                    + clip.text.length());
            Ui.toast(this, i18n.t("android.main.copied"));
        } catch (RuntimeException e) {
            LogStore.appError("copy text failed: id=" + clip.id, e);
            Ui.toast(this, i18n.t("android.main.copy_failed"));
        }
    }

    private void copyImageToClipboard(final Clip clip) {
        if (!copying.add(clip.id)) {
            return;
        }
        LogStore.appInfo("copy image requested: id=" + clip.id);
        Ui.toast(this, i18n.t("android.main.image_loading"));
        mediaStore.ensureFile(clip.id, new MediaStore.FileCallback() {
            @Override
            public void onFile(File file) {
                copying.remove(clip.id);
                if (isFinishing() || isDestroyed()) {
                    return;
                }
                if (setImageClip(clip)) {
                    LogStore.appInfo("copy decision: id=" + clip.id + " kind=image mode=content-uri authority="
                            + ClipImageProvider.AUTHORITY);
                    Ui.toast(MainActivity.this, i18n.t("android.main.copied"));
                } else {
                    LogStore.appWarn("copy image failed: id=" + clip.id + " (clipboard write or provider check failed)");
                    Ui.toast(MainActivity.this, i18n.t("android.main.copy_image_failed"));
                }
            }

            @Override
            public void onError(ApiException error) {
                copying.remove(clip.id);
                if (isFinishing() || isDestroyed()) {
                    return;
                }
                if (error.kind == ApiException.Kind.UNAUTHORIZED) {
                    handleUnauthorized();
                    return;
                }
                LogStore.appWarn("copy image download failed: id=" + clip.id + " " + error.describeForLog());
                Ui.toast(MainActivity.this, i18n.t("android.main.copy_image_failed"));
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
            Uri uri = ClipImageProvider.uriFor(clip.id);
            ContentResolver resolver = getContentResolver();
            // ClipData.newUri() asks the ContentResolver for the MIME type (our provider sniffs
            // PNG/JPEG magic bytes), so the ClipDescription carries image/png or image/jpeg.
            try (ParcelFileDescriptor pfd = resolver.openFileDescriptor(uri, "r")) {
                if (pfd == null) {
                    return false;
                }
            }
            ClipData data = ClipData.newUri(resolver, i18n.t("common.image"), uri);
            ClipboardManager manager = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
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

    // ------------------------------------------------------------------ unauthorized

    private void handleUnauthorized() {
        if (unauthorizedHandled || isFinishing() || isDestroyed()) {
            return;
        }
        unauthorizedHandled = true;
        LogStore.appWarn("server rejected the saved token (401); clearing credentials and returning to pairing");
        if (controller != null) {
            controller.stop();
        }
        prefs.clearPairing();
        Ui.toast(getApplicationContext(), i18n.t("android.main.unauthorized"));
        goToPairingCleared();
    }
}
