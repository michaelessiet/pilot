import android.app.UiAutomation;
import android.content.ClipData;
import android.graphics.Rect;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.Looper;
import android.view.accessibility.AccessibilityNodeInfo;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.lang.reflect.Constructor;
import java.util.ArrayList;
import java.util.List;

/**
 * What is on an Android device's screen, by the names that TalkBack says, for steps.py: it runs in the device's
 * shell, as Android's own `uiautomator` does, and answers each line it is given with lines of its own and a dot.
 *
 *     find NAME     left top right bottom, of a field called so, or a button, or anything; or `none`
 *     come NAME     the same, once what is scrolled out of sight has come into sight
 *     value NAME    what is in the field
 *     tree          all there is
 *     clip TEXT     puts a text on the clipboard
 *
 * NAME* is what begins so. make_dex.sh compiles it (screen.dex).
 */
public final class Screen {
    static UiAutomation phone;

    public static void main(String[] args) throws Exception {
        HandlerThread t = new HandlerThread("screen");
        t.start();
        Object way = Class.forName("android.app.UiAutomationConnection").getDeclaredConstructor().newInstance();
        Constructor<?> make = UiAutomation.class.getDeclaredConstructor(Looper.class, Class.forName("android.app.IUiAutomationConnection"));
        make.setAccessible(true);
        phone = (UiAutomation) make.newInstance(t.getLooper(), way);
        UiAutomation.class.getMethod("connect").invoke(phone);
        BufferedReader in = new BufferedReader(new InputStreamReader(System.in, "UTF-8"));
        for (String line; (line = in.readLine()) != null;) {
            int i = line.indexOf(' ');
            String what = i < 0 ? line : line.substring(0, i), rest = i < 0 ? "" : line.substring(i + 1);
            try {
                answer(what, rest);
            } catch (Throwable e) {
                System.out.println("failed " + e);
            }
            System.out.println(".");
            System.out.flush();
        }
        System.exit(0);
    }

    static void answer(String what, String rest) throws Exception {
        if (what.equals("tree")) {
            print(phone.getRootInActiveWindow());
        } else if (what.equals("clip")) {
            IBinder b = (IBinder) Class.forName("android.os.ServiceManager").getMethod("getService", String.class).invoke(null, "clipboard");
            Object c = Class.forName("android.content.IClipboard$Stub").getMethod("asInterface", IBinder.class).invoke(null, b);
            Class.forName("android.content.IClipboard").getMethod("setPrimaryClip", ClipData.class, String.class, int.class).invoke(c, ClipData.newPlainText("", rest), "com.android.shell", 0);
        } else {
            AccessibilityNodeInfo n = named(rest);
            if (n != null && what.equals("come") && n.performAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS)) {
                Thread.sleep(400);
                n = named(rest);
            }
            if (n == null) {
                System.out.println("none");
            } else if (what.equals("value")) {
                System.out.println(n.getText());
            } else {
                Rect r = new Rect();
                n.getBoundsInScreen(r);
                System.out.println(r.left + " " + r.top + " " + r.right + " " + r.bottom);
            }
        }
    }

    /** A heading over a field may have its name: the field, then what can be pressed, is what is meant. */
    static AccessibilityNodeInfo named(String name) {
        List<AccessibilityNodeInfo> all = new ArrayList<AccessibilityNodeInfo>();
        gather(phone.getRootInActiveWindow(), name, all);
        for (AccessibilityNodeInfo n : all) if (n.isEditable()) return n;
        for (AccessibilityNodeInfo n : all) if (n.isClickable()) return n;
        return all.isEmpty() ? null : all.get(0);
    }

    static void gather(AccessibilityNodeInfo n, String name, List<AccessibilityNodeInfo> to) {
        if (n == null) return;
        String w = words(n);
        boolean begins = name.endsWith("*");
        String want = begins ? name.substring(0, name.length() - 1) : name;
        /* What it is called comes before what it is at, as in `Loudness, 5`. */
        if (w.equals(want) || begins && w.startsWith(want) || w.startsWith(want + ", ")) to.add(n);
        for (int i = 0; i < n.getChildCount(); i++) gather(n.getChild(i), name, to);
    }

    static String words(AccessibilityNodeInfo n) {
        CharSequence s = n.getText();
        if (n.isEditable() || s == null || s.length() == 0) {
            try {
                Object hint = AccessibilityNodeInfo.class.getMethod("getHintText").invoke(n);
                if (hint != null) s = (CharSequence) hint;
            } catch (ReflectiveOperationException e) {
                /* Older than Android 8. */
            }
        }
        if (s == null || s.length() == 0) s = n.getContentDescription();
        return s == null ? "" : s.toString();
    }

    static void print(AccessibilityNodeInfo n) {
        if (n == null) return;
        if (!words(n).isEmpty()) {
            Rect r = new Rect();
            n.getBoundsInScreen(r);
            String c = String.valueOf(n.getClassName());
            System.out.println(c.substring(c.lastIndexOf('.') + 1) + " \"" + words(n).replace("\n", "\\n") + "\"" + (n.isEditable() ? " = \"" + n.getText() + "\"" : "") + " " + r.toShortString());
        }
        for (int i = 0; i < n.getChildCount(); i++) print(n.getChild(i));
    }
}
