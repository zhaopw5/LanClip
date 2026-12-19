package com.lanclip.app;

import android.content.Context;
import android.os.Bundle;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.fragment.app.Fragment;

/**
 * A8: file transfer is not available in Phase 07. A closed placeholder with no file picking,
 * sending, receiving, progress, accept/reject or success actions, and no badge. Clipboard
 * behaviour is unaffected; the bottom navigation is owned by the shell.
 */
public class FilesFragment extends Fragment implements ForegroundSession.Listener {

    private Prefs prefs;
    private I18n i18n;
    private ForegroundSession session;

    private TextView tvFilesKicker;
    private TextView tvFilesTitle;
    private TextView tvFilesBody;
    private TextView tvFilesChipClipboard;
    private TextView tvFilesChipNoPair;
    private TextView tvCapClipboardLabel;
    private TextView tvCapClipboardValue;
    private TextView tvCapTransferLabel;
    private TextView tvCapTransferValue;
    private TextView tvCapComputerLabel;
    private TextView tvCapComputerValue;
    private TextView tvFilesFootnote;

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
        return inflater.inflate(R.layout.fragment_files, container, false);
    }

    @Override
    public void onViewCreated(@NonNull View view, @Nullable Bundle savedInstanceState) {
        super.onViewCreated(view, savedInstanceState);
        tvFilesKicker = view.findViewById(R.id.tvFilesKicker);
        tvFilesTitle = view.findViewById(R.id.tvFilesTitle);
        tvFilesBody = view.findViewById(R.id.tvFilesBody);
        tvFilesChipClipboard = view.findViewById(R.id.tvFilesChipClipboard);
        tvFilesChipNoPair = view.findViewById(R.id.tvFilesChipNoPair);
        tvCapClipboardLabel = view.findViewById(R.id.tvCapClipboardLabel);
        tvCapClipboardValue = view.findViewById(R.id.tvCapClipboardValue);
        tvCapTransferLabel = view.findViewById(R.id.tvCapTransferLabel);
        tvCapTransferValue = view.findViewById(R.id.tvCapTransferValue);
        tvCapComputerLabel = view.findViewById(R.id.tvCapComputerLabel);
        tvCapComputerValue = view.findViewById(R.id.tvCapComputerValue);
        tvFilesFootnote = view.findViewById(R.id.tvFilesFootnote);
        applyTexts();
        updateComputer();
    }

    @Override
    public void onStart() {
        super.onStart();
        session.addListener(this);
        updateComputer();
    }

    @Override
    public void onStop() {
        session.removeListener(this);
        super.onStop();
    }

    @Override
    public void onSessionState(ForegroundSession.State state) {
        updateComputer();
    }

    @Override
    public void onServerName(String serverName) {
        updateComputer();
    }

    private void applyTexts() {
        tvFilesKicker.setText(i18n.t("android.shell.files_kicker"));
        tvFilesTitle.setText(i18n.t("android.shell.files_title"));
        tvFilesBody.setText(i18n.t("android.shell.files_body"));
        tvFilesChipClipboard.setText(i18n.t("android.shell.files_chip_clipboard"));
        tvFilesChipNoPair.setText(i18n.t("android.shell.files_chip_no_pair"));
        tvCapClipboardLabel.setText(i18n.t("android.shell.files_cap_clipboard"));
        tvCapClipboardValue.setText(i18n.t("android.shell.files_cap_enabled"));
        tvCapTransferLabel.setText(i18n.t("android.shell.files_cap_transfer"));
        // Phase 07: FilesPlaceholderState.TRANSFER_ENABLED is false, so this is always "— 未启用".
        tvCapTransferValue.setText(FilesPlaceholderState.transferEnabled()
                ? i18n.t("android.shell.files_cap_enabled")
                : "— " + i18n.t("android.shell.files_cap_disabled"));
        tvCapComputerLabel.setText(i18n.t("android.shell.files_cap_current_pc"));
        tvFilesFootnote.setText(i18n.t("android.shell.files_footnote"));
    }

    private void updateComputer() {
        if (getView() == null || session == null) {
            return;
        }
        String server = session.getServerName();
        String name;
        if (!session.isPaired()) {
            name = i18n.t("android.shell.no_computer_paired");
        } else if (server == null || server.isEmpty()) {
            name = prefs.addressText().isEmpty() ? i18n.t("common.unknown") : prefs.addressText();
        } else {
            name = server;
        }
        tvCapComputerValue.setText(name + " · " + i18n.t("android.shell.files_cap_clipboard_only"));
    }
}
