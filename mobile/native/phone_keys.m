/* This phone's own keys, for app/keys.ios.uni, its only caller. Both are P-256 keys in the phone's Secure
   Enclave, which never gives out a private half: one agrees on the keys of each visit, and one signs only
   once the system recognized the phone's owner (Face ID, Touch ID or the passcode). The Mac that let the
   phone in is kept in the Keychain. All of it stays on this phone: in no backup, and with no other device.

   The simulator may have no Enclave: there, and only there, the keys are the Keychain's. Written without
   ARC, as the rest of Pilot's native part. */

#import <Foundation/Foundation.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <Security/Security.h>
#import <TargetConditionals.h>
#include <stdint.h>
#include <string.h>

static NSString *const SERVICE = @"Pilot for phones";

static NSData *tag_of(int face) {
    return [(face ? @"pilot.phone.face" : @"pilot.phone.line") dataUsingEncoding:NSUTF8StringEncoding];
}

static void say_why(char *why, int64_t cap, CFErrorRef e) {
    if (cap < 1) return;
    NSString *s = e ? [(NSError *)e localizedDescription] : @"no reason was given";
    strlcpy(why, s.UTF8String ?: "", (size_t)cap);
}

static NSDictionary *query(int face) {
    return @{(id)kSecClass: (id)kSecClassKey, (id)kSecAttrApplicationTag: tag_of(face), (id)kSecAttrKeyClass: (id)kSecAttrKeyClassPrivate};
}

/* The kept key, which the caller lets go. `context` carries the words of the system's prompt. */
static SecKeyRef kept_key(int face, LAContext *context) {
    NSMutableDictionary *q = [NSMutableDictionary dictionaryWithDictionary:query(face)];
    q[(id)kSecReturnRef] = @YES;
    if (context) q[(id)kSecUseAuthenticationContext] = context;
    CFTypeRef found = NULL;
    return SecItemCopyMatching((CFDictionaryRef)q, &found) == errSecSuccess ? (SecKeyRef)found : NULL;
}

/* Makes a key in place of the one before; 0 and why when it couldn't. */
static int make_key(int face, char *why, int64_t cap) {
    SecItemDelete((CFDictionaryRef)query(face));
    CFErrorRef e = NULL;
    SecAccessControlCreateFlags flags = kSecAccessControlPrivateKeyUsage | (face ? kSecAccessControlUserPresence : 0);
    SecAccessControlRef access = SecAccessControlCreateWithFlags(NULL, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, flags, &e);
    if (!access) {
        say_why(why, cap, e);
        if (e) CFRelease(e);
        return 0;
    }
    NSDictionary *how = @{
        (id)kSecAttrKeyType: (id)kSecAttrKeyTypeECSECPrimeRandom,
        (id)kSecAttrKeySizeInBits: @256,
        (id)kSecAttrTokenID: (id)kSecAttrTokenIDSecureEnclave,
        (id)kSecPrivateKeyAttrs: @{(id)kSecAttrIsPermanent: @YES, (id)kSecAttrApplicationTag: tag_of(face), (id)kSecAttrAccessControl: (id)access},
    };
    SecKeyRef key = SecKeyCreateRandomKey((CFDictionaryRef)how, &e);
#if TARGET_OS_SIMULATOR
    if (!key) {
        if (e) CFRelease(e);
        e = NULL;
        NSDictionary *soft = @{
            (id)kSecAttrKeyType: (id)kSecAttrKeyTypeECSECPrimeRandom,
            (id)kSecAttrKeySizeInBits: @256,
            (id)kSecPrivateKeyAttrs: @{(id)kSecAttrIsPermanent: @YES, (id)kSecAttrApplicationTag: tag_of(face), (id)kSecAttrAccessible: (id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly},
        };
        key = SecKeyCreateRandomKey((CFDictionaryRef)soft, &e);
        fprintf(stderr, "phone: the simulator has no Secure Enclave, so this key is the Keychain's\n");
    }
#endif
    CFRelease(access);
    if (!key) {
        say_why(why, cap, e);
        if (e) CFRelease(e);
        return 0;
    }
    CFRelease(key);
    return 1;
}

/* A key's public half: 4, X and Y. */
static int public_half(SecKeyRef key, uint8_t *out) {
    SecKeyRef open = SecKeyCopyPublicKey(key);
    if (!open) return 0;
    CFDataRef d = SecKeyCopyExternalRepresentation(open, NULL);
    CFRelease(open);
    int ok = d && CFDataGetLength(d) == 65;
    if (ok) memcpy(out, CFDataGetBytePtr(d), 65);
    if (d) CFRelease(d);
    return ok;
}

int32_t ph_key_make(uint8_t *out, char *why, int64_t cap) {
    @autoreleasepool {
        if (!make_key(0, why, cap)) return 0;
        SecKeyRef key = kept_key(0, nil);
        int ok = key && public_half(key, out);
        if (key) CFRelease(key);
        if (!ok) say_why(why, cap, NULL);
        return ok;
    }
}

/* What the lasting key and `other` (65 bytes) have in common: the X of their product, 32 bytes. */
int32_t ph_key_agree(const uint8_t *other, uint8_t *out) {
    @autoreleasepool {
        SecKeyRef key = kept_key(0, nil);
        if (!key) return 0;
        NSDictionary *what = @{(id)kSecAttrKeyType: (id)kSecAttrKeyTypeECSECPrimeRandom, (id)kSecAttrKeyClass: (id)kSecAttrKeyClassPublic};
        SecKeyRef theirs = SecKeyCreateWithData((CFDataRef)[NSData dataWithBytes:other length:65], (CFDictionaryRef)what, NULL);
        CFDataRef d = theirs ? SecKeyCopyKeyExchangeResult(key, kSecKeyAlgorithmECDHKeyExchangeStandard, theirs, (CFDictionaryRef)@{}, NULL) : NULL;
        int ok = d && CFDataGetLength(d) == 32;
        if (ok) memcpy(out, CFDataGetBytePtr(d), 32);
        if (d) CFRelease(d);
        if (theirs) CFRelease(theirs);
        CFRelease(key);
        return ok;
    }
}

/* Whether an error says that the owner said no, wasn't recognized, or was interrupted. */
static int is_no(NSError *e) {
    if ([e.domain isEqualToString:LAErrorDomain]) return e.code == LAErrorUserCancel || e.code == LAErrorAuthenticationFailed || e.code == LAErrorSystemCancel || e.code == LAErrorAppCancel || e.code == LAErrorUserFallback;
    return e.code == errSecUserCanceled || e.code == errSecAuthFailed;
}

/* Makes a key that signs for the phone's owner alone, and has them sign `ask` with it: the system asks for
   Face ID here. 1 when they did; 0 when they said no; -1 when the phone has no passcode; -2 for anything
   else, with why. Blocks, so never on the main thread. */
int32_t ph_key_confirm(const uint8_t *ask, int64_t n, const char *reason, uint8_t *open, uint8_t *sig, int64_t sig_cap, int64_t *sig_n, char *why, int64_t cap) {
    @autoreleasepool {
        LAContext *context = [[[LAContext alloc] init] autorelease];
        context.localizedReason = [NSString stringWithUTF8String:reason];
        NSError *none = nil;
        int can = [context canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&none];
#if TARGET_OS_SIMULATOR
        if (can) {
            /* A key of the Keychain's asks nobody, so the system is asked beside it. */
            dispatch_semaphore_t done = dispatch_semaphore_create(0);
            __block BOOL yes = NO;
            [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:context.localizedReason reply:^(BOOL ok, NSError *e) {
                (void)e;
                yes = ok;
                dispatch_semaphore_signal(done);
            }];
            dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
            dispatch_release(done);
            if (!yes) return 0;
        } else {
            fprintf(stderr, "phone: the simulator has no Face ID enrolled, so nobody was asked\n");
        }
#else
        if (!can) return -1;
#endif
        if (!make_key(1, why, cap)) return -2;
        SecKeyRef key = kept_key(1, context);
        if (!key || !public_half(key, open)) {
            if (key) CFRelease(key);
            say_why(why, cap, NULL);
            return -2;
        }
        CFErrorRef e = NULL;
        CFDataRef d = SecKeyCreateSignature(key, kSecKeyAlgorithmECDSASignatureMessageX962SHA256, (CFDataRef)[NSData dataWithBytes:ask length:(NSUInteger)n], &e);
        CFRelease(key);
        if (!d) {
            int no = e && is_no((NSError *)e);
            say_why(why, cap, e);
            if (e) CFRelease(e);
            return no ? 0 : -2;
        }
        *sig_n = CFDataGetLength(d);
        int fits = *sig_n <= sig_cap;
        if (fits) memcpy(sig, CFDataGetBytePtr(d), (size_t)*sig_n);
        CFRelease(d);
        return fits ? 1 : -2;
    }
}

/* Whether whoever holds the phone is its owner: 1 when the system recognized them, 0 when it didn't or they said
   no, -1 when there is no passcode and nothing can tell. Blocks, so never on the main thread. */
int32_t ph_owner(const char *reason) {
    @autoreleasepool {
        LAContext *context = [[[LAContext alloc] init] autorelease];
        NSError *none = nil;
        if (![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&none]) return -1;
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block BOOL yes = NO;
        [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:[NSString stringWithUTF8String:reason] reply:^(BOOL ok, NSError *e) {
            (void)e;
            yes = ok;
            dispatch_semaphore_signal(done);
        }];
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
        dispatch_release(done);
        return yes ? 1 : 0;
    }
}

// ---- The Mac that let this phone in.

static NSDictionary *item(void) {
    return @{(id)kSecClass: (id)kSecClassGenericPassword, (id)kSecAttrService: SERVICE, (id)kSecAttrAccount: @"mac"};
}

int32_t ph_keep(const uint8_t *data, int64_t n) {
    @autoreleasepool {
        SecItemDelete((CFDictionaryRef)item());
        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:item()];
        d[(id)kSecValueData] = [NSData dataWithBytes:data length:(NSUInteger)n];
        d[(id)kSecAttrAccessible] = (id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
        return SecItemAdd((CFDictionaryRef)d, NULL) == errSecSuccess;
    }
}

int64_t ph_kept(uint8_t *out, int64_t cap) {
    @autoreleasepool {
        NSMutableDictionary *q = [NSMutableDictionary dictionaryWithDictionary:item()];
        q[(id)kSecReturnData] = @YES;
        CFTypeRef d = NULL;
        if (SecItemCopyMatching((CFDictionaryRef)q, &d) != errSecSuccess || !d) return 0;
        int64_t n = CFDataGetLength((CFDataRef)d);
        if (n <= cap) memcpy(out, CFDataGetBytePtr((CFDataRef)d), (size_t)n);
        CFRelease(d);
        return n <= cap ? n : 0;
    }
}

void ph_forget(void) {
    @autoreleasepool {
        SecItemDelete((CFDictionaryRef)item());
        SecItemDelete((CFDictionaryRef)query(0));
        SecItemDelete((CFDictionaryRef)query(1));
    }
}
