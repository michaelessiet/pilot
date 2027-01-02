/* The cryptography of Pilot's remote access, over BearSSL's constant-time code (native/bearssl,
   MIT): P-256 key agreement and signature checking, and AES-256-GCM, which are what a browser's
   WebCrypto has on the other side. pilot/seal.uni is the only caller. Nothing here keeps
   anything between calls. */

#include <stdint.h>
#include <string.h>
#include "bearssl.h"

/* The order of the P-256 group: a private key is from 1 to one less than it. */
static const unsigned char order[32] = {
    0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
    0xBC, 0xE6, 0xFA, 0xAD, 0xA7, 0x17, 0x9E, 0x84, 0xF3, 0xB9, 0xCA, 0xC2, 0xFC, 0x63, 0x25, 0x51};

/* Overwrites what was secret, in a way the compiler keeps. */
static void wipe(void *p, size_t n) {
    volatile unsigned char *v = p;
    while (n--) *v++ = 0;
}

/* 1 when 0 < key < order. */
static int key_ok(const uint8_t *key) {
    unsigned borrow = 0, any = 0;
    for (int i = 31; i >= 0; i--) {
        borrow = ((unsigned)key[i] - order[i] - borrow) >> 31;
        any |= key[i];
    }
    return borrow == 1 && any != 0;
}

/* The public key (65 bytes: 4, X, Y) of a private one (32 bytes); 0 when it isn't a key. */
int32_t pr_public(const uint8_t *key, uint8_t *pub) {
    if (!key_ok(key)) return 0;
    return br_ec_p256_m31.mulgen(pub, key, 32, BR_EC_secp256r1) == 65;
}

/* What `key` and the other side's public key have in common: the X of their product, as
   WebCrypto's deriveBits gives it. 0 when either isn't one (a point off the curve is refused). */
int32_t pr_agree(const uint8_t *key, const uint8_t *pub, uint8_t *out) {
    unsigned char p[65];
    if (!key_ok(key) || pub[0] != 4) return 0;
    memcpy(p, pub, 65);
    uint32_t ok = br_ec_p256_m31.mul(p, 65, key, 32, BR_EC_secp256r1);
    if (ok) memcpy(out, p + 1, 32);
    wipe(p, sizeof p);
    return ok != 0;
}

/* Whether `sig` (DER, as a passkey gives it) is `pub`'s ECDSA signature of a SHA-256 `hash`. */
int32_t pr_verify(const uint8_t *pub, const uint8_t *hash, const uint8_t *sig, int64_t n) {
    unsigned char q[65];
    if (n <= 0 || n > 80 || pub[0] != 4) return 0;
    memcpy(q, pub, 65);
    br_ec_public_key pk = {BR_EC_secp256r1, q, 65};
    return br_ecdsa_i31_vrfy_asn1(&br_ec_p256_m31, hash, 32, &pk, sig, (size_t)n) != 0;
}

static void gcm_start(br_aes_ct64_ctr_keys *aes, br_gcm_context *gc, const uint8_t *key, const uint8_t *nonce,
                      const uint8_t *aad, int64_t aad_n) {
    br_aes_ct64_ctr_init(aes, key, 32);
    br_gcm_init(gc, &aes->vtable, br_ghash_ctmul64);
    br_gcm_reset(gc, nonce, 12);
    if (aad_n > 0) br_gcm_aad_inject(gc, aad, (size_t)aad_n);
    br_gcm_flip(gc);
}

/* Seals `n` bytes at `data` in place, and puts the 16 bytes of the tag after them. */
void pr_seal(const uint8_t *key, const uint8_t *nonce, const uint8_t *aad, int64_t aad_n, uint8_t *data, int64_t n) {
    br_aes_ct64_ctr_keys aes;
    br_gcm_context gc;
    gcm_start(&aes, &gc, key, nonce, aad, aad_n);
    if (n > 0) br_gcm_run(&gc, 1, data, (size_t)n);
    br_gcm_get_tag(&gc, data + n);
    wipe(&aes, sizeof aes);
    wipe(&gc, sizeof gc);
}

/* Opens what `pr_seal` made, in place: `n` counts the tag. 0, with the bytes wiped, when it
   was changed or the key isn't the one. */
int32_t pr_open(const uint8_t *key, const uint8_t *nonce, const uint8_t *aad, int64_t aad_n, uint8_t *data, int64_t n) {
    if (n < 16) return 0;
    br_aes_ct64_ctr_keys aes;
    br_gcm_context gc;
    gcm_start(&aes, &gc, key, nonce, aad, aad_n);
    if (n > 16) br_gcm_run(&gc, 0, data, (size_t)(n - 16));
    int32_t ok = br_gcm_check_tag(&gc, data + n - 16) != 0;
    if (!ok) wipe(data, (size_t)n);
    wipe(&aes, sizeof aes);
    wipe(&gc, sizeof gc);
    return ok;
}

#ifndef __APPLE__
/* What only a Mac has: Touch ID (native/pilot_touch.m) AVFoundation (pilot_frames.m),
   the screen (pilot_view.m), WebKit (pilot_browser.m) and its sleep (pilot_awake.m). */
int32_t pr_owner_kind(void) {
    return 0;
}

void pr_awake(int32_t on) {
    (void)on;
}

int32_t pr_owner_ask(const char *reason) {
    (void)reason;
    return -1;
}

int32_t pr_video_frames(const char *path, const char *folder, int32_t most_n, int32_t side, double *at, double *seconds) {
    (void)path;
    (void)folder;
    (void)most_n;
    (void)side;
    (void)at;
    (void)seconds;
    return -1;
}

int32_t pr_owner_answer(void) {
    return 0;
}

void pr_owner_done(void) {
}

int32_t pw_start(int32_t side, int32_t fps, int32_t kbps) {
    (void)side;
    (void)fps;
    (void)kbps;
    return 0;
}

void pw_stop(void) {
}

int64_t pw_next(uint8_t *out, int64_t cap, int64_t *about) {
    (void)out;
    (void)cap;
    (void)about;
    return -1;
}

void pw_again(int32_t whole, int32_t kbps) {
    (void)whole;
    (void)kbps;
}

int32_t pb_serve(void) {
    return 1;
}
#endif
