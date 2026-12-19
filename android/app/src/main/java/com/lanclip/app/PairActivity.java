package com.lanclip.app;

import android.Manifest;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.text.Editable;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.TextView;

import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.content.ContextCompat;

import com.google.android.material.button.MaterialButton;
import com.google.android.material.textfield.TextInputLayout;
import com.journeyapps.barcodescanner.ScanContract;
import com.journeyapps.barcodescanner.ScanIntentResult;
import com.journeyapps.barcodescanner.ScanOptions;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Pairing screen: scan the desktop QR (lanclip://pair?...) or type address + 6-digit code.
 * All visible text is looked up through I18n at runtime.
 */
public class PairActivity extends BaseActivity {

    /** Shell → pairing extras: open the scanner immediately / focus the manual address field. */
    public static final String EXTRA_AUTO_SCAN = "com.lanclip.app.extra.AUTO_SCAN";
    public static final String EXTRA_FOCUS_MANUAL = "com.lanclip.app.extra.FOCUS_MANUAL";
    /** Pre-fill the previously paired address when re-pairing from the shell (never the code). */
    public static final String EXTRA_PREFILL_ADDRESS = "com.lanclip.app.extra.PREFILL_ADDRESS";

    private View root;
    private TextView tvBrand;
    private TextView tvTagline;
    private TextView tvKicker;
    private TextView tvTitle;
    private TextView tvSubtitle;
    private TextView tvSecureNote;
    private TextView tvManualLabel;
    private TextView tvError;
    private TextView btnLanguage;
    private TextInputLayout tilAddress;
    private TextInputLayout tilCode;
    private EditText etAddress;
    private EditText etCode;
    private MaterialButton btnScan;
    private MaterialButton btnConnect;

    private ExecutorService executor;
    private boolean connecting;
    private boolean autoScanPending;
    private boolean focusManualPending;

    private ActivityResultLauncher<ScanOptions> scanLauncher;
    private ActivityResultLauncher<String> cameraPermissionLauncher;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (prefs.isPaired()) {
            startActivity(new Intent(this, MainActivity.class));
            finish();
            return;
        }
        setContentView(R.layout.activity_pair);
        root = findViewById(R.id.root);
        applyInsets(root);
        bindViews();
        applyTexts();
        wireActions();
        scanLauncher = registerForActivityResult(new ScanContract(), this::onScanResult);
        cameraPermissionLauncher = registerForActivityResult(
                new ActivityResultContracts.RequestPermission(), granted -> {
                    if (granted) {
                        launchScanner();
                    } else {
                        LogStore.appWarn("camera permission denied; QR scanning unavailable");
                        showError(i18n.t("android.pair.scan_unavailable"));
                    }
                });
        executor = Executors.newSingleThreadExecutor();

        Intent launch = getIntent();
        if (launch != null) {
            autoScanPending = launch.getBooleanExtra(EXTRA_AUTO_SCAN, false);
            focusManualPending = launch.getBooleanExtra(EXTRA_FOCUS_MANUAL, false);
            String prefill = launch.getStringExtra(EXTRA_PREFILL_ADDRESS);
            if (savedInstanceState == null && prefill != null && !prefill.trim().isEmpty()
                    && (etAddress.getText() == null || etAddress.getText().length() == 0)) {
                etAddress.setText(prefill.trim());
            }
        }
    }

    @Override
    protected void onStart() {
        super.onStart();
        ensureLanguageCurrent();
    }

    @Override
    protected void onResume() {
        super.onResume();
        // One-shot intents from the shell's A2/A1 "scan" / "manual" entries. Cleared before the
        // action so returning from the scanner or a permission dialog never re-triggers them.
        if (autoScanPending) {
            autoScanPending = false;
            focusManualPending = false;
            if (!connecting) {
                btnScan.post(this::onScanClicked);
            }
        } else if (focusManualPending) {
            focusManualPending = false;
            etAddress.requestFocus();
            etAddress.post(() -> {
                try {
                    InputMethodManager imm = (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
                    if (imm != null) {
                        imm.showSoftInput(etAddress, InputMethodManager.SHOW_IMPLICIT);
                    }
                } catch (RuntimeException ignored) {
                    // keyboard is best-effort
                }
            });
        }
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        if (executor != null) {
            executor.shutdownNow();
        }
    }

    private void bindViews() {
        tvBrand = findViewById(R.id.tvBrand);
        tvTagline = findViewById(R.id.tvTagline);
        tvKicker = findViewById(R.id.tvKicker);
        tvTitle = findViewById(R.id.tvTitle);
        tvSubtitle = findViewById(R.id.tvSubtitle);
        tvSecureNote = findViewById(R.id.tvSecureNote);
        tvManualLabel = findViewById(R.id.tvManualLabel);
        tvError = findViewById(R.id.tvError);
        btnLanguage = findViewById(R.id.btnLanguage);
        tilAddress = findViewById(R.id.tilAddress);
        tilCode = findViewById(R.id.tilCode);
        etAddress = findViewById(R.id.etAddress);
        etCode = findViewById(R.id.etCode);
        btnScan = findViewById(R.id.btnScan);
        btnConnect = findViewById(R.id.btnConnect);
    }

    private void applyTexts() {
        tvBrand.setText(i18n.t("app.name"));
        tvTagline.setText(i18n.t("android.tagline"));
        tvKicker.setText(i18n.t("android.pair.kicker"));
        tvTitle.setText(i18n.t("android.pair.title"));
        tvSubtitle.setText(i18n.t("android.pair.subtitle"));
        tvSecureNote.setText(i18n.t("android.pair.secure_note"));
        tvManualLabel.setText(i18n.t("android.pair.manual_title"));
        btnScan.setText(i18n.t("android.pair.scan"));
        btnConnect.setText(i18n.t("android.pair.connect"));
        btnLanguage.setText(i18n.currentLanguageName());
        btnLanguage.setContentDescription(i18n.t("android.cd.language"));
        tilAddress.setHint(i18n.t("android.pair.address"));
        tilCode.setHint(i18n.t("android.pair.code"));
        tilAddress.setHelperText(i18n.t("android.pair.address_hint"));
        tilCode.setHelperText(i18n.t("android.pair.code_hint"));
    }

    private void wireActions() {
        btnConnect.setOnClickListener(v -> attemptConnect());
        btnScan.setOnClickListener(v -> onScanClicked());
        btnLanguage.setOnClickListener(v -> showLanguageDialog());
        etCode.setOnEditorActionListener((v, actionId, event) -> {
            if (actionId == EditorInfo.IME_ACTION_DONE) {
                attemptConnect();
                return true;
            }
            return false;
        });
        etAddress.setOnEditorActionListener((v, actionId, event) -> {
            if (actionId == EditorInfo.IME_ACTION_NEXT) {
                etCode.requestFocus();
                return true;
            }
            return false;
        });
        // Clear a stale error as soon as the user edits an input.
        etAddress.addTextChangedListener(new SimpleWatcher() {
            @Override
            public void afterTextChanged(Editable s) {
                if (tvError.getVisibility() == View.VISIBLE) {
                    hideError();
                }
            }
        });
        etCode.addTextChangedListener(new SimpleWatcher() {
            @Override
            public void afterTextChanged(Editable s) {
                if (tvError.getVisibility() == View.VISIBLE) {
                    hideError();
                }
            }
        });
    }

    private void onScanClicked() {
        if (connecting) {
            return;
        }
        if (!getPackageManager().hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)) {
            LogStore.appWarn("no camera feature; falling back to manual pairing");
            showError(i18n.t("android.pair.scan_unavailable"));
            return;
        }
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
                == PackageManager.PERMISSION_GRANTED) {
            launchScanner();
        } else {
            try {
                cameraPermissionLauncher.launch(Manifest.permission.CAMERA);
            } catch (RuntimeException e) {
                LogStore.appError("could not request camera permission", e);
                showError(i18n.t("android.pair.scan_unavailable"));
            }
        }
    }

    private void launchScanner() {
        try {
            ScanOptions options = new ScanOptions();
            options.setDesiredBarcodeFormats(ScanOptions.QR_CODE);
            options.setPrompt(i18n.t("android.pair.scan_hint"));
            options.setBeepEnabled(false);
            options.setOrientationLocked(true);
            options.setBarcodeImageEnabled(false);
            options.setCaptureActivity(PortraitCaptureActivity.class);
            scanLauncher.launch(options);
        } catch (RuntimeException e) {
            LogStore.appError("could not launch QR scanner", e);
            showError(i18n.t("android.pair.scan_unavailable"));
        }
    }

    private void onScanResult(ScanIntentResult result) {
        String contents = result == null ? null : result.getContents();
        if (contents == null) {
            return;
        }
        try {
            PairLink link = PairLink.parse(contents);
            etAddress.setText(link.toAddress().hostPort());
            etCode.setText(link.code);
            hideError();
            LogStore.appInfo("pair QR scanned: host=" + link.host + " port=" + link.port);
            attemptConnect();
        } catch (PairLink.InvalidPairLinkException e) {
            LogStore.appWarn("scanned QR is not a valid pairing link: " + e.getMessage());
            showError(i18n.t("android.pair.qr_invalid"));
        }
    }

    private void attemptConnect() {
        if (connecting) {
            return;
        }
        String addressText = etAddress.getText() == null ? "" : etAddress.getText().toString().trim();
        String code = etCode.getText() == null ? "" : etCode.getText().toString().trim();
        ServerAddress address;
        try {
            address = ServerAddress.parseManual(addressText);
        } catch (IllegalArgumentException e) {
            showError(i18n.t("android.pair.invalid_input"));
            etAddress.requestFocus();
            return;
        }
        if (!code.matches("\\d{6}")) {
            showError(i18n.t("android.pair.invalid_input"));
            etCode.requestFocus();
            return;
        }
        hideError();
        hideKeyboard();
        setConnecting(true);
        final String pairCode = code;
        final ServerAddress target = address;
        // No code, token or body content is written to the logs.
        LogStore.appInfo("pair attempt: address=" + target.hostPort());
        executor.execute(() -> {
            try {
                ApiClient client = new ApiClient(target.host, target.port, "");
                ApiClient.PairResult result = client.pair(pairCode, prefs.getDeviceName());
                LogStore.appInfo("pair succeeded: address=" + target.hostPort() + " server=" + result.serverName
                        + " protocol=" + result.protocol);
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) {
                        return;
                    }
                    prefs.savePairing(result.token, result.deviceId, result.serverName, target.host, target.port);
                    // A NEW first-share pending (explicitly marked by this version) is bound to
                    // this first receiver right here. Legacy / old-bound pending is untouched.
                    prefs.bindFirstShareAfterPairing();
                    setConnecting(false);
                    startActivity(new Intent(PairActivity.this, MainActivity.class));
                    finish();
                });
            } catch (ApiException e) {
                LogStore.appWarn("pair failed: " + e.describeForLog() + " address=" + target.hostPort());
                final String message = pairErrorMessage(e);
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) {
                        return;
                    }
                    setConnecting(false);
                    showError(message);
                });
            } catch (RuntimeException e) {
                LogStore.appError("pair crashed", e);
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) {
                        return;
                    }
                    setConnecting(false);
                    showError(i18n.t("android.pair.network_error"));
                });
            }
        });
    }

    private String pairErrorMessage(ApiException e) {
        switch (e.kind) {
            case INVALID_CODE:
                return i18n.t("android.pair.invalid_code");
            case RATE_LIMITED:
                return i18n.t("android.pair.rate_limited");
            case FORBIDDEN_NETWORK:
                return i18n.t("android.pair.not_lan");
            case PROTOCOL:
                return i18n.t("android.pair.unsupported");
            case BAD_RESPONSE:
                return i18n.t("android.pair.bad_response");
            case NETWORK:
            case TIMEOUT:
                return i18n.t("android.pair.network_error");
            case TOO_LARGE:
                return i18n.t("error.too_large");
            case BAD_REQUEST:
                return i18n.t("android.pair.invalid_input");
            case SERVER:
                return i18n.t("error.server");
            case UNAUTHORIZED:
                return i18n.t("error.unauthorized");
            default:
                return i18n.t("android.pair.network_error");
        }
    }

    private void setConnecting(boolean busy) {
        connecting = busy;
        btnConnect.setEnabled(!busy);
        btnScan.setEnabled(!busy);
        etAddress.setEnabled(!busy);
        etCode.setEnabled(!busy);
        btnLanguage.setEnabled(!busy);
        btnLanguage.setAlpha(busy ? 0.5f : 1f);
        btnConnect.setText(busy ? i18n.t("android.pair.connecting") : i18n.t("android.pair.connect"));
        btnConnect.setIconResource(busy ? 0 : R.drawable.ic_link);
    }

    private void showError(String message) {
        tvError.setText(message);
        tvError.setVisibility(View.VISIBLE);
    }

    private void hideError() {
        tvError.setVisibility(View.GONE);
    }

    private void hideKeyboard() {
        try {
            InputMethodManager imm = (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
            View focus = getCurrentFocus();
            if (imm != null && focus != null) {
                imm.hideSoftInputFromWindow(focus.getWindowToken(), 0);
            }
            if (focus != null) {
                focus.clearFocus();
            }
        } catch (RuntimeException ignored) {
            // keyboard is best-effort
        }
    }

    /** Local adapter so the two watchers stay tiny; kept inside the Activity for clarity. */
    private abstract static class SimpleWatcher implements android.text.TextWatcher {
        @Override
        public void beforeTextChanged(CharSequence s, int start, int count, int after) {
        }

        @Override
        public void onTextChanged(CharSequence s, int start, int before, int count) {
        }
    }
}
