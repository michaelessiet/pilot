package pilot.phone;

import android.app.Activity;
import android.app.Fragment;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Bundle;

/** One of the system's pages over the app, and what it answers: Android tells an activity or a fragment of it,
 * and the app's activity is Android's own. It shows nothing, and goes with the answer. */
public final class Pages extends Fragment {
    interface Answer {
        void got(int result, Intent data);
    }

    private Intent page;
    private String asks;
    private Answer answer;

    /** From any thread; the answer comes on the main one, and always comes. */
    static void open(Activity over, Intent page, Answer answer) {
        put(over, page, null, answer);
    }

    /** Asks the person for one of Android's permissions: `RESULT_OK` when the app has it. */
    static void ask(final Activity over, final String permission, final Answer answer) {
        if (over.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            put(over, null, permission, answer);
            return;
        }
        over.runOnUiThread(new Runnable() {
            public void run() {
                answer.got(Activity.RESULT_OK, null);
            }
        });
    }

    private static void put(final Activity over, final Intent page, final String asks, final Answer answer) {
        over.runOnUiThread(new Runnable() {
            public void run() {
                Pages p = new Pages();
                p.page = page;
                p.asks = asks;
                p.answer = answer;
                try {
                    over.getFragmentManager().beginTransaction().add(p, "pilot").commitAllowingStateLoss();
                } catch (RuntimeException e) {
                    /* The activity is going away. */
                    p.give(Activity.RESULT_CANCELED, null);
                }
            }
        });
    }

    private void give(int result, Intent data) {
        Answer a = answer;
        answer = null;
        if (a != null) a.got(result, data);
    }

    private void go() {
        if (getFragmentManager() != null) getFragmentManager().beginTransaction().remove(this).commitAllowingStateLoss();
    }

    @Override
    public void onCreate(Bundle saved) {
        super.onCreate(saved);
        /* Made again by Android, after the app's process had ended with the page up: nobody waits for it. */
        if (page == null && asks == null) {
            go();
            return;
        }
        try {
            if (asks != null) requestPermissions(new String[] {asks}, 2);
            else startActivityForResult(page, 1);
        } catch (RuntimeException e) {
            give(Activity.RESULT_CANCELED, null);
            go();
        }
    }

    @Override
    public void onActivityResult(int request, int result, Intent data) {
        give(result, data);
        go();
    }

    @Override
    public void onRequestPermissionsResult(int request, String[] asked, int[] said) {
        give(said.length > 0 && said[0] == PackageManager.PERMISSION_GRANTED ? Activity.RESULT_OK : Activity.RESULT_CANCELED, null);
        go();
    }

    @Override
    public void onDestroy() {
        super.onDestroy();
        give(Activity.RESULT_CANCELED, null);
    }
}
