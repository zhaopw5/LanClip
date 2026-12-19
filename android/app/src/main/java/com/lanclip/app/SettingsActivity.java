package com.lanclip.app;

import android.content.Intent;
import android.os.Bundle;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.ImageButton;
import android.widget.TextView;

import androidx.core.content.ContextCompat;

import com.google.android.material.button.MaterialButton;
import com.google.android.material.dialog.MaterialAlertDialogBuilder;
import com.google.android.material.textfield.TextInputLayout;

/**
 * Connection & settings: current server, local device name, language picker, log viewer,
 * privacy explanation and disconnect/re-pair.
 */
public class SettingsActivity extends BaseActivity {

    private View root;
    private ImageButton btnBack;
    private TextView tvTitle;
    private TextView btnLanguageChip;
    private TextView tvConnectedSection;
    private TextView tvServerLabel;
    private TextView tvServerName;
    private TextView tvAddressLabel;
    private TextView tvAddress;
    private TextInputLayout tilDeviceName;
    private EditText etDeviceName;
    private TextView tvDeviceNameHint;
    private MaterialButton btnSaveName;
    private TextView tvNameFeedback;
    private TextView tvLanguageLabel;
    private TextView tvLanguageHint;
    private MaterialButton btnChooseLanguage;
    private TextView tvLogsTitle;
    private TextView tvLogsHint;
    private MaterialButton btnOpenLogs;
    private TextView tvAboutTitle;
    private TextView tvAboutBody;
    private TextView tvAboutSecurity;
    private MaterialButton btnDisconnect;
    private TextView tvVersion;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_settings);
        root = findViewById(R.id.root);
        applyInsets(root);
        bindViews();
        applyTexts();
        wireActions();
    }

    @Override
    protected void onStart() {
        super.onStart();
        ensureLanguageCurrent();
    }

    private void bindViews() {
        btnBack = findViewById(R.id.btnBack);
        tvTitle = findViewById(R.id.tvTitle);
        btnLanguageChip = findViewById(R.id.btnLanguage);
        tvConnectedSection = findViewById(R.id.tvConnectedSection);
        tvServerLabel = findViewById(R.id.tvServerLabel);
        tvServerName = findViewById(R.id.tvServerName);
        tvAddressLabel = findViewById(R.id.tvAddressLabel);
        tvAddress = findViewById(R.id.tvAddress);
        tilDeviceName = findViewById(R.id.tilDeviceName);
        etDeviceName = findViewById(R.id.etDeviceName);
        tvDeviceNameHint = findViewById(R.id.tvDeviceNameHint);
        btnSaveName = findViewById(R.id.btnSaveName);
        tvNameFeedback = findViewById(R.id.tvNameFeedback);
        tvLanguageLabel = findViewById(R.id.tvLanguageLabel);
        tvLanguageHint = findViewById(R.id.tvLanguageHint);
        btnChooseLanguage = findViewById(R.id.btnChooseLanguage);
        tvLogsTitle = findViewById(R.id.tvLogsTitle);
        tvLogsHint = findViewById(R.id.tvLogsHint);
        btnOpenLogs = findViewById(R.id.btnOpenLogs);
        tvAboutTitle = findViewById(R.id.tvAboutTitle);
        tvAboutBody = findViewById(R.id.tvAboutBody);
        tvAboutSecurity = findViewById(R.id.tvAboutSecurity);
        btnDisconnect = findViewById(R.id.btnDisconnect);
        tvVersion = findViewById(R.id.tvVersion);
    }

    private void applyTexts() {
        tvTitle.setText(i18n.t("android.settings.title"));
        btnBack.setContentDescription(i18n.t("android.cd.back"));
        btnLanguageChip.setText(i18n.currentLanguageName());
        btnLanguageChip.setContentDescription(i18n.t("android.cd.language"));
        tvConnectedSection.setText(i18n.t("android.settings.connected_section"));
        tvServerLabel.setText(i18n.t("android.settings.server"));
        String server = prefs.getServerName();
        tvServerName.setText(server == null || server.isEmpty() ? i18n.t("common.unknown") : server);
        tvAddressLabel.setText(i18n.t("android.settings.address"));
        tvAddress.setText(prefs.addressText());
        tilDeviceName.setHint(i18n.t("android.settings.device_name"));
        tvDeviceNameHint.setText(i18n.t("android.settings.device_name_hint"));
        etDeviceName.setText(prefs.getDeviceName());
        etDeviceName.setSelection(etDeviceName.getText() == null ? 0 : etDeviceName.getText().length());
        btnSaveName.setText(i18n.t("android.settings.save"));
        tvNameFeedback.setVisibility(View.GONE);
        tvLanguageLabel.setText(i18n.t("android.settings.language"));
        tvLanguageHint.setText(i18n.t("android.settings.language_hint"));
        btnChooseLanguage.setText(i18n.currentLanguageName());
        tvLogsTitle.setText(i18n.t("android.settings.logs"));
        tvLogsHint.setText(i18n.t("android.settings.logs_hint"));
        btnOpenLogs.setText(i18n.t("android.main.open_logs"));
        tvAboutTitle.setText(i18n.t("android.settings.about_title"));
        tvAboutBody.setText(i18n.t("android.settings.about_body"));
        tvAboutSecurity.setText(i18n.t("android.settings.about_security"));
        btnDisconnect.setText(i18n.t("android.settings.disconnect"));
        tvVersion.setText(i18n.t("android.settings.version", "version", BuildConfig.VERSION_NAME,
                "protocol", String.valueOf(ApiClient.PROTOCOL)));
    }

    private void wireActions() {
        btnBack.setOnClickListener(v -> finish());
        btnLanguageChip.setOnClickListener(v -> showLanguageDialog());
        btnChooseLanguage.setOnClickListener(v -> showLanguageDialog());
        btnSaveName.setOnClickListener(v -> saveDeviceName());
        btnOpenLogs.setOnClickListener(v -> startActivity(new Intent(this, LogsActivity.class)));
        btnDisconnect.setOnClickListener(v -> confirmDisconnect());
        etDeviceName.setOnEditorActionListener((v, actionId, event) -> {
            if (actionId == EditorInfo.IME_ACTION_DONE) {
                saveDeviceName();
                return true;
            }
            return false;
        });
    }

    private void saveDeviceName() {
        String name = etDeviceName.getText() == null ? "" : etDeviceName.getText().toString().trim();
        if (name.isEmpty() || name.length() > 48) {
            showNameFeedback(i18n.t("android.settings.invalid_name"), false);
            return;
        }
        if (!prefs.setDeviceName(name)) {
            showNameFeedback(i18n.t("android.settings.invalid_name"), false);
            return;
        }
        etDeviceName.setText(name);
        etDeviceName.setSelection(name.length());
        showNameFeedback(i18n.t("android.settings.saved"), true);
        LogStore.appInfo("device name saved; length=" + name.length());
        hideKeyboard();
    }

    private void showNameFeedback(String message, boolean success) {
        tvNameFeedback.setText(message);
        tvNameFeedback.setTextColor(ContextCompat.getColor(this,
                success ? R.color.brand_teal_dark : R.color.danger));
        tvNameFeedback.setVisibility(View.VISIBLE);
    }

    private void confirmDisconnect() {
        new MaterialAlertDialogBuilder(this)
                .setTitle(i18n.t("android.settings.disconnect_confirm_title"))
                .setMessage(i18n.t("android.settings.disconnect_confirm_body"))
                .setNegativeButton(i18n.t("common.cancel"), null)
                .setPositiveButton(i18n.t("android.settings.disconnect_yes"), (dialog, which) -> {
                    LogStore.appInfo("disconnect requested from settings");
                    // Route through the process session so pairing, in-memory history and the
                    // clipboard image cache are cleared together (legacy Settings entry kept).
                    ForegroundSession.get(SettingsActivity.this).disconnectAndForget();
                    goToPairingCleared();
                })
                .show();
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
            // best effort
        }
    }
}
