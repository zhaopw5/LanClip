package com.lanclip.app;

import android.content.Context;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.os.Bundle;
import android.view.View;
import android.view.Window;
import android.widget.FrameLayout;
import android.widget.ImageButton;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.activity.OnBackPressedCallback;
import androidx.annotation.NonNull;
import androidx.core.content.ContextCompat;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import androidx.fragment.app.FragmentManager;
import androidx.fragment.app.FragmentTransaction;

import com.google.android.material.dialog.MaterialAlertDialogBuilder;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;

/**
 * Single shell for Phase 07 ("Signal Paper").
 *
 * <p>Owns the fixed top bar, the fixed bottom navigation (Clipboard / Files / Device) and the
 * page container. All clipboard business lives in {@link ClipboardFragment}; device state in
 * {@link DeviceFragment}; the closed A8 placeholder in {@link FilesFragment}. The only sync
 * lifetime owner is the process-unique {@link ForegroundSession}; this Activity forwards
 * onStart/onStop to it and never starts its own polling loop. Tab switches only show/hide
 * fragments, so they never restart sync.</p>
 *
 * <p>Share intents are still received here (same exported Activity + filters as before) and are
 * routed to the clipboard page. Unpaired shares keep the old stash-then-pair behaviour.</p>
 */
public class MainActivity extends BaseActivity
        implements ForegroundSession.Listener, ShellHost {

    private static final String STATE_TAB = "lanclip_shell_tab";

    private View root;
    private LinearLayout topBar;
    private LinearLayout bottomNav;
    private LinearLayout connectionPill;
    private View pillDot;
    private TextView tvConnectionPill;
    private TextView tvShellBrand;
    private ImageButton btnShellSettings;
    private FrameLayout pageContainer;

    private LinearLayout navClipboard;
    private LinearLayout navFiles;
    private LinearLayout navDevice;
    private ImageView ivNavClipboard;
    private ImageView ivNavFiles;
    private ImageView ivNavDevice;
    private TextView tvNavClipboard;
    private TextView tvNavFiles;
    private TextView tvNavDevice;
    private TextView navFilesBadge;

    private ForegroundSession session;
    private final ShellNavigation navigation = new ShellNavigation();
    private ClipboardFragment clipboardFragment;
    private DeviceFragment deviceFragment;
    private FilesFragment filesFragment;

    private boolean shellReady;
    private boolean unauthorizedHandled;
    private boolean protocolDialogShown;
    private boolean stashInProgress;
    private Intent pendingShareIntent;

    private final OnBackPressedCallback backCallback = new OnBackPressedCallback(true) {
        @Override
        public void handleOnBackPressed() {
            ShellNavigation.BackAction action = navigation.handleBack();
            if (action == ShellNavigation.BackAction.SWITCH_TO_CLIPBOARD) {
                selectTab(AppTab.CLIPBOARD);
            } else {
                // Clipboard is the root: delegate to the system default (finish).
                setEnabled(false);
                getOnBackPressedDispatcher().onBackPressed();
            }
        }
    };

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

        setContentView(R.layout.activity_shell);
        bindViews();
        applyTexts();
        applyShellInsets();

        session = ForegroundSession.get(this);
        if (savedInstanceState != null) {
            navigation.restore(savedInstanceState.getString(STATE_TAB));
            clipboardFragment = (ClipboardFragment) getSupportFragmentManager().findFragmentByTag("clipboard");
            deviceFragment = (DeviceFragment) getSupportFragmentManager().findFragmentByTag("device");
            filesFragment = (FilesFragment) getSupportFragmentManager().findFragmentByTag("files");
        }
        setupFragments();
        wireNavigation();
        getOnBackPressedDispatcher().addCallback(this, backCallback);

        // Consume an ACTION_SEND that launched the Activity; dispatch after fragments start.
        if (isSendIntent(getIntent())) {
            pendingShareIntent = getIntent();
            setIntent(new Intent(this, MainActivity.class));
        }

        selectTab(navigation.currentTab());
        updateConnectionUi();
        shellReady = true;
    }

    private void setupFragments() {
        FragmentManager fm = getSupportFragmentManager();
        FragmentTransaction tx = fm.beginTransaction();
        boolean changed = false;
        if (filesFragment == null) {
            filesFragment = new FilesFragment();
            tx.add(R.id.pageContainer, filesFragment, "files");
            changed = true;
        }
        if (deviceFragment == null) {
            deviceFragment = new DeviceFragment();
            tx.add(R.id.pageContainer, deviceFragment, "device");
            changed = true;
        }
        if (clipboardFragment == null) {
            clipboardFragment = new ClipboardFragment();
            tx.add(R.id.pageContainer, clipboardFragment, "clipboard");
            changed = true;
        }
        if (changed) {
            tx.commitNow();
        }
    }

    @Override
    protected void onStart() {
        super.onStart();
        if (!shellReady) {
            return;
        }
        if (!ensureLanguageCurrent()) {
            return;
        }
        if (!prefs.isPaired()) {
            goToPairingCleared();
            return;
        }
        session.addListener(this);
        session.onShellStarted();
        updateConnectionUi();
        dispatchPendingShare();
    }

    @Override
    protected void onStop() {
        if (shellReady && session != null) {
            session.removeListener(this);
            session.onShellStopped();
        }
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        if (shellReady && session != null) {
            session.removeListener(this);
            if (isFinishing()) {
                // Process-level session: only tear down the controller when the shell really
                // finishes (not on a configuration/language recreate).
                session.onShellDestroyed();
            }
        }
        super.onDestroy();
    }

    @Override
    protected void onSaveInstanceState(@NonNull Bundle outState) {
        super.onSaveInstanceState(outState);
        outState.putString(STATE_TAB, navigation.toSavedName());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        if (intent == null) {
            return;
        }
        if (!isSendIntent(intent)) {
            setIntent(intent);
            return;
        }
        if (!prefs.isPaired()) {
            stashAndGoPair(intent);
            return;
        }
        // Consume the share intent and let the clipboard page process it exactly once.
        setIntent(new Intent(this, MainActivity.class));
        pendingShareIntent = intent;
        if (shellReady && getLifecycle().getCurrentState().isAtLeast(androidx.lifecycle.Lifecycle.State.STARTED)) {
            dispatchPendingShare();
        }
    }

    private static boolean isSendIntent(Intent intent) {
        return intent != null && Intent.ACTION_SEND.equals(intent.getAction());
    }

    private void dispatchPendingShare() {
        if (pendingShareIntent == null || clipboardFragment == null || !clipboardFragment.isAdded()) {
            return;
        }
        Intent share = pendingShareIntent;
        pendingShareIntent = null;
        selectTab(AppTab.CLIPBOARD);
        clipboardFragment.handleShareIntent(share);
    }

    // ------------------------------------------------------------------ views / texts

    private void bindViews() {
        root = findViewById(R.id.root);
        topBar = findViewById(R.id.shellTopBar);
        bottomNav = findViewById(R.id.bottomNav);
        connectionPill = findViewById(R.id.connectionPill);
        pillDot = findViewById(R.id.pillDot);
        tvConnectionPill = findViewById(R.id.tvConnectionPill);
        tvShellBrand = findViewById(R.id.tvShellBrand);
        btnShellSettings = findViewById(R.id.btnShellSettings);
        pageContainer = findViewById(R.id.pageContainer);
        navClipboard = findViewById(R.id.navClipboard);
        navFiles = findViewById(R.id.navFiles);
        navDevice = findViewById(R.id.navDevice);
        ivNavClipboard = findViewById(R.id.ivNavClipboard);
        ivNavFiles = findViewById(R.id.ivNavFiles);
        ivNavDevice = findViewById(R.id.ivNavDevice);
        tvNavClipboard = findViewById(R.id.tvNavClipboard);
        tvNavFiles = findViewById(R.id.tvNavFiles);
        tvNavDevice = findViewById(R.id.tvNavDevice);
        navFilesBadge = findViewById(R.id.navFilesBadge);
    }

    private void applyTexts() {
        tvShellBrand.setText(i18n.t("app.name"));
        btnShellSettings.setContentDescription(i18n.t("android.cd.settings"));
        tvNavClipboard.setText(i18n.t(AppTab.CLIPBOARD.titleKey));
        tvNavFiles.setText(i18n.t(AppTab.FILES.titleKey));
        tvNavDevice.setText(i18n.t(AppTab.DEVICE.titleKey));
        navClipboard.setContentDescription(i18n.t(AppTab.CLIPBOARD.titleKey));
        navFiles.setContentDescription(i18n.t(AppTab.FILES.titleKey));
        navDevice.setContentDescription(i18n.t(AppTab.DEVICE.titleKey));
        // FilesPlaceholderState.PENDING_INVITE_COUNT is 0 in Phase 07: no badge, no fake count.
        if (FilesPlaceholderState.showsBadge()) {
            navFilesBadge.setText(String.valueOf(FilesPlaceholderState.pendingInviteCount()));
            navFilesBadge.setVisibility(View.VISIBLE);
        } else {
            navFilesBadge.setVisibility(View.GONE);
        }
    }

    private void wireNavigation() {
        btnShellSettings.setOnClickListener(v -> openSettings());
        navClipboard.setOnClickListener(v -> selectTab(AppTab.CLIPBOARD));
        navFiles.setOnClickListener(v -> selectTab(AppTab.FILES));
        navDevice.setOnClickListener(v -> selectTab(AppTab.DEVICE));
    }

    @Override
    public void selectTab(AppTab tab) {
        navigation.select(tab == null ? AppTab.CLIPBOARD : tab);
        if (clipboardFragment == null || deviceFragment == null || filesFragment == null) {
            return;
        }
        FragmentTransaction tx = getSupportFragmentManager().beginTransaction();
        AppTab current = navigation.currentTab();
        if (current == AppTab.CLIPBOARD) {
            tx.hide(deviceFragment).hide(filesFragment).show(clipboardFragment);
        } else if (current == AppTab.FILES) {
            tx.hide(clipboardFragment).hide(deviceFragment).show(filesFragment);
        } else {
            tx.hide(clipboardFragment).hide(filesFragment).show(deviceFragment);
        }
        tx.commitNowAllowingStateLoss();
        updateNavUi();
    }

    private void updateNavUi() {
        AppTab current = navigation.currentTab();
        styleNavItem(navClipboard, ivNavClipboard, tvNavClipboard, current == AppTab.CLIPBOARD);
        styleNavItem(navFiles, ivNavFiles, tvNavFiles, current == AppTab.FILES);
        styleNavItem(navDevice, ivNavDevice, tvNavDevice, current == AppTab.DEVICE);
        if (FilesPlaceholderState.showsBadge()) {
            navFilesBadge.setText(String.valueOf(FilesPlaceholderState.pendingInviteCount()));
            navFilesBadge.setVisibility(View.VISIBLE);
        } else {
            navFilesBadge.setVisibility(View.GONE);
        }
    }

    private void styleNavItem(LinearLayout item, ImageView icon, TextView label, boolean active) {
        int color = ContextCompat.getColor(this, active ? R.color.vermilion_ink : R.color.muted);
        item.setBackgroundResource(active ? R.drawable.bg_nav_active : 0);
        icon.setColorFilter(color);
        label.setTextColor(color);
        item.setSelected(active);
    }

    private void applyShellInsets() {
        Window window = getWindow();
        WindowCompat.setDecorFitsSystemWindows(window, false);
        WindowInsetsControllerCompat controller = WindowCompat.getInsetsController(window, window.getDecorView());
        if (controller != null) {
            controller.setAppearanceLightStatusBars(true);
            controller.setAppearanceLightNavigationBars(true);
        }
        final int topL = topBar.getPaddingLeft();
        final int topT = topBar.getPaddingTop();
        final int topR = topBar.getPaddingRight();
        final int topB = topBar.getPaddingBottom();
        final int navL = bottomNav.getPaddingLeft();
        final int navT = bottomNav.getPaddingTop();
        final int navR = bottomNav.getPaddingRight();
        final int navB = bottomNav.getPaddingBottom();
        ViewCompat.setOnApplyWindowInsetsListener(root, (view, insets) -> {
            Insets sys = insets.getInsets(WindowInsetsCompat.Type.systemBars()
                    | WindowInsetsCompat.Type.displayCutout());
            Insets ime = insets.getInsets(WindowInsetsCompat.Type.ime());
            // Top bar paints the paper background behind the status bar, so only its content is padded.
            topBar.setPadding(topL + sys.left, topT + sys.top, topR + sys.right, topB);
            // Bottom navigation keeps its card background all the way to the screen edge; its
            // contents sit above the gesture bar / 3-button nav bar and above the keyboard.
            bottomNav.setPadding(navL + sys.left, navT, navR + sys.right, navB + Math.max(sys.bottom, ime.bottom));
            return insets;
        });
        ViewCompat.requestApplyInsets(root);
    }

    private void updateConnectionUi() {
        ForegroundSession.State state = session == null ? ForegroundSession.State.CONNECTING : session.state();
        String server = session == null ? prefs.getServerName() : session.getServerName();
        int bg;
        int fg;
        int dot;
        String text;
        if (state == ForegroundSession.State.CONNECTED) {
            bg = R.color.teal_soft;
            fg = R.color.teal_deep;
            dot = R.color.teal;
            text = server == null || server.isEmpty()
                    ? i18n.t("android.main.connected")
                    : i18n.t("android.shell.connected_pill", "name", server);
        } else if (state == ForegroundSession.State.CONNECTING) {
            bg = R.color.warning_soft;
            fg = R.color.warning_ink;
            dot = R.color.warning;
            text = i18n.t("android.shell.connecting_pill");
        } else {
            bg = R.color.warning_soft;
            fg = R.color.warning_ink;
            dot = R.color.warning;
            text = i18n.t("android.main.disconnected");
        }
        connectionPill.setBackgroundTintList(ColorStateList.valueOf(ContextCompat.getColor(this, bg)));
        pillDot.setBackgroundTintList(ColorStateList.valueOf(ContextCompat.getColor(this, dot)));
        tvConnectionPill.setTextColor(ContextCompat.getColor(this, fg));
        tvConnectionPill.setText(text);
    }

    // ------------------------------------------------------------------ session listener

    @Override
    public void onSessionState(ForegroundSession.State state) {
        updateConnectionUi();
    }

    @Override
    public void onServerName(String serverName) {
        updateConnectionUi();
    }

    @Override
    public void onUnauthorized() {
        if (!shellReady || unauthorizedHandled || isFinishing() || isDestroyed()) {
            return;
        }
        unauthorizedHandled = true;
        LogStore.appWarn("shell: pairing invalid (401); navigation back to pairing");
        Ui.toast(getApplicationContext(), i18n.t("android.main.unauthorized"));
        goToPairingCleared();
    }

    @Override
    public void onProtocolMismatch() {
        if (!shellReady || isFinishing() || isDestroyed() || protocolDialogShown) {
            return;
        }
        protocolDialogShown = true;
        LogStore.appError("shell: protocol mismatch with the computer; showing upgrade hint");
        updateConnectionUi();
        new MaterialAlertDialogBuilder(this)
                .setTitle(i18n.t("app.name"))
                .setMessage(i18n.t("error.protocol"))
                .setPositiveButton(i18n.t("common.ok"), (dialog, which) -> protocolDialogShown = false)
                .setOnCancelListener(dialog -> protocolDialogShown = false)
                .show();
    }

    // ------------------------------------------------------------------ ShellHost

    @Override
    public void openSettings() {
        startActivity(new Intent(this, SettingsActivity.class));
    }

    @Override
    public void openLogs() {
        startActivity(new Intent(this, LogsActivity.class));
    }

    @Override
    public void openLanguagePicker() {
        showLanguageDialog();
    }

    @Override
    public void requestPairing(boolean autoScan, boolean focusManual) {
        if (prefs.isPaired()) {
            new MaterialAlertDialogBuilder(this)
                    .setTitle(i18n.t("android.shell.repoint_title"))
                    .setMessage(i18n.t("android.shell.repoint_body"))
                    .setNegativeButton(i18n.t("common.cancel"), null)
                    .setPositiveButton(i18n.t("android.shell.repoint_yes"),
                            (dialog, which) -> beginPairing(autoScan, focusManual))
                    .show();
        } else {
            beginPairing(autoScan, focusManual);
        }
    }

    private void beginPairing(boolean autoScan, boolean focusManual) {
        String oldAddress = prefs.addressText();
        LogStore.appInfo("shell: pairing requested (autoScan=" + autoScan + ", manual=" + focusManual + ")");
        if (session != null) {
            session.disconnectAndForget();
        }
        Intent intent = new Intent(this, PairActivity.class);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
        intent.putExtra(PairActivity.EXTRA_AUTO_SCAN, autoScan);
        intent.putExtra(PairActivity.EXTRA_FOCUS_MANUAL, focusManual);
        if (!oldAddress.isEmpty()) {
            intent.putExtra(PairActivity.EXTRA_PREFILL_ADDRESS, oldAddress);
        }
        startActivity(intent);
        finish();
    }

    @Override
    public void disconnectAndSwitch() {
        LogStore.appInfo("shell: disconnect requested from device page");
        if (session != null) {
            session.disconnectAndForget();
        }
        goToPairingCleared();
    }

    // ------------------------------------------------------------------ unpaired share stash (legacy path)

    /**
     * Share arrived while not paired: stash text or raw image bytes, then open pairing. After a
     * successful pairing the clipboard page auto-sends the pending share (same as Phase 06).
     * Sensitive content (EXTRA_IS_SENSITIVE) is never stashed.
     */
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
                        // Explicitly a NEW, still-unbound first share (Phase 07-R1-2). Only this
                        // marker allows binding at pairing time; legacy records stay unknown.
                        prefs.writePendingShare(PendingShare.firstShareText(payload.text));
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
                    prefs.writePendingShare(PendingShare.firstShareImage(file.getAbsolutePath()));
                    LogStore.appInfo("pending share stashed: kind=image sourceBytes=" + raw.length);
                } else if (payload.kind == ClipboardReader.Kind.SENSITIVE) {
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
}
