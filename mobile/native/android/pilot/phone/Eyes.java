package pilot.phone;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.graphics.ImageFormat;
import android.hardware.camera2.CameraAccessException;
import android.hardware.camera2.CameraCaptureSession;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CameraDevice;
import android.hardware.camera2.CameraManager;
import android.hardware.camera2.CaptureRequest;
import android.hardware.camera2.params.StreamConfigurationMap;
import android.media.Image;
import android.media.ImageReader;
import android.os.Handler;
import android.os.HandlerThread;
import android.util.Size;
import android.view.Surface;
import java.nio.ByteBuffer;
import java.util.Collections;

/** The phone's camera, for the code on the Mac's screen: each picture goes to phone_android.c, which shows it and
 * has the code looked for. Everything here is on a thread of its own, but `open` and `close`. */
final class Eyes extends CameraDevice.StateCallback implements ImageReader.OnImageAvailableListener {
    /** As phone_android.c counts them. */
    private static final int REFUSED = 3, ABSENT = 4;

    /** A picture: its light and its two colours, how far their rows and points are apart, and how far it is to
     * be turned, clockwise, to be upright. */
    static native void seen(ByteBuffer y, ByteBuffer cb, ByteBuffer cr, int yRow, int cRow, int cStep, int width, int height, int turn);

    static native void became(int state);

    private static Eyes now;

    static synchronized void open(final Activity a) {
        close();
        final Eyes e = new Eyes(a);
        now = e;
        Pages.ask(a, Manifest.permission.CAMERA, new Pages.Answer() {
            public void got(int result, Intent data) {
                synchronized (Eyes.class) {
                    if (now != e) return;
                    if (result != Activity.RESULT_OK) became(REFUSED);
                    else e.start();
                }
            }
        });
    }

    static synchronized void close() {
        if (now != null) now.stop();
        now = null;
    }

    private final Activity activity;
    private final CameraManager cameras;
    private HandlerThread thread;
    private Handler work;
    private CameraDevice camera;
    private ImageReader pictures;
    private int sensor;
    private boolean front;
    private volatile boolean over;

    private Eyes(Activity a) {
        activity = a;
        cameras = (CameraManager) a.getSystemService(Context.CAMERA_SERVICE);
    }

    private void start() {
        thread = new HandlerThread("camera");
        thread.start();
        work = new Handler(thread.getLooper());
        again(0);
    }

    private void stop() {
        over = true;
        if (work == null) return;
        work.removeCallbacksAndMessages(null);
        work.post(new Runnable() {
            public void run() {
                let_go();
                thread.quit();
            }
        });
    }

    private void let_go() {
        if (camera != null) camera.close();
        camera = null;
        if (pictures != null) pictures.close();
        pictures = null;
    }

    private void again(long after) {
        if (over) return;
        work.postDelayed(new Runnable() {
            public void run() {
                try {
                    begin();
                } catch (CameraAccessException e) {
                    /* Another app has it, or this one is not in front: when that is over, it goes on. */
                    again(1000);
                } catch (SecurityException e) {
                    became(REFUSED);
                } catch (RuntimeException e) {
                    became(ABSENT);
                }
            }
        }, after);
    }

    private void begin() throws CameraAccessException {
        if (over) return;
        let_go();
        String id = null;
        for (String one : cameras.getCameraIdList()) {
            Integer facing = cameras.getCameraCharacteristics(one).get(CameraCharacteristics.LENS_FACING);
            boolean back = facing != null && facing == CameraCharacteristics.LENS_FACING_BACK;
            if (id == null || back) {
                id = one;
                front = facing != null && facing == CameraCharacteristics.LENS_FACING_FRONT;
            }
            if (back) break;
        }
        if (id == null) {
            became(ABSENT);
            return;
        }
        CameraCharacteristics about = cameras.getCameraCharacteristics(id);
        Integer turned = about.get(CameraCharacteristics.SENSOR_ORIENTATION);
        sensor = turned == null ? 90 : turned;
        StreamConfigurationMap sizes = about.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP);
        Size size = null;
        /* The largest of at most 1280 by 960: enough for a code, and light to show at every refresh. */
        for (Size s : sizes.getOutputSizes(ImageFormat.YUV_420_888)) {
            if (s.getWidth() > 1280 || s.getHeight() > 960) continue;
            if (size == null || s.getWidth() * s.getHeight() > size.getWidth() * size.getHeight()) size = s;
        }
        if (size == null) {
            became(ABSENT);
            return;
        }
        pictures = ImageReader.newInstance(size.getWidth(), size.getHeight(), ImageFormat.YUV_420_888, 3);
        pictures.setOnImageAvailableListener(this, work);
        cameras.openCamera(id, this, work);
    }

    @Override
    public void onOpened(final CameraDevice c) {
        camera = c;
        if (over) {
            let_go();
            return;
        }
        try {
            final Surface to = pictures.getSurface();
            final CaptureRequest.Builder b = c.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW);
            b.addTarget(to);
            b.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE);
            c.createCaptureSession(Collections.singletonList(to), new CameraCaptureSession.StateCallback() {
                @Override
                public void onConfigured(CameraCaptureSession s) {
                    try {
                        if (!over && c == camera) s.setRepeatingRequest(b.build(), null, work);
                    } catch (CameraAccessException | IllegalStateException e) {
                        lost(c);
                    }
                }

                @Override
                public void onConfigureFailed(CameraCaptureSession s) {
                    lost(c);
                }
            }, work);
        } catch (CameraAccessException | IllegalStateException e) {
            lost(c);
        }
    }

    /** It is gone, as when the app is no longer in front; it is looked for again until the page closes. */
    private void lost(CameraDevice c) {
        c.close();
        if (c != camera && camera != null) return;
        let_go();
        again(1000);
    }

    @Override
    public void onDisconnected(CameraDevice c) {
        lost(c);
    }

    @Override
    public void onError(CameraDevice c, int error) {
        lost(c);
    }

    @Override
    public void onImageAvailable(ImageReader r) {
        Image i;
        try {
            i = r.acquireLatestImage();
        } catch (IllegalStateException e) {
            return;
        }
        if (i == null) return;
        try {
            if (!over) {
                Image.Plane[] p = i.getPlanes();
                int screen = activity.getWindowManager().getDefaultDisplay().getRotation() * 90;
                int turn = front ? (sensor + screen) % 360 : (sensor - screen + 360) % 360;
                seen(p[0].getBuffer(), p[1].getBuffer(), p[2].getBuffer(), p[0].getRowStride(), p[1].getRowStride(), p[1].getPixelStride(), i.getWidth(), i.getHeight(), turn);
            }
        } finally {
            i.close();
        }
    }
}
