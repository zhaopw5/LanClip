package com.lanclip.app;

import android.content.Intent;
import android.os.Bundle;
import android.view.View;

import androidx.appcompat.app.AppCompatActivity;

import com.google.android.material.dialog.MaterialAlertDialogBuilder;

import java.util.List;

/**
 * Common localized Activity plumbing: preferences, runtime i18n, language picker and the
 * recreate-on-return consistency check.
 */
public abstract class BaseActivity extends AppCompatActivity {

    protected Prefs prefs;
    protected I18n i18n;
    protected String appliedLang;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = Prefs.get(this);
        i18n = I18n.get(this);
        appliedLang = i18n.language();
    }

    /**
     * Another screen (e.g. Settings) may have changed the language while this Activity sat in
     * the back stack. Recreate so every label is re-read from the new dictionary.
     */
    protected boolean ensureLanguageCurrent() {
        if (!appliedLang.equals(i18n.language())) {
            recreate();
            return false;
        }
        return true;
    }

    protected void applyInsets(View root) {
        Ui.applyEdgeToEdge(this, root);
    }

    /** Language list is discovered from the packaged locale assets; choice persists in Prefs. */
    protected void showLanguageDialog() {
        final List<String> codes = i18n.languages();
        if (codes.isEmpty()) {
            return;
        }
        LogStore.appInfo("language picker opened; languages=" + codes);
        String[] names = new String[codes.size()];
        for (int i = 0; i < codes.size(); i++) {
            names[i] = i18n.languageName(codes.get(i));
        }
        int checked = codes.indexOf(i18n.language());
        new MaterialAlertDialogBuilder(this)
                .setTitle(i18n.t("android.settings.language"))
                .setSingleChoiceItems(names, Math.max(0, checked), (dialog, which) -> {
                    dialog.dismiss();
                    String code = codes.get(which);
                    if (!code.equals(i18n.language()) && i18n.setLanguage(code)) {
                        LogStore.appInfo("language changed to " + code);
                        recreate();
                    }
                })
                .setNegativeButton(i18n.t("common.cancel"), null)
                .show();
    }

    /** Launch pairing and clear the whole back stack (used after disconnect / 401). */
    protected void goToPairingCleared() {
        Intent intent = new Intent(this, PairActivity.class);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
        startActivity(intent);
        finish();
    }
}
