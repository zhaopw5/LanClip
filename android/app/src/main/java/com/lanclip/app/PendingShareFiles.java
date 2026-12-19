package com.lanclip.app;

import java.io.File;
import java.io.IOException;

/**
 * Ownership-checked cleanup for the pending-share image stash (Phase 07-R1).
 *
 * <p>Only a regular file directly inside the app's own {@code files/pending} directory whose name
 * is one of our stash names may be deleted. Arbitrary paths (for example a path injected into old
 * preferences, or a file under files/media) are never touched.</p>
 */
public final class PendingShareFiles {

    private PendingShareFiles() {
    }

    public static boolean isOwnedPendingImage(File pendingDir, String path) {
        if (pendingDir == null || path == null || path.trim().isEmpty()) {
            return false;
        }
        try {
            File dir = pendingDir.getCanonicalFile();
            File file = new File(path).getCanonicalFile();
            if (file.getParentFile() == null || !dir.equals(file.getParentFile())) {
                return false;
            }
            String name = file.getName();
            return "share_image.raw".equals(name)
                    || (name.startsWith("share_image_") && name.endsWith(".raw"));
        } catch (IOException | RuntimeException e) {
            return false;
        }
    }

    /** @return true only when an ownership-checked file existed and was deleted. */
    public static boolean deleteOwnedPendingImage(File pendingDir, String path) {
        try {
            if (!isOwnedPendingImage(pendingDir, path)) {
                return false;
            }
            File file = new File(path).getCanonicalFile();
            return file.isFile() && file.delete();
        } catch (IOException | RuntimeException e) {
            return false;
        }
    }
}
