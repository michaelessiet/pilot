package pilot.phone;

import android.app.Activity;
import android.app.Fragment;
import android.content.Intent;
import android.os.Bundle;

/** One of the system's pages over the app, and what it answers: Android tells an activity or a fragment of it,
 * and the app's activity is Android's own. It shows nothing, and goes with the answer. */
public final class Pages extends Fragment {
    interface Answer {
        void got(int result, Intent data);
    }

    private Intent page;
    private Answer answer;

    /** From any thread; the answer comes on the main one, and always comes. */
    static void open(final Activity over, final Intent page, final Answer answer) {
        over.runOnUiThread(new Runnable() {
            public void run() {
                Pages p = new Pages();
                p.page = page;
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
        if (page == null) {
            go();
            return;
        }
        try {
            startActivityForResult(page, 1);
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
    public void onDestroy() {
        super.onDestroy();
        give(Activity.RESULT_CANCELED, null);
    }
}
