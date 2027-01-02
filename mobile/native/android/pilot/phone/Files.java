package pilot.phone;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Matrix;
import android.media.ExifInterface;
import android.media.MediaMetadataRetriever;
import android.net.Uri;
import android.provider.OpenableColumns;
import android.webkit.MimeTypeMap;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

/** The system's pages for choosing photos and files, for a file that came from the Mac and for passing text on, as
 * native/phone_pick.m has them. The pages run apart from the app, so it asks for no permission and sees only what
 * was chosen, as copies in a folder of its own. */
final class Files {
    private static final Object lock = new Object();
    /* Whether a page is up or its files are still being copied, and the copies. */
    private static boolean choosing;
    private static List<String> chosen = new ArrayList<String>();

    static void write(File to, byte[] data) throws IOException {
        FileOutputStream out = new FileOutputStream(to);
        try {
            out.write(data);
            out.getFD().sync();
        } finally {
            out.close();
        }
    }

    static byte[] read(File from) throws IOException {
        FileInputStream in = new FileInputStream(from);
        try {
            ByteArrayOutputStream all = new ByteArrayOutputStream();
            copy(in, all);
            return all.toByteArray();
        } finally {
            in.close();
        }
    }

    private static void copy(InputStream in, OutputStream out) throws IOException {
        byte[] b = new byte[65536];
        for (int n; (n = in.read(b)) > 0;) out.write(b, 0, n);
    }

    private static void over(List<String> paths) {
        synchronized (lock) {
            chosen = paths;
            choosing = false;
        }
    }

    /** The copies' paths, a line each; null while the page is up. */
    static String picked() {
        synchronized (lock) {
            if (choosing) return null;
            StringBuilder s = new StringBuilder();
            for (String p : chosen) s.append(p).append('\n');
            return s.toString();
        }
    }

    /** Opens the page: 0 photos and videos, 1 files. On the main thread. */
    static void pick(final Activity a, int what, final long most) {
        synchronized (lock) {
            choosing = true;
        }
        Intent i = new Intent(what == 0 ? Intent.ACTION_GET_CONTENT : Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        if (what == 0) {
            i.setType("image/*");
            i.putExtra(Intent.EXTRA_MIME_TYPES, new String[] {"image/*", "video/*"});
        } else {
            i.setType("*/*");
        }
        i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, most > 1);
        Pages.open(a, i, new Pages.Answer() {
            public void got(int result, Intent data) {
                final List<Uri> all = new ArrayList<Uri>();
                if (result == Activity.RESULT_OK && data != null) {
                    ClipData many = data.getClipData();
                    if (many != null) for (int n = 0; n < many.getItemCount() && all.size() < most; n++) all.add(many.getItemAt(n).getUri());
                    else if (data.getData() != null) all.add(data.getData());
                }
                if (all.isEmpty()) {
                    over(new ArrayList<String>());
                    return;
                }
                /* A file may have to come from the network first. */
                new Thread("pilot.copies") {
                    @Override
                    public void run() {
                        List<String> to = new ArrayList<String>();
                        for (Uri u : all) {
                            String p = copied(a, u);
                            if (p != null) to.add(p);
                        }
                        over(to);
                    }
                }.start();
            }
        });
    }

    /** What a file calls itself, as one name of a path and no more: another app gave it. */
    private static String name(Activity a, Uri u) {
        String s = null;
        try {
            Cursor c = a.getContentResolver().query(u, new String[] {OpenableColumns.DISPLAY_NAME}, null, null, null);
            if (c != null) {
                try {
                    if (c.moveToFirst()) s = c.getString(0);
                } finally {
                    c.close();
                }
            }
        } catch (RuntimeException e) {
            s = null;
        }
        if (s == null) s = "file";
        s = s.replaceAll("[/\\\\\\p{Cntrl}]", "_").trim();
        if (s.length() > 120) s = s.substring(s.length() - 120);
        if (s.isEmpty() || s.equals(".") || s.equals("..")) s = "file";
        if (s.indexOf('.') < 0) {
            String end = MimeTypeMap.getSingleton().getExtensionFromMimeType(a.getContentResolver().getType(u));
            if (end != null) s += "." + end;
        }
        return s;
    }

    /** A copy in a folder of its own, under the name it has; null when it couldn't be made. */
    private static String copied(Activity a, Uri u) {
        try {
            File dir = new File(System.getenv("TMPDIR") != null ? new File(System.getenv("TMPDIR")) : a.getCacheDir(), "pilot-passing/" + UUID.randomUUID());
            if (!dir.mkdirs()) return null;
            File to = new File(dir, name(a, u));
            InputStream in = a.getContentResolver().openInputStream(u);
            if (in == null) return null;
            try {
                FileOutputStream out = new FileOutputStream(to);
                try {
                    copy(in, out);
                } finally {
                    out.close();
                }
            } finally {
                in.close();
            }
            return to.getPath();
        } catch (IOException e) {
            return null;
        } catch (RuntimeException e) {
            return null;
        }
    }

    /** A picture or a video's first frame, 240 across at most, as a JPEG; null when there is none. */
    static byte[] small(String path) throws IOException {
        BitmapFactory.Options o = new BitmapFactory.Options();
        o.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(path, o);
        Bitmap b;
        if (o.outWidth > 0 && o.outHeight > 0) {
            int most = Math.max(o.outWidth, o.outHeight);
            o.inJustDecodeBounds = false;
            o.inSampleSize = Integer.highestOneBit(Math.max(1, most / 240));
            b = BitmapFactory.decodeFile(path, o);
        } else {
            MediaMetadataRetriever r = new MediaMetadataRetriever();
            try {
                r.setDataSource(path);
                b = r.getFrameAtTime(0);
            } catch (RuntimeException e) {
                b = null;
            } finally {
                r.release();
            }
        }
        if (b == null) return null;
        float by = Math.min(1f, 240f / Math.max(b.getWidth(), b.getHeight()));
        Matrix m = new Matrix();
        m.setScale(by, by);
        m.postRotate(turned(path));
        b = Bitmap.createBitmap(b, 0, 0, b.getWidth(), b.getHeight(), m, true);
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        b.compress(Bitmap.CompressFormat.JPEG, 80, out);
        return out.toByteArray();
    }

    private static int turned(String path) {
        try {
            switch (new ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) {
                case 3: return 180;
                case 6: return 90;
                case 8: return 270;
                default: return 0;
            }
        } catch (IOException e) {
            return 0;
        }
    }

    /** Keeps a file where the person says, and then shows it with the app they have for it. Another app may not
     * read this one's files, and the copy they kept it may. On the main thread. */
    static void show(final Activity a, final String path) {
        final File from = new File(path);
        int dot = from.getName().lastIndexOf('.');
        String kind = dot < 0 ? null : MimeTypeMap.getSingleton().getMimeTypeFromExtension(from.getName().substring(dot + 1).toLowerCase(java.util.Locale.ROOT));
        final String type = kind == null ? "application/octet-stream" : kind;
        Intent i = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType(type);
        i.putExtra(Intent.EXTRA_TITLE, from.getName());
        Pages.open(a, i, new Pages.Answer() {
            public void got(int result, Intent data) {
                final Uri to = result == Activity.RESULT_OK && data != null ? data.getData() : null;
                if (to == null) return;
                new Thread("pilot.kept") {
                    @Override
                    public void run() {
                        if (!put(a, from, to)) return;
                        a.runOnUiThread(new Runnable() {
                            public void run() {
                                Intent v = new Intent(Intent.ACTION_VIEW);
                                v.setDataAndType(to, type);
                                v.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                                try {
                                    a.startActivity(v);
                                } catch (ActivityNotFoundException e) {
                                    /* It is kept, and no app here shows such a file. */
                                } catch (SecurityException e) {
                                    /* The same. */
                                }
                            }
                        });
                    }
                }.start();
            }
        });
    }

    private static boolean put(Activity a, File from, Uri to) {
        try {
            OutputStream out = a.getContentResolver().openOutputStream(to);
            if (out == null) return false;
            try {
                FileInputStream in = new FileInputStream(from);
                try {
                    copy(in, out);
                } finally {
                    in.close();
                }
            } finally {
                out.close();
            }
            return true;
        } catch (IOException e) {
            return false;
        } catch (RuntimeException e) {
            return false;
        }
    }

    static void share(Activity a, String text) {
        Intent i = new Intent(Intent.ACTION_SEND);
        i.setType("text/plain");
        i.putExtra(Intent.EXTRA_TEXT, text);
        a.startActivity(Intent.createChooser(i, null));
    }
}
