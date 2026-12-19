package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/** Pure navigation/back hierarchy for the Phase 07 shell (Clipboard / Files / Device). */
public class ShellNavigationTest {

    @Test
    public void defaultTabIsClipboard() {
        ShellNavigation nav = new ShellNavigation();
        assertEquals(AppTab.CLIPBOARD, nav.currentTab());
        assertEquals(ShellNavigation.DEFAULT_TAB, nav.currentTab());
    }

    @Test
    public void selectingTabsUpdatesCurrentTabAndCanRoundTrip() {
        ShellNavigation nav = new ShellNavigation();
        nav.select(AppTab.FILES);
        assertEquals(AppTab.FILES, nav.currentTab());
        nav.select(AppTab.DEVICE);
        assertEquals(AppTab.DEVICE, nav.currentTab());
        nav.select(AppTab.CLIPBOARD);
        assertEquals(AppTab.CLIPBOARD, nav.currentTab());
        // null selection is ignored (no accidental blank shell)
        nav.select(null);
        assertEquals(AppTab.CLIPBOARD, nav.currentTab());
    }

    @Test
    public void backFromFilesOrDeviceReturnsToClipboard() {
        ShellNavigation nav = new ShellNavigation();
        nav.select(AppTab.FILES);
        assertEquals(ShellNavigation.BackAction.SWITCH_TO_CLIPBOARD, nav.handleBack());
        assertEquals(AppTab.CLIPBOARD, nav.currentTab());

        nav.select(AppTab.DEVICE);
        assertEquals(ShellNavigation.BackAction.SWITCH_TO_CLIPBOARD, nav.handleBack());
        assertEquals(AppTab.CLIPBOARD, nav.currentTab());
    }

    @Test
    public void backOnClipboardDelegatesToSystemExit() {
        ShellNavigation nav = new ShellNavigation();
        assertEquals(ShellNavigation.BackAction.EXIT, nav.handleBack());
        assertEquals(AppTab.CLIPBOARD, nav.currentTab());
        // Repeated back still delegates; the Activity disables its callback and finishes.
        assertEquals(ShellNavigation.BackAction.EXIT, nav.handleBack());
    }

    @Test
    public void savedTabRestoresAcrossRecreateAndFallsBackSafely() {
        ShellNavigation nav = new ShellNavigation();
        nav.select(AppTab.DEVICE);
        String saved = nav.toSavedName();
        assertEquals("DEVICE", saved);

        ShellNavigation recreated = new ShellNavigation();
        recreated.restore(saved);
        assertEquals(AppTab.DEVICE, recreated.currentTab());

        recreated.restore(null);
        assertEquals(AppTab.CLIPBOARD, recreated.currentTab());
        recreated.restore("NOT_A_TAB");
        assertEquals(AppTab.CLIPBOARD, recreated.currentTab());
    }

    @Test
    public void tabTitleKeysAreStableLocaleKeys() {
        assertEquals("android.shell.clipboard_title", AppTab.CLIPBOARD.titleKey);
        assertEquals("android.shell.files_tab", AppTab.FILES.titleKey);
        assertEquals("android.shell.device_title", AppTab.DEVICE.titleKey);
        assertEquals(AppTab.FILES, AppTab.fromName("FILES", AppTab.CLIPBOARD));
        assertEquals(AppTab.CLIPBOARD, AppTab.fromName("nope", AppTab.CLIPBOARD));
        // Every tab has a distinct title key so the three bottom-nav labels cannot collide.
        assertFalse(AppTab.CLIPBOARD.titleKey.equals(AppTab.FILES.titleKey));
        assertFalse(AppTab.FILES.titleKey.equals(AppTab.DEVICE.titleKey));
        assertTrue(AppTab.values().length == 3);
    }
}
