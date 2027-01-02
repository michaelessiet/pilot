package pilot.phone;

import android.app.Activity;
import android.app.Application;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.text.format.DateFormat;
import android.view.HapticFeedbackConstants;
import android.view.View;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityManager;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.util.Locale;
import java.util.concurrent.atomic.AtomicLong;

/** Small things of the phone's own, as native/phone_feel.m has an iPhone's. Called on any thread: what needs the
 * main one is passed to it here. */
final class Things {
    /** Keeps what an exception says with the last crash (phone_crash.c). */
    static native void crashed(byte[] words);

    /** 0 a light touch, 1 it worked, 2 it needs you, 3 it didn't work. */
    static void feel(final Activity a, final int kind) {
        a.runOnUiThread(new Runnable() {
            public void run() {
                /* CONFIRM and REJECT are Android 11's. */
                int what = kind == 0 ? HapticFeedbackConstants.VIRTUAL_KEY : Build.VERSION.SDK_INT >= 30 ? kind == 3 ? 17 : 16 : HapticFeedbackConstants.LONG_PRESS;
                a.getWindow().getDecorView().performHapticFeedback(what);
            }
        });
    }

    /** Says something aloud to somebody who uses TalkBack. */
    static void say(final Activity a, final String words) {
        AccessibilityManager m = (AccessibilityManager) a.getSystemService(Context.ACCESSIBILITY_SERVICE);
        if (!m.isTouchExplorationEnabled()) return;
        a.runOnUiThread(new Runnable() {
            public void run() {
                View v = a.getWindow().getDecorView();
                v.announceForAccessibility(words);
            }
        });
    }

    static void stayOn(final Activity a, final boolean on) {
        a.runOnUiThread(new Runnable() {
            public void run() {
                if (on) a.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                else a.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            }
        });
    }

    /** Only the web and mail: a reply of a model's may hold any link. */
    static void open(final Activity a, String address) {
        final Uri u = Uri.parse(address);
        String s = u.getScheme() == null ? "" : u.getScheme().toLowerCase(Locale.ROOT);
        if (!s.equals("http") && !s.equals("https") && !s.equals("mailto")) return;
        a.runOnUiThread(new Runnable() {
            public void run() {
                try {
                    a.startActivity(new Intent(isMail(u) ? Intent.ACTION_SENDTO : Intent.ACTION_VIEW, u));
                } catch (ActivityNotFoundException e) {
                    /* No app here opens it. */
                }
            }
        });
    }

    private static boolean isMail(Uri u) {
        return "mailto".equalsIgnoreCase(u.getScheme());
    }

    static void copy(final Activity a, final String text) {
        a.runOnUiThread(new Runnable() {
            public void run() {
                ClipboardManager c = (ClipboardManager) a.getSystemService(Context.CLIPBOARD_SERVICE);
                c.setPrimaryClip(ClipData.newPlainText("Pilot", text));
            }
        });
    }

    /** The clipboard's text, or null. The main thread has the clipboard; it waits for nothing of the caller's. */
    static String pasted(final Activity a) throws InterruptedException {
        final String[] got = new String[1];
        final boolean[] done = new boolean[1];
        a.runOnUiThread(new Runnable() {
            public void run() {
                String s = null;
                try {
                    ClipData d = ((ClipboardManager) a.getSystemService(Context.CLIPBOARD_SERVICE)).getPrimaryClip();
                    CharSequence t = d == null || d.getItemCount() == 0 ? null : d.getItemAt(0).coerceToText(a);
                    s = t == null ? null : t.toString();
                } catch (RuntimeException e) {
                    s = null;
                }
                synchronized (done) {
                    got[0] = s;
                    done[0] = true;
                    done.notifyAll();
                }
            }
        });
        long until = System.currentTimeMillis() + 2000;
        synchronized (done) {
            while (!done[0]) {
                long left = until - System.currentTimeMillis();
                if (left <= 0) return null;
                done.wait(left);
            }
            return got[0];
        }
    }

    static boolean twelve(Activity a) {
        return !DateFormat.is24HourFormat(a);
    }

    private static final AtomicLong turns = new AtomicLong();
    private static boolean listening;

    /** How many times there was a network again, or another one. What was connected before is dead then, often
     * without a word. Needs ACCESS_NETWORK_STATE. */
    static synchronized long networks(Activity a) {
        if (!listening) {
            listening = true;
            final ConnectivityManager m = (ConnectivityManager) a.getApplicationContext().getSystemService(Context.CONNECTIVITY_SERVICE);
            try {
                m.registerNetworkCallback(new NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build(), new ConnectivityManager.NetworkCallback() {
                    private Network was;

                    private void look() {
                        Network now = m.getActiveNetwork();
                        if (now == null) return;
                        if (was != null && !now.equals(was)) turns.incrementAndGet();
                        was = now;
                    }

                    @Override
                    public void onAvailable(Network n) {
                        look();
                    }

                    @Override
                    public void onLost(Network n) {
                        /* The same network again after none: what was open over it is dead too. */
                        if (n.equals(was) && m.getActiveNetwork() == null) lost = true;
                        look();
                    }

                    private boolean lost;

                    @Override
                    public void onCapabilitiesChanged(Network n, NetworkCapabilities c) {
                        if (lost) {
                            lost = false;
                            turns.incrementAndGet();
                        }
                        look();
                    }
                });
            } catch (RuntimeException e) {
                /* The permission isn't in this build: the line finds out by itself. */
            }
        }
        return turns.get();
    }

    private static boolean covered;

    /** Android keeps a picture of an app that is left, for the list of recent apps. From Android 13 on it is told
     * not to; before that the window counts as secret from when it is left until it is back. */
    static void cover(final Activity a) {
        a.runOnUiThread(new Runnable() {
            public void run() {
                if (covered) return;
                covered = true;
                if (Build.VERSION.SDK_INT >= 33) {
                    try {
                        Activity.class.getMethod("setRecentsScreenshotEnabled", boolean.class).invoke(a, false);
                        return;
                    } catch (Exception e) {
                        /* As before Android 13, then. */
                    }
                }
                a.getApplication().registerActivityLifecycleCallbacks(new Application.ActivityLifecycleCallbacks() {
                    public void onActivityPaused(Activity of) {
                        of.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
                    }

                    public void onActivityResumed(Activity of) {
                        of.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
                    }

                    public void onActivityCreated(Activity of, Bundle b) {}

                    public void onActivityStarted(Activity of) {}

                    public void onActivityStopped(Activity of) {}

                    public void onActivitySaveInstanceState(Activity of, Bundle b) {}

                    public void onActivityDestroyed(Activity of) {}
                });
            }
        });
    }

    /** An exception that nobody takes ends the app: what it says is kept first, and the system's own way with it
     * goes on. */
    static void exceptions() {
        final Thread.UncaughtExceptionHandler before = Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler(new Thread.UncaughtExceptionHandler() {
            public void uncaughtException(Thread t, Throwable e) {
                try {
                    StringWriter s = new StringWriter();
                    e.printStackTrace(new PrintWriter(s, true));
                    crashed(s.toString().getBytes("UTF-8"));
                } catch (Exception again) {
                    /* Nothing to keep it with. */
                }
                if (before != null) before.uncaughtException(t, e);
            }
        });
    }
}
