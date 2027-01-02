package pilot.phone;

import android.app.Activity;
import android.app.KeyguardManager;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import java.io.File;
import java.math.BigInteger;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.PublicKey;
import java.security.Signature;
import java.security.interfaces.ECPublicKey;
import java.security.spec.ECGenParameterSpec;
import java.security.spec.ECPoint;
import java.security.spec.ECPublicKeySpec;
import java.security.spec.PKCS8EncodedKeySpec;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyAgreement;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** This phone's own keys, as native/phone_keys.m has an iPhone's: two P-256 keys and the Mac that let the phone
 * in. One key agrees on the keys of each visit, and one signs only just after the system recognized the phone's
 * owner (a fingerprint, a face, or the screen lock).
 *
 * The Keystore holds them, in the phone's secure hardware where it has some, and never gives a private half out.
 * It agrees on keys from Android 12 on. Before that the first key is made here and kept in a file that only a
 * key of the Keystore's opens, so that it is in the app's memory while it is used. What is in files is in the
 * folder that no backup takes. None of this is for the main thread. */
final class Keys {
    private static final String LINE = "pilot.phone.line", FACE = "pilot.phone.face", BOX = "pilot.phone.box";
    /* KeyProperties.PURPOSE_AGREE_KEY, of Android 12. */
    private static final int AGREES = 64, ANDROID_12 = 31;

    private static KeyStore store() throws Exception {
        KeyStore s = KeyStore.getInstance("AndroidKeyStore");
        s.load(null);
        return s;
    }

    private static File kept(Activity a, String name) {
        return new File(a.getNoBackupFilesDir(), name);
    }

    /* ---- The box: an AES key of the Keystore's, for what is in files. */

    private static SecretKey box() throws Exception {
        KeyStore s = store();
        SecretKey k = (SecretKey) s.getKey(BOX, null);
        if (k != null) return k;
        KeyGenerator g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        g.init(new KeyGenParameterSpec.Builder(BOX, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setKeySize(256)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .build());
        return g.generateKey();
    }

    private static void put(Activity a, String name, byte[] data) throws Exception {
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.ENCRYPT_MODE, box());
        c.updateAAD(name.getBytes("UTF-8"));
        byte[] sealed = c.doFinal(data), iv = c.getIV();
        byte[] all = new byte[1 + iv.length + sealed.length];
        all[0] = (byte) iv.length;
        System.arraycopy(iv, 0, all, 1, iv.length);
        System.arraycopy(sealed, 0, all, 1 + iv.length, sealed.length);
        /* Whole or not at all. */
        File to = kept(a, name), part = kept(a, name + ".part");
        Files.write(part, all);
        if (!part.renameTo(to)) throw new java.io.IOException("the phone didn't keep it");
    }

    private static byte[] get(Activity a, String name) throws Exception {
        byte[] all = Files.read(kept(a, name));
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE, box(), new GCMParameterSpec(128, all, 1, all[0]));
        c.updateAAD(name.getBytes("UTF-8"));
        return c.doFinal(all, 1 + all[0], all.length - 1 - all[0]);
    }

    /* ---- Public halves: 4, X and Y. */

    private static byte[] open(PublicKey k) {
        ECPoint w = ((ECPublicKey) k).getW();
        byte[] out = new byte[65];
        out[0] = 4;
        number(w.getAffineX(), out, 1);
        number(w.getAffineY(), out, 33);
        return out;
    }

    private static void number(BigInteger n, byte[] out, int at) {
        byte[] b = n.toByteArray();
        int from = b.length > 32 ? b.length - 32 : 0, len = b.length - from;
        System.arraycopy(b, from, out, at + 32 - len, len);
    }

    private static PublicKey theirs(byte[] open, PublicKey like) throws Exception {
        if (open.length != 65 || open[0] != 4) throw new IllegalArgumentException("not a key");
        ECPoint w = new ECPoint(new BigInteger(1, Arrays.copyOfRange(open, 1, 33)), new BigInteger(1, Arrays.copyOfRange(open, 33, 65)));
        return KeyFactory.getInstance("EC").generatePublic(new ECPublicKeySpec(w, ((ECPublicKey) like).getParams()));
    }

    /* ---- The key this phone is known by. */

    /** Makes it, in place of one before it: its public half. */
    static byte[] make(Activity a) throws Exception {
        store().deleteEntry(LINE);
        kept(a, LINE).delete();
        if (Build.VERSION.SDK_INT >= ANDROID_12) {
            try {
                KeyPairGenerator g = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore");
                g.initialize(new KeyGenParameterSpec.Builder(LINE, AGREES).setAlgorithmParameterSpec(new ECGenParameterSpec("secp256r1")).build());
                KeyPair p = g.generateKeyPair();
                /* Some phones make the key and then can't use it. */
                KeyPair other = soft();
                agree(p.getPrivate(), "AndroidKeyStore", other.getPublic());
                return open(p.getPublic());
            } catch (Exception e) {
                store().deleteEntry(LINE);
            }
        }
        KeyPair p = soft();
        byte[] secret = p.getPrivate().getEncoded();
        byte[] half = open(p.getPublic());
        byte[] both = Arrays.copyOf(half, half.length + secret.length);
        System.arraycopy(secret, 0, both, half.length, secret.length);
        put(a, LINE, both);
        Arrays.fill(secret, (byte) 0);
        Arrays.fill(both, (byte) 0);
        return half;
    }

    private static KeyPair soft() throws Exception {
        KeyPairGenerator g = KeyPairGenerator.getInstance("EC");
        g.initialize(new ECGenParameterSpec("secp256r1"));
        return g.generateKeyPair();
    }

    private static byte[] agree(PrivateKey mine, String provider, PublicKey other) throws Exception {
        KeyAgreement k = provider == null ? KeyAgreement.getInstance("ECDH") : KeyAgreement.getInstance("ECDH", provider);
        k.init(mine);
        k.doPhase(other, true);
        byte[] out = k.generateSecret();
        if (out.length != 32) throw new IllegalStateException("not 32 bytes");
        return out;
    }

    /** What that key and `other` (65 bytes) have in common: the X of their product, 32 bytes. */
    static byte[] agree(Activity a, byte[] other) throws Exception {
        KeyStore s = store();
        PrivateKey k = (PrivateKey) s.getKey(LINE, null);
        if (k != null) return agree(k, "AndroidKeyStore", theirs(other, s.getCertificate(LINE).getPublicKey()));
        byte[] both = get(a, LINE);
        byte[] secret = Arrays.copyOfRange(both, 65, both.length);
        KeyFactory f = KeyFactory.getInstance("EC");
        PrivateKey mine = f.generatePrivate(new PKCS8EncodedKeySpec(secret));
        Arrays.fill(both, (byte) 0);
        Arrays.fill(secret, (byte) 0);
        return agree(mine, null, theirs(other, soft().getPublic()));
    }

    /* ---- The phone's owner. */

    /** Whether the system recognizes whoever holds the phone as its owner: 1 yes, 0 no, -1 when the phone has no
     * screen lock, so that nothing can tell. Waits for them. */
    static int owner(final Activity a, final String why) throws InterruptedException {
        KeyguardManager m = (KeyguardManager) a.getSystemService(Context.KEYGUARD_SERVICE);
        if (!m.isDeviceSecure()) return -1;
        final Intent page = m.createConfirmDeviceCredentialIntent(null, why);
        if (page == null) return -1;
        final int[] got = {-2};
        a.runOnUiThread(new Runnable() {
            public void run() {
                Pages.Answer answer = new Pages.Answer() {
                    public void got(int result, Intent data) {
                        synchronized (got) {
                            got[0] = result == Activity.RESULT_OK ? 1 : 0;
                            got.notifyAll();
                        }
                    }
                };
                try {
                    Pages.open(a, page, answer);
                } catch (RuntimeException e) {
                    answer.got(Activity.RESULT_CANCELED, null);
                }
            }
        });
        synchronized (got) {
            while (got[0] == -2) got.wait();
            return got[0];
        }
    }

    /** Makes a key that signs only just after the phone's owner was recognized, and has them sign `ask` with it:
     * its public half, then the signature; null when they said no. Call `owner` first. */
    static byte[] confirm(byte[] ask) throws Exception {
        store().deleteEntry(FACE);
        KeyPairGenerator g = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore");
        g.initialize(new KeyGenParameterSpec.Builder(FACE, KeyProperties.PURPOSE_SIGN)
            .setAlgorithmParameterSpec(new ECGenParameterSpec("secp256r1"))
            .setDigests(KeyProperties.DIGEST_SHA256)
            .setUserAuthenticationRequired(true)
            .setUserAuthenticationValidityDurationSeconds(30)
            .build());
        KeyPair p = g.generateKeyPair();
        Signature s = Signature.getInstance("SHA256withECDSA");
        s.initSign(p.getPrivate());
        s.update(ask);
        byte[] sig = s.sign(), half = open(p.getPublic());
        byte[] both = Arrays.copyOf(half, half.length + sig.length);
        System.arraycopy(sig, 0, both, half.length, sig.length);
        return both;
    }

    /* ---- The Mac that let this phone in. */

    static void keep(Activity a, byte[] text) throws Exception {
        put(a, "mac", text);
    }

    static byte[] kept(Activity a) throws Exception {
        return kept(a, "mac").exists() ? get(a, "mac") : new byte[0];
    }

    static void forget(Activity a) throws Exception {
        kept(a, "mac").delete();
        kept(a, LINE).delete();
        KeyStore s = store();
        for (String name : new String[] {LINE, FACE, BOX}) s.deleteEntry(name);
    }
}
