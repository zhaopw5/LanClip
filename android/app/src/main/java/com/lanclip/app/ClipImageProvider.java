package com.lanclip.app;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.util.Arrays;
import java.util.List;

/**
 * Read-only provider that exposes cached clipboard images as
 * {@code content://com.lanclip.app.clipimages/image/<clipId>}.
 *
 * <p>When the user copies an image we put this URI on the clipboard via {@link android.content.ClipData#newUri}.
 * The provider is declared exported + grantUriPermissions so receiving apps can paste even though
 * the clipboard itself has no Intent flags. Only files inside filesDir/media can be opened and
 * only read access is implemented.</p>
 */
public class ClipImageProvider extends ContentProvider {

    public static final String AUTHORITY = "com.lanclip.app.clipimages";

    public static Uri uriFor(String clipId) {
        return new Uri.Builder()
                .scheme("content")
                .authority(AUTHORITY)
                .appendPath("image")
                .appendPath(clipId)
                .build();
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    private File resolve(Uri uri) {
        if (uri == null || !AUTHORITY.equals(uri.getAuthority())) {
            return null;
        }
        List<String> segments = uri.getPathSegments();
        if (segments == null || segments.size() != 2 || !"image".equals(segments.get(0))) {
            return null;
        }
        String id = segments.get(1);
        if (MediaStore.validateId(id) == null) {
            return null;
        }
        Context context = getContext();
        if (context == null) {
            return null;
        }
        try {
            File dir = MediaStore.dir(context).getCanonicalFile();
            File file = new File(dir, id).getCanonicalFile();
            if (!dir.equals(file.getParentFile()) || !file.isFile()) {
                return null;
            }
            return file;
        } catch (IOException e) {
            return null;
        }
    }

    @Override
    public String getType(Uri uri) {
        File file = resolve(uri);
        if (file == null) {
            return null;
        }
        try (FileInputStream in = new FileInputStream(file)) {
            byte[] header = new byte[8];
            int read = in.read(header);
            if (read <= 0) {
                return null;
            }
            String mime = ImageMath.mimeOf(Arrays.copyOf(header, read));
            return mime != null ? mime : "application/octet-stream";
        } catch (IOException e) {
            return null;
        }
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (mode != null && !"r".equals(mode)) {
            throw new SecurityException("ClipImageProvider is read-only");
        }
        File file = resolve(uri);
        if (file == null) {
            throw new FileNotFoundException("image not found for " + uri);
        }
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] selectionArgs,
                        String sortOrder) {
        return null;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        return null;
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
        return 0;
    }

    @Override
    public int delete(Uri uri, String selection, String[] selectionArgs) {
        return 0;
    }
}
