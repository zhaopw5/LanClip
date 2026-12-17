package com.lanclip.app;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.view.View;
import android.widget.ImageButton;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.core.content.FileProvider;

import com.google.android.material.button.MaterialButton;

import java.io.File;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Log viewer: shows log paths, the tail of app.log + net.log, copy paths and share an export
 * bundle via FileProvider.
 */
public class LogsActivity extends BaseActivity {

    private static final String FILE_PROVIDER_AUTHORITY = "com.lanclip.app.files";
    private static final int TAIL_LINES = 400;
    private static final int TAIL_BYTES = 256 * 1024;

    private ImageButton btnBack;
    private TextView tvTitle;
    private TextView tvPathLabel;
    private ImageButton btnCopyPaths;
    private TextView tvPaths;
    private TextView tvNote;
    private MaterialButton btnReload;
    private MaterialButton btnShare;
    private ScrollView scrollLogs;
    private TextView tvLogs;

    private ExecutorService io;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_logs);
        applyInsets(findViewById(R.id.root));
        btBind();
        applyTexts();
        wireActions();
        io = Executors.newSingleThreadExecutor();
        loadLogs();
    }

    @Override
    protected void onStart() {
        super.onStart();
        ensureLanguageCurrent();
    }

    @Override
    protected void onDestroy() {
        if (io != null) {
            io.shutdownNow();
        }
        super.onDestroy();
    }

    private void btBind() {
        btnBack = findViewById(R.id.btnBack);
        tvTitle = findViewById(R.id.tvTitle);
        tvPathLabel = findViewById(R.id.tvPathLabel);
        btnCopyPaths = findViewById(R.id.btnCopyPaths);
        tvPaths = findViewById(R.id.tvPaths);
        tvNote = findViewById(R.id.tvNote);
        btnReload = findViewById(R.id.btnReload);
        btnShare = findViewById(R.id.btnShare);
        scrollLogs = findViewById(R.id.scrollLogs);
        tvLogs = findViewById(R.id.tvLogs);
    }

    private void applyTexts() {
        tvTitle.setText(i18n.t("android.logs.title"));
        btnBack.setContentDescription(i18n.t("android.cd.back"));
        tvPathLabel.setText(i18n.t("android.logs.path"));
        btnCopyPaths.setContentDescription(i18n.t("android.logs.copy_path"));
        tvPaths.setText(buildPathsText());
        tvNote.setText(i18n.t("android.logs.note"));
        btnReload.setText(i18n.t("android.logs.reload"));
        btnShare.setText(i18n.t("android.logs.share"));
        tvLogs.setText(i18n.t("android.logs.loading"));
    }

    private String buildPathsText() {
        File app = LogStore.appFile();
        File net = LogStore.netFile();
        String appPath = app == null ? "-" : app.getAbsolutePath();
        String netPath = net == null ? "-" : net.getAbsolutePath();
        return "app.log\n" + appPath + "\n\nnet.log\n" + netPath;
    }

    private void wireActions() {
        btnBack.setOnClickListener(v -> finish());
        btnReload.setOnClickListener(v -> {
            LogStore.appInfo("log viewer refreshed");
            loadLogs();
        });
        btnCopyPaths.setOnClickListener(v -> copyPaths());
        btnShare.setOnClickListener(v -> shareLogs());
        tvPaths.setOnClickListener(v -> copyPaths());
    }

    private void copyPaths() {
        try {
            ClipboardManager manager = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
            if (manager == null) {
                return;
            }
            String text = buildPathsText();
            manager.setPrimaryClip(ClipData.newPlainText(i18n.t("android.logs.path"), text));
            LogStore.appInfo("log paths copied to clipboard");
            Ui.toast(this, i18n.t("android.logs.copied_path"));
        } catch (RuntimeException e) {
            LogStore.appError("copying log paths failed", e);
            Ui.toast(this, i18n.t("android.main.copy_failed"));
        }
    }

    private void loadLogs() {
        tvLogs.setText(i18n.t("android.logs.loading"));
        scrollLogs.scrollTo(0, 0);
        io.execute(() -> {
            final String text = buildTailText();
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) {
                    return;
                }
                tvLogs.setText(text);
                scrollLogs.scrollTo(0, 0);
            });
        });
    }

    private String buildTailText() {
        StringBuilder sb = new StringBuilder();
        appendSection(sb, "app.log", LogStore.appFile());
        appendSection(sb, "net.log", LogStore.netFile());
        if (sb.length() == 0) {
            return i18n.t("android.logs.empty");
        }
        return sb.toString();
    }

    private static void appendSection(StringBuilder sb, String name, File file) {
        String tail = LogStore.readTail(file, TAIL_LINES, TAIL_BYTES);
        if (tail.isEmpty()) {
            return;
        }
        if (sb.length() > 0) {
            sb.append("\n\n");
        }
        sb.append("===== ").append(name).append(" =====\n");
        sb.append(tail);
    }

    private void shareLogs() {
        LogStore.appInfo("share logs requested");
        io.execute(() -> {
            File cacheDir = new File(getCacheDir(), "logs");
            String stamp = new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.ROOT).format(new Date());
            File out = new File(cacheDir, "lanclip-logs-" + stamp + ".txt");
            File export = LogStore.buildExport(out);
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) {
                    return;
                }
                if (export == null) {
                    LogStore.appWarn("log export failed or empty");
                    Ui.toast(this, i18n.t("android.logs.share_failed"));
                    return;
                }
                try {
                    Uri uri = FileProvider.getUriForFile(this, FILE_PROVIDER_AUTHORITY, export);
                    Intent send = new Intent(Intent.ACTION_SEND);
                    send.setType("text/plain");
                    send.putExtra(Intent.EXTRA_SUBJECT, i18n.t("android.logs.share_title"));
                    send.putExtra(Intent.EXTRA_STREAM, uri);
                    send.setClipData(ClipData.newUri(getContentResolver(), i18n.t("android.logs.share_title"), uri));
                    send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    Intent chooser = Intent.createChooser(send, i18n.t("android.logs.share_title"));
                    chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    startActivity(chooser);
                    LogStore.appInfo("log export offered to share sheet; bytes=" + export.length());
                } catch (RuntimeException e) {
                    LogStore.appError("sharing logs failed", e);
                    Ui.toast(this, i18n.t("android.logs.share_failed"));
                }
            });
        });
    }
}
