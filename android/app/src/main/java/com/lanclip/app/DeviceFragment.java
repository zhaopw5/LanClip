package com.lanclip.app;

import android.content.Context;
import android.content.res.ColorStateList;
import android.os.Bundle;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.core.content.ContextCompat;
import androidx.fragment.app.Fragment;

import com.google.android.material.button.MaterialButton;
import com.google.android.material.dialog.MaterialAlertDialogBuilder;

/**
 * Device & settings tab. Shows the single paired computer with its real connection state,
 * reconnect / disconnect / re-pair entries, and the existing settings, language and log flows.
 * When unpaired it offers real scan / manual pairing entries (no fake device list).
 */
public class DeviceFragment extends Fragment implements ForegroundSession.Listener {

    private Prefs prefs;
    private I18n i18n;
    private ForegroundSession session;
    private ShellHost host;

    private TextView tvDeviceTitle;
    private TextView tvDeviceSubtitle;
    private TextView tvDeviceComputerName;
    private TextView tvDeviceAddress;
    private LinearLayout deviceStatePill;
    private View dotDeviceState;
    private TextView tvDeviceState;
    private TextView tvDeviceHint;
    private LinearLayout devicePairedActions;
    private LinearLayout deviceUnpairedActions;
    private MaterialButton btnDeviceReconnect;
    private MaterialButton btnDeviceDisconnect;
    private MaterialButton btnDeviceScan;
    private MaterialButton btnDeviceManual;
    private TextView tvDeviceSection;
    private View rowLanguage;
    private View rowLogs;
    private View rowSettings;
    private View rowPhoneName;
    private TextView tvRowLanguageLabel;
    private TextView tvRowLogsLabel;
    private TextView tvRowSettingsLabel;
    private TextView tvRowPhoneNameLabel;
    private TextView tvLanguageValue;
    private TextView tvPhoneNameValue;
    private TextView tvDeviceAbout;
    private TextView tvDeviceVersion;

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
    }

    @Nullable
    @Override
    public View onCreateView(@NonNull LayoutInflater inflater, @Nullable ViewGroup container,
                             @Nullable Bundle savedInstanceState) {
        return inflater.inflate(R.layout.fragment_device, container, false);
    }

    @Override
    public void onViewCreated(@NonNull View view, @Nullable Bundle savedInstanceState) {
        super.onViewCreated(view, savedInstanceState);
        bindViews(view);
        applyTexts();
        wireActions();
        updateUi();
    }

    @Override
    public void onStart() {
        super.onStart();
        session.addListener(this);
        updateUi();
    }

    @Override
    public void onStop() {
        session.removeListener(this);
        super.onStop();
    }

    @Override
    public void onResume() {
        super.onResume();
        // Device name can be edited in SettingsActivity; refresh the row when coming back.
        if (getView() != null) {
            updateUi();
        }
    }

    private void bindViews(View view) {
        tvDeviceTitle = view.findViewById(R.id.tvDeviceTitle);
        tvDeviceSubtitle = view.findViewById(R.id.tvDeviceSubtitle);
        tvDeviceComputerName = view.findViewById(R.id.tvDeviceComputerName);
        tvDeviceAddress = view.findViewById(R.id.tvDeviceAddress);
        deviceStatePill = view.findViewById(R.id.deviceStatePill);
        dotDeviceState = view.findViewById(R.id.dotDeviceState);
        tvDeviceState = view.findViewById(R.id.tvDeviceState);
        tvDeviceHint = view.findViewById(R.id.tvDeviceHint);
        devicePairedActions = view.findViewById(R.id.devicePairedActions);
        deviceUnpairedActions = view.findViewById(R.id.deviceUnpairedActions);
        btnDeviceReconnect = view.findViewById(R.id.btnDeviceReconnect);
        btnDeviceDisconnect = view.findViewById(R.id.btnDeviceDisconnect);
        btnDeviceScan = view.findViewById(R.id.btnDeviceScan);
        btnDeviceManual = view.findViewById(R.id.btnDeviceManual);
        tvDeviceSection = view.findViewById(R.id.tvDeviceSection);
        rowLanguage = view.findViewById(R.id.rowLanguage);
        rowLogs = view.findViewById(R.id.rowLogs);
        rowSettings = view.findViewById(R.id.rowSettings);
        rowPhoneName = view.findViewById(R.id.rowPhoneName);
        tvRowLanguageLabel = view.findViewById(R.id.tvRowLanguageLabel);
        tvRowLogsLabel = view.findViewById(R.id.tvRowLogsLabel);
        tvRowSettingsLabel = view.findViewById(R.id.tvRowSettingsLabel);
        tvRowPhoneNameLabel = view.findViewById(R.id.tvRowPhoneNameLabel);
        tvLanguageValue = view.findViewById(R.id.tvLanguageValue);
        tvPhoneNameValue = view.findViewById(R.id.tvPhoneNameValue);
        tvDeviceAbout = view.findViewById(R.id.tvDeviceAbout);
        tvDeviceVersion = view.findViewById(R.id.tvDeviceVersion);
    }

    private void applyTexts() {
        tvDeviceTitle.setText(i18n.t("android.shell.device_title"));
        tvDeviceSubtitle.setText(i18n.t("android.shell.device_subtitle"));
        tvDeviceHint.setText(i18n.t("android.shell.device_hint"));
        btnDeviceReconnect.setText(i18n.t("android.shell.reconnect"));
        btnDeviceDisconnect.setText(i18n.t("android.settings.disconnect"));
        btnDeviceScan.setText(i18n.t("android.shell.scan_connect"));
        btnDeviceManual.setText(i18n.t("android.shell.manual_connect"));
        tvDeviceSection.setText(i18n.t("android.shell.device_section"));
        tvRowLanguageLabel.setText(i18n.t("android.settings.language"));
        tvRowLogsLabel.setText(i18n.t("android.settings.logs"));
        tvRowSettingsLabel.setText(i18n.t("android.settings.title"));
        tvRowPhoneNameLabel.setText(i18n.t("android.shell.device_phone_name"));
        tvLanguageValue.setText(i18n.currentLanguageName());
        tvPhoneNameValue.setText(prefs.getDeviceName());
        tvDeviceAbout.setText(i18n.t("android.settings.about_body"));
        tvDeviceVersion.setText(i18n.t("android.settings.version",
                "version", BuildConfig.VERSION_NAME, "protocol", String.valueOf(ApiClient.PROTOCOL)));
    }

    private void wireActions() {
        rowLanguage.setOnClickListener(v -> {
            if (host != null) {
                host.openLanguagePicker();
            }
        });
        rowLogs.setOnClickListener(v -> {
            if (host != null) {
                host.openLogs();
            }
        });
        rowSettings.setOnClickListener(v -> {
            if (host != null) {
                host.openSettings();
            }
        });
        rowPhoneName.setOnClickListener(v -> {
            if (host != null) {
                host.openSettings();
            }
        });
        btnDeviceReconnect.setOnClickListener(v -> {
            LogStore.appInfo("device page: reconnect requested");
            session.reconnect("device page");
        });
        btnDeviceDisconnect.setOnClickListener(v -> confirmDisconnect());
        btnDeviceScan.setOnClickListener(v -> {
            if (host != null) {
                host.requestPairing(true, false);
            }
        });
        btnDeviceManual.setOnClickListener(v -> {
            if (host != null) {
                host.requestPairing(false, true);
            }
        });
    }

    private void confirmDisconnect() {
        new MaterialAlertDialogBuilder(requireContext())
                .setTitle(i18n.t("android.settings.disconnect_confirm_title"))
                .setMessage(i18n.t("android.settings.disconnect_confirm_body"))
                .setNegativeButton(i18n.t("common.cancel"), null)
                .setPositiveButton(i18n.t("android.settings.disconnect_yes"), (dialog, which) -> {
                    if (host != null) {
                        host.disconnectAndSwitch();
                    }
                })
                .show();
    }

    @Override
    public void onSessionState(ForegroundSession.State state) {
        updateUi();
    }

    @Override
    public void onServerName(String serverName) {
        updateUi();
    }

    private void updateUi() {
        if (getView() == null || session == null) {
            return;
        }
        boolean paired = session.isPaired();
        ForegroundSession.State state = session.state();
        String server = session.getServerName();
        String address = prefs.addressText();

        if (paired) {
            String name = server.isEmpty() ? (address.isEmpty() ? i18n.t("common.unknown") : address) : server;
            tvDeviceComputerName.setText(name);
            tvDeviceAddress.setText(address);
            tvDeviceAddress.setVisibility(address.isEmpty() ? View.GONE : View.VISIBLE);
            tvDeviceHint.setVisibility(View.VISIBLE);
            devicePairedActions.setVisibility(View.VISIBLE);
            deviceUnpairedActions.setVisibility(View.GONE);
        } else {
            tvDeviceComputerName.setText(i18n.t("android.shell.no_computer_paired"));
            tvDeviceAddress.setVisibility(View.GONE);
            tvDeviceHint.setVisibility(View.GONE);
            devicePairedActions.setVisibility(View.GONE);
            deviceUnpairedActions.setVisibility(View.VISIBLE);
        }

        int bg;
        int fg;
        int dot;
        String stateText;
        if (!paired || state == ForegroundSession.State.OFFLINE) {
            bg = R.color.warning_soft;
            fg = R.color.warning_ink;
            dot = R.color.warning;
            stateText = i18n.t("android.main.disconnected");
        } else if (state == ForegroundSession.State.CONNECTING) {
            bg = R.color.warning_soft;
            fg = R.color.warning_ink;
            dot = R.color.warning;
            stateText = i18n.t("android.shell.connecting_pill");
        } else {
            bg = R.color.teal_soft;
            fg = R.color.teal_deep;
            dot = R.color.teal;
            stateText = i18n.t("android.main.connected");
        }
        deviceStatePill.setBackgroundTintList(ColorStateList.valueOf(ContextCompat.getColor(requireContext(), bg)));
        dotDeviceState.setBackgroundTintList(ColorStateList.valueOf(ContextCompat.getColor(requireContext(), dot)));
        tvDeviceState.setTextColor(ContextCompat.getColor(requireContext(), fg));
        tvDeviceState.setText(stateText);

        tvLanguageValue.setText(i18n.currentLanguageName());
        tvPhoneNameValue.setText(prefs.getDeviceName());
    }
}
