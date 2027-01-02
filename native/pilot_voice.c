/* Pilot's voice, the native part: the microphone and the speaker, and the speech models, run
 * with sherpa-onnx in this process. Nothing here decides anything; `pilot/engine.uni` does,
 * a frame at a time, and calls these functions.
 *
 * sherpa-onnx is not linked: its library is downloaded with the models on first launch, and
 * opened with dlopen by `pv_load`, so Pilot builds and runs without it. Its header, vendored
 * in `native/sherpa-onnx` (Apache-2.0, from sherpa-onnx v1.13.8), gives the structs.
 *
 * The audio: 16 kHz mono from the microphone, in frames of 512 samples (32 ms, Silero's
 * window), kept in a ring until the engine takes them; and Kokoro's 24 kHz mono to the speaker,
 * from a queue of chunks, each with the number of the `say` it belongs to, so the engine knows
 * when each starts to sound and when it has been played to the end. On macOS both are Audio
 * Queues; elsewhere there is no device: `pv_feed` gives the microphone samples, and a thread
 * plays the speaker's queue to nowhere at real speed (for tests).
 */
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
#include "sherpa-onnx/c-api/c-api.h"

#ifdef __APPLE__
#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>
#include <CoreGraphics/CoreGraphics.h>
#include <Carbon/Carbon.h>
#include <ApplicationServices/ApplicationServices.h>
#include <dispatch/dispatch.h>
#include <libproc.h>
#include <mach/mach.h>
#include <sys/sysctl.h>
#endif

#define MIC_RATE 16000
#define FRAME 512
#define PREROLL 64
#define RING (MIC_RATE * 60)

/* ---- sherpa-onnx, opened at run time */

#define FN(name) static __typeof__(&name) p_##name
FN(SherpaOnnxCreateVoiceActivityDetector);
FN(SherpaOnnxDestroyVoiceActivityDetector);
FN(SherpaOnnxVoiceActivityDetectorAcceptWaveform);
FN(SherpaOnnxVoiceActivityDetectorDetected);
FN(SherpaOnnxVoiceActivityDetectorClear);
FN(SherpaOnnxVoiceActivityDetectorReset);
FN(SherpaOnnxCreateOfflineRecognizer);
FN(SherpaOnnxDestroyOfflineRecognizer);
FN(SherpaOnnxCreateOfflineStream);
FN(SherpaOnnxDestroyOfflineStream);
FN(SherpaOnnxAcceptWaveformOffline);
FN(SherpaOnnxOfflineStreamSetOption);
FN(SherpaOnnxDecodeOfflineStream);
FN(SherpaOnnxGetOfflineStreamResult);
FN(SherpaOnnxDestroyOfflineRecognizerResult);
FN(SherpaOnnxCreateOfflineTts);
FN(SherpaOnnxDestroyOfflineTts);
FN(SherpaOnnxOfflineTtsSampleRate);
FN(SherpaOnnxOfflineTtsNumSpeakers);
FN(SherpaOnnxOfflineTtsGenerate);
FN(SherpaOnnxDestroyOfflineTtsGeneratedAudio);
FN(SherpaOnnxCreateSpeakerEmbeddingExtractor);
FN(SherpaOnnxDestroySpeakerEmbeddingExtractor);
FN(SherpaOnnxSpeakerEmbeddingExtractorDim);
FN(SherpaOnnxSpeakerEmbeddingExtractorCreateStream);
FN(SherpaOnnxSpeakerEmbeddingExtractorIsReady);
FN(SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding);
FN(SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding);
FN(SherpaOnnxOnlineStreamAcceptWaveform);
FN(SherpaOnnxOnlineStreamInputFinished);
FN(SherpaOnnxDestroyOnlineStream);
FN(SherpaOnnxReadWave);
FN(SherpaOnnxFreeWave);
FN(SherpaOnnxGetVersionStr);
FN(SherpaOnnxCreateOnlineRecognizer);
FN(SherpaOnnxDestroyOnlineRecognizer);
FN(SherpaOnnxCreateOnlineStream);
FN(SherpaOnnxIsOnlineStreamReady);
FN(SherpaOnnxDecodeOnlineStream);
FN(SherpaOnnxGetOnlineStreamResult);
FN(SherpaOnnxDestroyOnlineRecognizerResult);

static void *lib;
static char error_text[512];

static void set_error(const char *fmt, const char *a) {
    snprintf(error_text, sizeof error_text, fmt, a ? a : "");
}

/* The last error, copied into `out`; its length. */
int64_t pv_error(char *out, int64_t cap) {
    int64_t n = (int64_t)strlen(error_text);
    if (n > cap) n = cap;
    memcpy(out, error_text, (size_t)n);
    return n;
}

/* ---- Giving memory back */

/* macOS's malloc keeps the large blocks it frees for reuse, and doesn't give them back to the
   system: a model is hundreds of them, so unloading Parakeet left 400 MB of its 490 with Pilot,
   and loading it again took more. With its large cache off, unloading gives all but a few MB
   back. malloc reads the switch only as the program starts, so it comes from Pilot.app's
   Info.plist (LSEnvironment in uni.toml), which macOS applies when it opens the app. (Pilot
   started itself again with it before; opened from /Applications, it then lost its place with
   macOS: its bundle id and its menu bar icon.) Read by then, it is taken out again here, so
   that the programs Pilot runs don't get it. Asking malloc to give memory back after an unload
   (malloc_zone_pressure_relief) gave none of it. */
#ifdef __APPLE__
__attribute__((constructor)) static void large_cache_read(void) {
    if (getenv("PILOT_MALLOC_SET")) {
        unsetenv("PILOT_MALLOC_SET");
        unsetenv("MallocLargeCache");
    }
}
#endif

/* How much memory Pilot takes, in bytes, as Activity Monitor and `footprint` count it. */
int64_t pv_footprint(void) {
#ifdef __APPLE__
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return (int64_t)info.phys_footprint;
#else
    long pages = 0, resident = 0;
    FILE *f = fopen("/proc/self/statm", "r");
    if (!f) return 0;
    if (fscanf(f, "%ld %ld", &pages, &resident) != 2) resident = 0;
    fclose(f);
    return (int64_t)resident * sysconf(_SC_PAGESIZE);
#endif
}

/* Every call into a model is counted while it runs, so that a quit can't pull the library out
   from under it. Pilot crashed when it was quit while a model loaded: `exit` ran onnxruntime's
   own clean-up (its table of operators, made when the first model loads) while the thread
   loading the model still read that table. `pv_quit`, as Pilot quits and before `exit`, lets no
   call start, waits for one that runs, and ends the program at once, without that clean-up, if
   it still runs. It runs again as `exit` begins, for a program that ends another way; but that
   comes after onnxruntime's own clean-up when the first model is still loading. */
static volatile int32_t in_model;
static volatile int32_t closing;

static int model_enter(void) {
    __atomic_add_fetch(&in_model, 1, __ATOMIC_SEQ_CST);
    if (__atomic_load_n(&closing, __ATOMIC_SEQ_CST)) {
        __atomic_sub_fetch(&in_model, 1, __ATOMIC_SEQ_CST);
        return 0;
    }
    return 1;
}

static void model_leave(void) {
    __atomic_sub_fetch(&in_model, 1, __ATOMIC_SEQ_CST);
}

void pv_quit(void) {
    __atomic_store_n(&closing, 1, __ATOMIC_SEQ_CST);
    for (int i = 0; i < 500 && __atomic_load_n(&in_model, __ATOMIC_SEQ_CST) > 0; i++) usleep(10000);
    if (__atomic_load_n(&in_model, __ATOMIC_SEQ_CST) > 0) {
        fflush(NULL);
        _exit(0);
    }
}

static void at_quit(void) {
    pv_quit();
}

#define LOAD(name)                                          \
    p_##name = (__typeof__(p_##name))dlsym(lib, #name);     \
    if (!p_##name) {                                        \
        set_error("sherpa-onnx has no %s", #name);          \
        return 0;                                           \
    }

/* Opens sherpa-onnx's C library at `path`; 1 when it and every function Pilot uses are there. */
int32_t pv_load(const char *path) {
    if (lib) return 1;
    lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!lib) {
        const char *e = dlerror();
        set_error("can't open sherpa-onnx: %s", e ? e : path);
        return 0;
    }
    atexit(at_quit);
    LOAD(SherpaOnnxCreateVoiceActivityDetector);
    LOAD(SherpaOnnxDestroyVoiceActivityDetector);
    LOAD(SherpaOnnxVoiceActivityDetectorAcceptWaveform);
    LOAD(SherpaOnnxVoiceActivityDetectorDetected);
    LOAD(SherpaOnnxVoiceActivityDetectorClear);
    LOAD(SherpaOnnxVoiceActivityDetectorReset);
    LOAD(SherpaOnnxCreateOfflineRecognizer);
    LOAD(SherpaOnnxDestroyOfflineRecognizer);
    LOAD(SherpaOnnxCreateOfflineStream);
    LOAD(SherpaOnnxDestroyOfflineStream);
    LOAD(SherpaOnnxAcceptWaveformOffline);
    LOAD(SherpaOnnxOfflineStreamSetOption);
    LOAD(SherpaOnnxDecodeOfflineStream);
    LOAD(SherpaOnnxGetOfflineStreamResult);
    LOAD(SherpaOnnxDestroyOfflineRecognizerResult);
    LOAD(SherpaOnnxCreateOfflineTts);
    LOAD(SherpaOnnxDestroyOfflineTts);
    LOAD(SherpaOnnxOfflineTtsSampleRate);
    LOAD(SherpaOnnxOfflineTtsNumSpeakers);
    LOAD(SherpaOnnxOfflineTtsGenerate);
    LOAD(SherpaOnnxDestroyOfflineTtsGeneratedAudio);
    LOAD(SherpaOnnxCreateSpeakerEmbeddingExtractor);
    LOAD(SherpaOnnxDestroySpeakerEmbeddingExtractor);
    LOAD(SherpaOnnxSpeakerEmbeddingExtractorDim);
    LOAD(SherpaOnnxSpeakerEmbeddingExtractorCreateStream);
    LOAD(SherpaOnnxSpeakerEmbeddingExtractorIsReady);
    LOAD(SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding);
    LOAD(SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding);
    LOAD(SherpaOnnxOnlineStreamAcceptWaveform);
    LOAD(SherpaOnnxOnlineStreamInputFinished);
    LOAD(SherpaOnnxDestroyOnlineStream);
    LOAD(SherpaOnnxReadWave);
    LOAD(SherpaOnnxFreeWave);
    LOAD(SherpaOnnxGetVersionStr);
    LOAD(SherpaOnnxCreateOnlineRecognizer);
    LOAD(SherpaOnnxDestroyOnlineRecognizer);
    LOAD(SherpaOnnxCreateOnlineStream);
    LOAD(SherpaOnnxIsOnlineStreamReady);
    LOAD(SherpaOnnxDecodeOnlineStream);
    LOAD(SherpaOnnxGetOnlineStreamResult);
    LOAD(SherpaOnnxDestroyOnlineRecognizerResult);
    return 1;
}

/* sherpa-onnx's version, such as "1.13.8"; its length. */
int64_t pv_version(char *out, int64_t cap) {
    if (!lib) return 0;
    const char *v = p_SherpaOnnxGetVersionStr();
    int64_t n = (int64_t)strlen(v);
    if (n > cap) n = cap;
    memcpy(out, v, (size_t)n);
    return n;
}

static double now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000.0 + t.tv_nsec / 1e6;
}

/* When Pilot last clicked or typed. Needed on every system: the tests ask for it. */
static volatile double own_input_at = -1e12;

/* Pilot is about to click, type or press keys itself: what follows isn't the user. */
void pv_own_input(void) {
    own_input_at = now_ms();
}

/* How long ago that was, in ms. */
double pv_own_ms(void) {
    return now_ms() - own_input_at;
}

/* Whether Pilot clicked or typed in the last few seconds. */
int32_t pv_just_did(void) {
    return pv_own_ms() < 5000;
}

static char *join(const char *dir, const char *name) {
    size_t n = strlen(dir) + strlen(name) + 2;
    char *p = malloc(n);
    snprintf(p, n, "%s/%s", dir, name);
    return p;
}

static int exists(const char *path) {
    return access(path, R_OK) == 0;
}

/* ---- The models */

static const SherpaOnnxVoiceActivityDetector *vad_turn, *vad_barge;
static const SherpaOnnxOfflineRecognizer *fast, *careful;
/* The streaming model (Nemotron), when it loaded: it hears the turn as it is said, a chunk at a
   time, in place of the fast model. */
static const SherpaOnnxOnlineRecognizer *live;
/* The turn, as the streaming model hears it: fed as the turn grows, and decoded as its chunks
   fill. `live_done` once the end has been asked for (silence fed, input finished); were the turn
   to go on after that, it is heard again from its start. */
static const SherpaOnnxOnlineStream *live_stream;
static int64_t live_fed;
static int live_done;
static int careful_takes_words;
static const SherpaOnnxOfflineTts *tts;
static int tts_rate = 24000;
static const SherpaOnnxSpeakerEmbeddingExtractor *speaker;

static const SherpaOnnxVoiceActivityDetector *make_vad(const char *model, float threshold) {
    SherpaOnnxVadModelConfig c;
    memset(&c, 0, sizeof c);
    c.silero_vad.model = model;
    c.silero_vad.threshold = threshold;
    /* The engine counts frames itself: these only keep sherpa's own smoothing short, so that
       `Detected` follows each 32 ms frame. */
    c.silero_vad.min_silence_duration = 0.03f;
    c.silero_vad.min_speech_duration = 0.0f;
    c.silero_vad.max_speech_duration = 600.0f;
    c.silero_vad.window_size = FRAME;
    c.sample_rate = MIC_RATE;
    c.num_threads = 1;
    c.provider = "cpu";
    return p_SherpaOnnxCreateVoiceActivityDetector(&c, 30.0f);
}

/* Silero, twice: one decides when the user speaks (`threshold`), the other, surer, whether
   they speak over Pilot (`barge`). */
int32_t pv_vad(const char *model, double threshold, double barge) {
    if (!lib) return 0;
    if (vad_turn && vad_barge) return 1;
    if (!exists(model)) {
        set_error("there is no %s", model);
        return 0;
    }
    if (!model_enter()) return 0;
    if (!vad_turn) vad_turn = make_vad(model, (float)threshold);
    if (!vad_barge) vad_barge = make_vad(model, (float)barge);
    model_leave();
    if (!vad_turn || !vad_barge) {
        set_error("Silero didn't load from %s", model);
        return 0;
    }
    return 1;
}

/* The fast model, for the words as they are said: Parakeet (NeMo TDT), from its folder. */
int32_t pv_fast(const char *dir, int32_t threads) {
    if (!lib) return 0;
    if (fast) return 1;
    if (!model_enter()) return 0;
    SherpaOnnxOfflineRecognizerConfig c;
    memset(&c, 0, sizeof c);
    char *enc = join(dir, "encoder.int8.onnx"), *dec = join(dir, "decoder.int8.onnx"),
         *joi = join(dir, "joiner.int8.onnx"), *tok = join(dir, "tokens.txt");
    c.feat_config.sample_rate = MIC_RATE;
    c.feat_config.feature_dim = 80;
    c.decoding_method = "greedy_search";
    c.model_config.transducer.encoder = enc;
    c.model_config.transducer.decoder = dec;
    c.model_config.transducer.joiner = joi;
    c.model_config.tokens = tok;
    c.model_config.model_type = "nemo_transducer";
    c.model_config.num_threads = threads;
    c.model_config.provider = "cpu";
    if (exists(enc)) fast = p_SherpaOnnxCreateOfflineRecognizer(&c);
    else set_error("there is no %s", enc);
    model_leave();
    int there = exists(enc);
    free(enc);
    free(dec);
    free(joi);
    free(tok);
    if (!fast) {
        if (!there) return 0;
        set_error("Parakeet didn't load from %s", dir);
        return 0;
    }
    return 1;
}

/* The streaming model, for the words as they are said: NVIDIA's Nemotron Speech Streaming
   (cache-aware FastConformer, RNN-T), from sherpa-onnx's folder for it, whose name gives its
   chunk ("...-560ms-int8-..."). Each turn is fed to it frame by frame and decoded a chunk at a
   time as the chunks fill, so the words so far are there to read at any moment, at no cost. */
static double live_pad_s = 0.86;

int32_t pv_live(const char *dir, int32_t threads) {
    if (!lib) return 0;
    if (live) return 1;
    if (!model_enter()) return 0;
    SherpaOnnxOnlineRecognizerConfig c;
    memset(&c, 0, sizeof c);
    char *enc = join(dir, "encoder.int8.onnx"), *dec = join(dir, "decoder.int8.onnx"),
         *joi = join(dir, "joiner.int8.onnx"), *tok = join(dir, "tokens.txt");
    c.feat_config.sample_rate = MIC_RATE;
    c.feat_config.feature_dim = 80;
    c.decoding_method = "greedy_search";
    c.model_config.transducer.encoder = enc;
    c.model_config.transducer.decoder = dec;
    c.model_config.transducer.joiner = joi;
    c.model_config.tokens = tok;
    c.model_config.num_threads = threads;
    c.model_config.provider = "cpu";
    c.enable_endpoint = 0;
    if (exists(enc)) live = p_SherpaOnnxCreateOnlineRecognizer(&c);
    else set_error("there is no %s", enc);
    model_leave();
    int there = exists(enc);
    free(enc);
    free(dec);
    free(joi);
    free(tok);
    if (!live) {
        if (!there) return 0;
        set_error("Nemotron didn't load from %s", dir);
        return 0;
    }
    /* The end of a turn is heard once silence is fed after it: a chunk and 0.3 s more (with
       0.3 s alone, a 560 ms model gave "main mess" for "main messages"). */
    const char *ms = strstr(dir, "ms-");
    if (ms) {
        const char *d = ms;
        while (d > dir && d[-1] >= '0' && d[-1] <= '9') d--;
        int chunk = atoi(d);
        if (chunk > 0) live_pad_s = chunk / 1000.0 + 0.3;
    }
    return 1;
}

/* The careful model, for the whole turn, told the names to expect: Qwen3-ASR, from its folder. */
int32_t pv_careful(const char *dir, int32_t threads) {
    if (!lib) return 0;
    if (careful) return 1;
    if (!model_enter()) return 0;
    SherpaOnnxOfflineRecognizerConfig c;
    memset(&c, 0, sizeof c);
    char *front = join(dir, "conv_frontend.onnx"), *enc = join(dir, "encoder.int8.onnx"),
         *dec = join(dir, "decoder.int8.onnx"), *tok = join(dir, "tokenizer");
    c.decoding_method = "greedy_search";
    c.model_config.qwen3_asr.conv_frontend = front;
    c.model_config.qwen3_asr.encoder = enc;
    c.model_config.qwen3_asr.decoder = dec;
    c.model_config.qwen3_asr.tokenizer = tok;
    c.model_config.qwen3_asr.max_total_len = 512;
    c.model_config.qwen3_asr.max_new_tokens = 128;
    c.model_config.qwen3_asr.temperature = 1e-6f;
    c.model_config.qwen3_asr.top_p = 0.8f;
    c.model_config.qwen3_asr.seed = 42;
    c.model_config.qwen3_asr.hotwords = "";
    c.model_config.num_threads = threads;
    c.model_config.provider = "cpu";
    if (exists(enc)) careful = p_SherpaOnnxCreateOfflineRecognizer(&c);
    else set_error("there is no %s", enc);
    model_leave();
    int there = exists(enc);
    free(front);
    free(enc);
    free(dec);
    free(tok);
    if (!careful) {
        if (!there) return 0;
        set_error("Qwen3-ASR didn't load from %s", dir);
        return 0;
    }
    careful_takes_words = 1;
    return 1;
}

/* Kokoro, from its folder (sherpa-onnx's kokoro-multi-lang-v1_0, or the int8 one); the number of
 * voices. */
static pthread_mutex_t tts_lock = PTHREAD_MUTEX_INITIALIZER;

int32_t pv_tts(const char *dir, const char *lexicon_name, int32_t threads) {
    if (!lib) return 0;
    if (tts) return p_SherpaOnnxOfflineTtsNumSpeakers(tts);
    if (!model_enter()) return 0;
    SherpaOnnxOfflineTtsConfig c;
    memset(&c, 0, sizeof c);
    char *model = join(dir, "model.onnx"), *voices = join(dir, "voices.bin"),
         *tokens = join(dir, "tokens.txt"), *data = join(dir, "espeak-ng-data"),
         *lexicon = join(dir, lexicon_name), *dict = join(dir, "dict");
    if (!exists(model)) {
        free(model);
        model = join(dir, "model.int8.onnx");
    }
    c.model.kokoro.model = model;
    c.model.kokoro.voices = voices;
    c.model.kokoro.tokens = tokens;
    c.model.kokoro.data_dir = data;
    c.model.kokoro.lexicon = lexicon;
    c.model.kokoro.dict_dir = dict;
    c.model.kokoro.length_scale = 1.0f;
    c.model.num_threads = threads;
    c.model.provider = "cpu";
    c.max_num_sentences = 1;
    const SherpaOnnxOfflineTts *made = NULL;
    if (exists(model)) made = p_SherpaOnnxCreateOfflineTts(&c);
    else set_error("there is no %s", model);
    model_leave();
    int there = exists(model);
    pthread_mutex_lock(&tts_lock);
    tts = made;
    pthread_mutex_unlock(&tts_lock);
    free(model);
    free(voices);
    free(tokens);
    free(data);
    free(lexicon);
    free(dict);
    if (!tts) {
        if (there) set_error("Kokoro didn't load from %s", dir);
        return 0;
    }
    tts_rate = p_SherpaOnnxOfflineTtsSampleRate(tts);
    return p_SherpaOnnxOfflineTtsNumSpeakers(tts);
}

/* CAM++, the model that tells voices apart; the length of its embeddings. */
int32_t pv_speaker(const char *model, int32_t threads) {
    if (!lib) return 0;
    if (!exists(model)) {
        set_error("there is no %s", model);
        return 0;
    }
    if (speaker) return p_SherpaOnnxSpeakerEmbeddingExtractorDim(speaker);
    if (!model_enter()) return 0;
    SherpaOnnxSpeakerEmbeddingExtractorConfig c;
    memset(&c, 0, sizeof c);
    c.model = model;
    c.num_threads = threads;
    c.provider = "cpu";
    speaker = p_SherpaOnnxCreateSpeakerEmbeddingExtractor(&c);
    model_leave();
    if (!speaker) {
        set_error("the voice model didn't load from %s", model);
        return 0;
    }
    return p_SherpaOnnxSpeakerEmbeddingExtractorDim(speaker);
}

/* Makes a first sentence with Kokoro, not played: its first is slower than the rest, and the
   first reply shouldn't be. */
void pv_warm(void) {
    pthread_mutex_lock(&tts_lock);
    if (tts && model_enter()) {
        const SherpaOnnxGeneratedAudio *a = p_SherpaOnnxOfflineTtsGenerate(tts, "Ready.", 3, 1.0f);
        if (a) p_SherpaOnnxDestroyOfflineTtsGeneratedAudio(a);
        model_leave();
    }
    pthread_mutex_unlock(&tts_lock);
}

/* Which model `pv_unload` and `pv_loaded` mean. */
enum { PV_VAD = 1, PV_WORDS = 2, PV_CAREFUL = 3, PV_TTS = 4, PV_SPEAKER = 5 };

/* Unloads a model (`PV_VAD` to `PV_SPEAKER`; `PV_WORDS` is Parakeet and Nemotron), giving its
   memory back; the `pv_` function that loaded it loads it again. Called from the engine's thread,
   which is the only one to use the hearing models; Kokoro is waited for if it is making a
   sentence. */
void pv_unload(int32_t which) {
    if (!lib || !model_enter()) return;
    if (which == PV_VAD) {
        if (vad_turn) p_SherpaOnnxDestroyVoiceActivityDetector(vad_turn);
        if (vad_barge) p_SherpaOnnxDestroyVoiceActivityDetector(vad_barge);
        vad_turn = vad_barge = NULL;
    } else if (which == PV_WORDS) {
        if (live_stream) p_SherpaOnnxDestroyOnlineStream(live_stream);
        live_stream = NULL;
        live_done = 0;
        if (live) p_SherpaOnnxDestroyOnlineRecognizer(live);
        if (fast) p_SherpaOnnxDestroyOfflineRecognizer(fast);
        live = NULL;
        fast = NULL;
    } else if (which == PV_CAREFUL) {
        if (careful) p_SherpaOnnxDestroyOfflineRecognizer(careful);
        careful = NULL;
        careful_takes_words = 0;
    } else if (which == PV_TTS) {
        pthread_mutex_lock(&tts_lock);
        if (tts) p_SherpaOnnxDestroyOfflineTts(tts);
        tts = NULL;
        pthread_mutex_unlock(&tts_lock);
    } else if (which == PV_SPEAKER) {
        if (speaker) p_SherpaOnnxDestroySpeakerEmbeddingExtractor(speaker);
        speaker = NULL;
    }
    model_leave();
}

/* Whether a model (as for `pv_unload`) is loaded. */
int32_t pv_loaded(int32_t which) {
    if (which == PV_VAD) return vad_turn != NULL;
    if (which == PV_WORDS) return fast != NULL || live != NULL;
    if (which == PV_CAREFUL) return careful != NULL;
    if (which == PV_TTS) return tts != NULL;
    if (which == PV_SPEAKER) return speaker != NULL;
    return 0;
}

/* ---- The microphone: a ring of samples, written by the device, read a frame at a time */

static pthread_mutex_t mic_lock = PTHREAD_MUTEX_INITIALIZER;
static float *ring;
static int64_t ring_in, ring_out; /* samples written and read, ever */
static int mic_on;

static void mic_put(const float *s, int64_t n) {
    pthread_mutex_lock(&mic_lock);
    if (!ring) ring = calloc(RING, sizeof(float));
    for (int64_t i = 0; i < n; i++) ring[(ring_in + i) % RING] = s[i];
    ring_in += n;
    /* Fallen behind by more than the ring: the oldest is lost. */
    if (ring_in - ring_out > RING) ring_out = ring_in - RING;
    pthread_mutex_unlock(&mic_lock);
}

/* The frame being looked at, the frames before it (for the start of a turn), and the turn. */
/* A recording mixed into what the microphone hears, as it is heard, in real time: a voice in
   the room as it is after echo cancelling, for checking how Pilot is spoken over
   (`--barge-check`) while the speakers and the microphone run for real. */
static pthread_mutex_t mix_lock = PTHREAD_MUTEX_INITIALIZER;
static float *mix;
static int64_t mix_n, mix_at;

static void mix_in(float *s, int64_t n) {
    pthread_mutex_lock(&mix_lock);
    int64_t was = mix_at;
    for (int64_t i = 0; i < n && mix_at < mix_n; i++) s[i] += mix[mix_at++];
    if (getenv("PILOT_MIX_TRACE") && mix_at != was && (was == 0 || mix_at == mix_n)) fprintf(stderr, "mix %s %.0f\n", was == 0 ? "start" : "end", now_ms());
    pthread_mutex_unlock(&mix_lock);
}

static void start_inject_watch(void);
int64_t pv_mix_wav(const char *path);

static float frame[FRAME];
static float history[PREROLL][FRAME];
static int64_t frames_seen;
static float *turn;
static int64_t turn_len, turn_cap;

static double level(const float *s, int n) {
    double sum = 0;
    for (int i = 0; i < n; i++) sum += (double)s[i] * s[i];
    return n ? sqrt(sum / n) : 0.0;
}

/* Takes the next frame from the microphone and gives it to Silero. Returns 0 when no frame is
   waiting; else 1, plus 2 when it is speech, plus 4 when it is surely speech (for talking over
   Pilot). `rms` gets its level. */
int32_t pv_frame(double *rms) {
    pthread_mutex_lock(&mic_lock);
    if (!ring || ring_in - ring_out < FRAME) {
        pthread_mutex_unlock(&mic_lock);
        return 0;
    }
    for (int i = 0; i < FRAME; i++) frame[i] = ring[(ring_out + i) % RING];
    ring_out += FRAME;
    int64_t waiting = (ring_in - ring_out) / FRAME;
    pthread_mutex_unlock(&mic_lock);
    if (getenv("PILOT_MIX_TRACE") && frames_seen % 31 == 0) fprintf(stderr, "frames waiting %lld at %.0f\n", (long long)waiting, now_ms());
    memcpy(history[frames_seen % PREROLL], frame, sizeof frame);
    frames_seen++;
    *rms = level(frame, FRAME);
    int32_t out = 1;
    if (!model_enter()) return out;
    if (vad_turn) {
        p_SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad_turn, frame, FRAME);
        if (p_SherpaOnnxVoiceActivityDetectorDetected(vad_turn)) out |= 2;
        p_SherpaOnnxVoiceActivityDetectorClear(vad_turn);
    }
    {
        static int was_speech;
        int is = (out & 2) != 0;
        if (getenv("PILOT_MIX_TRACE") && is != was_speech) fprintf(stderr, "speech %s at %.0f (level %.4f)\n", is ? "on" : "off", now_ms(), *rms);
        was_speech = is;
    }
    if (vad_barge) {
        p_SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad_barge, frame, FRAME);
        if (p_SherpaOnnxVoiceActivityDetectorDetected(vad_barge)) out |= 4;
        p_SherpaOnnxVoiceActivityDetectorClear(vad_barge);
    }
    model_leave();
    return out;
}

static void turn_add(const float *s, int64_t n) {
    if (turn_len + n > turn_cap) {
        turn_cap = (turn_len + n) * 2 + MIC_RATE;
        turn = realloc(turn, (size_t)turn_cap * sizeof(float));
    }
    memcpy(turn + turn_len, s, (size_t)n * sizeof(float));
    turn_len += n;
}

/* The careful model was asked since the turn last grew: a fast transcript asked for now is a
   stand-in for the careful one, so it is the whole turn's, with its end heard. */
static int careful_asked;

static void live_decode(void) {
    while (p_SherpaOnnxIsOnlineStreamReady(live, live_stream)) {
        p_SherpaOnnxDecodeOnlineStream(live, live_stream);
    }
}

static void live_catch_up(void) {
    if (!live) return;
    if (!live_stream || live_done) {
        if (live_stream) p_SherpaOnnxDestroyOnlineStream(live_stream);
        live_stream = p_SherpaOnnxCreateOnlineStream(live);
        live_fed = 0;
        live_done = 0;
        if (!live_stream) return;
        /* A chunk of silence first: Nemotron dropped the first words of speech that starts its
           stream ("Open Slack and..." came out "Slack and..."). */
        int32_t lead = (int32_t)(MIC_RATE * 56 / 100);
        float *quiet = calloc((size_t)lead, sizeof(float));
        p_SherpaOnnxOnlineStreamAcceptWaveform(live_stream, MIC_RATE, quiet, lead);
        free(quiet);
    }
    if (turn_len > live_fed) {
        p_SherpaOnnxOnlineStreamAcceptWaveform(live_stream, MIC_RATE, turn + live_fed,
                                               (int32_t)(turn_len - live_fed));
        live_fed = turn_len;
        live_decode();
    }
}

/* The words so far, or, with `end`, the whole turn's (silence fed after it to hear its end). */
static int64_t live_text(int end, char *out, int64_t cap) {
    live_catch_up();
    if (!live_stream) {
        set_error("%sNemotron couldn't start a stream", "");
        return -1;
    }
    if (end && !live_done) {
        int32_t n = (int32_t)(live_pad_s * MIC_RATE);
        float *pad = calloc((size_t)n, sizeof(float));
        p_SherpaOnnxOnlineStreamAcceptWaveform(live_stream, MIC_RATE, pad, n);
        free(pad);
        p_SherpaOnnxOnlineStreamInputFinished(live_stream);
        live_decode();
        live_done = 1;
    }
    const SherpaOnnxOnlineRecognizerResult *res = p_SherpaOnnxGetOnlineStreamResult(live, live_stream);
    int64_t n = 0;
    if (res && res->text) {
        n = (int64_t)strlen(res->text);
        if (n > cap) n = cap;
        memcpy(out, res->text, (size_t)n);
    }
    if (res) p_SherpaOnnxDestroyOnlineRecognizerResult(res);
    return n;
}

/* Starts a turn with the frames before this one (`preroll` of them, at most 16) and this one. */
void pv_turn_start(int32_t preroll) {
    turn_len = 0;
    if (preroll > PREROLL) preroll = PREROLL;
    int64_t have = frames_seen - 1;
    if (preroll > have) preroll = (int32_t)have;
    for (int64_t i = frames_seen - 1 - preroll; i < frames_seen - 1; i++) {
        if (i >= 0) turn_add(history[i % PREROLL], FRAME);
    }
    turn_add(frame, FRAME);
    careful_asked = 0;
    if (live && model_enter()) {
        if (live_stream) p_SherpaOnnxDestroyOnlineStream(live_stream);
        live_stream = NULL;
        live_catch_up();
        model_leave();
    }
}

/* Adds this frame to the turn. */
void pv_turn_add(void) {
    turn_add(frame, FRAME);
    careful_asked = 0;
    /* After the end was asked for, the turn is heard again only if its words are asked for. */
    if (!live_done && live && model_enter()) {
        live_catch_up();
        model_leave();
    }
}

int64_t pv_turn_samples(void) {
    return turn_len;
}

/* Saves the turn as a WAV, to hear what was heard. */
int32_t pv_turn_save(const char *path) {
    FILE *f = fopen(path, "wb");
    if (!f) return 0;
    int32_t bytes = (int32_t)(turn_len * 2);
    int32_t rate = MIC_RATE, byte_rate = MIC_RATE * 2, sub = 16, fmt = 1 | (1 << 16);
    int32_t chunk = 36 + bytes, align = 2 | (16 << 16);
    fwrite("RIFF", 1, 4, f);
    fwrite(&chunk, 4, 1, f);
    fwrite("WAVEfmt ", 1, 8, f);
    fwrite(&sub, 4, 1, f);
    fwrite(&fmt, 4, 1, f);
    fwrite(&rate, 4, 1, f);
    fwrite(&byte_rate, 4, 1, f);
    fwrite(&align, 4, 1, f);
    fwrite("data", 1, 4, f);
    fwrite(&bytes, 4, 1, f);
    for (int64_t i = 0; i < turn_len; i++) {
        float v = turn[i] < -1 ? -1 : turn[i] > 1 ? 1 : turn[i];
        int16_t s = (int16_t)(v * 32767);
        fwrite(&s, 2, 1, f);
    }
    fclose(f);
    return 1;
}

/* The language the careful model writes, as Qwen3-ASR names it ("English"); empty to let it
   guess. */
static char careful_language[64] = "English";

void pv_language(const char *name) {
    snprintf(careful_language, sizeof careful_language, "%s", name ? name : "");
}

/* What was said in the turn, into `out` (UTF-8); its length, or -1 when the model failed.
   `which` is 0 for the fast model, 1 for the careful one, which is given `words`, the names to
   expect, joined with commas. */
static int64_t transcribe_now(int32_t which, const char *words, char *out, int64_t cap) {
    if (live && !(which == 1 && careful)) {
        /* Nemotron: the words so far while the user speaks; the whole turn when it stands in
           for the careful model (not loaded, or asked just before and failed). */
        if (turn_len < MIC_RATE / 5) return 0;
        int end = which == 1 || careful_asked;
        return live_text(end, out, cap);
    }
    if (which == 1) careful_asked = 1;
    const SherpaOnnxOfflineRecognizer *r = which == 1 && careful ? careful : fast;
    if (!r) r = careful;
    if (!r) {
        set_error("%sno speech model is loaded", "");
        return -1;
    }
    if (turn_len < MIC_RATE / 5) return 0;
    const SherpaOnnxOfflineStream *s = p_SherpaOnnxCreateOfflineStream(r);
    if (!s) return -1;
    if (r == careful && careful_takes_words && words && words[0]) {
        p_SherpaOnnxOfflineStreamSetOption(s, "hotwords", words);
    }
    /* Held to one language, Qwen3-ASR doesn't write a short English word in Chinese
       ("hey" as 嘿), which it does about one time in five when left to guess. */
    if (r == careful && careful_language[0]) {
        p_SherpaOnnxOfflineStreamSetOption(s, "language", careful_language);
    }
    p_SherpaOnnxAcceptWaveformOffline(s, MIC_RATE, turn, (int32_t)turn_len);
    p_SherpaOnnxDecodeOfflineStream(r, s);
    const SherpaOnnxOfflineRecognizerResult *res = p_SherpaOnnxGetOfflineStreamResult(s);
    int64_t n = 0;
    if (res && res->text) {
        n = (int64_t)strlen(res->text);
        if (n > cap) n = cap;
        memcpy(out, res->text, (size_t)n);
    }
    if (res) p_SherpaOnnxDestroyOfflineRecognizerResult(res);
    p_SherpaOnnxDestroyOfflineStream(s);
    return n;
}

int64_t pv_transcribe(int32_t which, const char *words, char *out, int64_t cap) {
    if (!model_enter()) {
        set_error("%sPilot is quitting", "");
        return -1;
    }
    int64_t n = transcribe_now(which, words, out, cap);
    model_leave();
    return n;
}

static int32_t embed_now(double *out, int32_t cap);

/* The turn's voice as an embedding, into `out`; its length, or 0 when the turn is too short or
   the model isn't loaded. */
int32_t pv_embed(double *out, int32_t cap) {
    if (!model_enter()) return 0;
    int32_t n = embed_now(out, cap);
    model_leave();
    return n;
}

static int32_t embed_now(double *out, int32_t cap) {
    if (!speaker || turn_len < MIC_RATE / 2) return 0;
    const SherpaOnnxOnlineStream *s = p_SherpaOnnxSpeakerEmbeddingExtractorCreateStream(speaker);
    if (!s) return 0;
    p_SherpaOnnxOnlineStreamAcceptWaveform(s, MIC_RATE, turn, (int32_t)turn_len);
    p_SherpaOnnxOnlineStreamInputFinished(s);
    int32_t n = 0;
    if (p_SherpaOnnxSpeakerEmbeddingExtractorIsReady(speaker, s)) {
        const float *e = p_SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding(speaker, s);
        if (e) {
            n = p_SherpaOnnxSpeakerEmbeddingExtractorDim(speaker);
            if (n > cap) n = cap;
            for (int32_t i = 0; i < n; i++) out[i] = e[i];
            p_SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding(e);
        }
    }
    p_SherpaOnnxDestroyOnlineStream(s);
    return n;
}

/* ---- The speaker: chunks of sound, played in order */

typedef struct Chunk {
    int64_t id;
    float *samples;
    int64_t n, at;
    int first, last;
    struct Chunk *next;
} Chunk;

static pthread_mutex_t out_lock = PTHREAD_MUTEX_INITIALIZER;
static Chunk *head, *tail;
static double playing_since = -1;
/* What has happened to the chunks, for the engine: 1 sound, 2 said, with the say's number. */
#define EVENTS 256
static int32_t ev_kind[EVENTS];
static int64_t ev_id[EVENTS];
static int64_t ev_in, ev_out;

static void event(int32_t kind, int64_t id) {
    if (id < 0) return;
    if (ev_in - ev_out >= EVENTS) ev_out++;
    ev_kind[ev_in % EVENTS] = kind;
    ev_id[ev_in % EVENTS] = id;
    ev_in++;
}

/* How loud Pilot plays its voice: 1, or lower while someone may be starting to speak over it
   (`pv_duck`), reached smoothly so the change makes no click. */
static float gain_now = 1.0f, gain_want = 1.0f;

/* Lowers Pilot's voice at once (`on`), for speech over it that may be the user's, until it is
   known to be (a hush) or not (back up). */
void pv_duck(int32_t on) {
    pthread_mutex_lock(&out_lock);
    gain_want = on ? 0.25f : 1.0f;
    pthread_mutex_unlock(&out_lock);
}

/* Fills `out` with the next `n` samples of the queue, and silence after; called by the device. */
static void fill(float *out, int64_t n) {
    int64_t filled = 0;
    pthread_mutex_lock(&out_lock);
    while (filled < n && head) {
        Chunk *c = head;
        if (c->first) {
            event(1, c->id);
            c->first = 0;
        }
        /* Any chunk of a say sounding is Pilot speaking, not only its first: the queue can run
           dry between two sentences, and the next must count as speaking again. */
        if (playing_since < 0 && c->id >= 0) playing_since = now_ms();
        int64_t take = c->n - c->at;
        if (take > n - filled) take = n - filled;
        memcpy(out + filled, c->samples + c->at, (size_t)take * sizeof(float));
        filled += take;
        c->at += take;
        if (c->at >= c->n) {
            head = c->next;
            if (!head) tail = NULL;
            if (c->last) event(2, c->id);
            free(c->samples);
            free(c);
        }
    }
    if (!head) playing_since = -1;
    /* About 10 ms to go from one gain to the other. */
    const float step = 100.0f / (float)tts_rate;
    for (int64_t i = 0; i < filled; i++) {
        if (gain_now < gain_want) gain_now = fminf(gain_want, gain_now + step);
        else if (gain_now > gain_want) gain_now = fmaxf(gain_want, gain_now - step);
        out[i] *= gain_now;
    }
    pthread_mutex_unlock(&out_lock);
    for (int64_t i = filled; i < n; i++) out[i] = 0;
}

static void queue_samples(int64_t id, const float *s, int64_t n, int first, int last) {
    Chunk *c = calloc(1, sizeof *c);
    c->id = id;
    c->n = n > 0 ? n : 1;
    c->samples = calloc((size_t)c->n, sizeof(float));
    if (n > 0) memcpy(c->samples, s, (size_t)n * sizeof(float));
    c->first = first;
    c->last = last;
    pthread_mutex_lock(&out_lock);
    if (tail) tail->next = c;
    else head = c;
    tail = c;
    pthread_mutex_unlock(&out_lock);
}

/* Says `text` with Kokoro in voice `voice` at `speed`, and queues it, as part of say `id`
   (`first` and `last` say whether it starts or ends it). The milliseconds it took to make, or
   -1 when Kokoro failed (an empty chunk is queued then, so the say still ends). */
/* Sentences are made into sound on a thread of their own, in order, so that the engine goes
   on hearing the microphone while Kokoro works (a sentence takes it a second or two on a CPU),
   and the next sentence is made while this one plays. A hush drops those not yet made, and one
   being made when it came is dropped once it is. */
typedef struct Say {
    char *text;
    int32_t voice;
    double speed;
    int64_t id;
    int first, last;
    long round;
    struct Say *next;
} Say;

static pthread_mutex_t say_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t say_ready = PTHREAD_COND_INITIALIZER;
static Say *say_head, *say_tail;
static long say_round; /* raised by each hush */
static int say_making;  /* a sentence is being made now */
static int say_thread_on;

static void *say_worker(void *unused) {
    (void)unused;
    for (;;) {
        pthread_mutex_lock(&say_lock);
        while (!say_head) pthread_cond_wait(&say_ready, &say_lock);
        Say *s = say_head;
        say_head = s->next;
        if (!say_head) say_tail = NULL;
        int wanted = s->round == say_round;
        say_making = wanted;
        pthread_mutex_unlock(&say_lock);
        if (wanted) {
            const SherpaOnnxGeneratedAudio *a = NULL;
            /* Held while Kokoro makes it, so that it isn't unloaded under it. */
            pthread_mutex_lock(&tts_lock);
            if (tts && s->text[0] && model_enter()) {
                a = p_SherpaOnnxOfflineTtsGenerate(tts, s->text, s->voice, (float)s->speed);
                model_leave();
            }
            pthread_mutex_unlock(&tts_lock);
            pthread_mutex_lock(&say_lock);
            /* Queued under say_lock, so a hush can't come between the check and the queueing. */
            if (s->round == say_round) {
                if (a) queue_samples(s->id, a->samples, a->n, s->first, s->last);
                else queue_samples(s->id, NULL, 0, s->first, s->last);
            }
            say_making = 0;
            pthread_mutex_unlock(&say_lock);
            if (a && model_enter()) {
                p_SherpaOnnxDestroyOfflineTtsGeneratedAudio(a);
                model_leave();
            }
        }
        free(s->text);
        free(s);
    }
    return NULL;
}

/* Drops the sentences still to be made and waits, up to three seconds, for the one being made:
   before the program ends, so that nothing is in a model then. */
void pv_shutdown(void) {
    pthread_mutex_lock(&say_lock);
    say_round++;
    while (say_head) {
        Say *s = say_head;
        say_head = s->next;
        free(s->text);
        free(s);
    }
    say_tail = NULL;
    pthread_mutex_unlock(&say_lock);
    for (int i = 0; i < 300; i++) {
        pthread_mutex_lock(&say_lock);
        int busy = say_making;
        pthread_mutex_unlock(&say_lock);
        if (!busy) break;
        usleep(10000);
    }
}

/* Says `text` with Kokoro in voice `voice` at `speed`, as part of say `id` (`first` and `last`
   say whether it starts or ends it): queued to be made into sound and played, at once. 0, or
   -1 when Kokoro isn't loaded. */
double pv_say(const char *text, int32_t voice, double speed, int64_t id, int32_t first, int32_t last) {
    if (!tts) {
        queue_samples(id, NULL, 0, first, last);
        set_error("%sKokoro isn't loaded", "");
        return -1;
    }
    Say *s = calloc(1, sizeof *s);
    s->text = strdup(text ? text : "");
    s->voice = voice;
    s->speed = speed;
    s->id = id;
    s->first = first;
    s->last = last;
    pthread_mutex_lock(&say_lock);
    if (!say_thread_on) {
        pthread_t t;
        say_thread_on = pthread_create(&t, NULL, say_worker, NULL) == 0;
        if (say_thread_on) pthread_detach(t);
    }
    s->round = say_round;
    if (say_tail) say_tail->next = s;
    else say_head = s;
    say_tail = s;
    pthread_cond_signal(&say_ready);
    pthread_mutex_unlock(&say_lock);
    return 0;
}

/* Queues sound made elsewhere (Caramel-2, in a process of its own) as part of say `id`, as a
   sentence Kokoro made would be: `n` samples at `rate`, made into the speaker's rate first.
   Pilot drops what was hushed before it calls this. */
void pv_play(const double *in, int64_t n, int32_t rate, int64_t id, int32_t first, int32_t last) {
    if (!in || n <= 0 || rate <= 0 || tts_rate <= 0) {
        queue_samples(id, NULL, 0, first, last);
        return;
    }
    float *s = malloc(sizeof(float) * (size_t)n);
    for (int64_t i = 0; i < n; i++) s[i] = (float)in[i];
    if (rate == tts_rate) {
        queue_samples(id, s, n, first, last);
        free(s);
        return;
    }
    /* Linear, and over a window of the steps it skips when it makes fewer, so that what is
       above the new rate's half doesn't fold back into what is heard. */
    const double step = (double)rate / (double)tts_rate;
    int64_t m = (int64_t)((double)n / step);
    float *out = malloc(sizeof(float) * (size_t)(m > 0 ? m : 1));
    for (int64_t i = 0; i < m; i++) {
        const double at = (double)i * step;
        if (step > 1.0) {
            int64_t a = (int64_t)at, b = (int64_t)(at + step);
            if (b > n) b = n;
            double sum = 0;
            for (int64_t k = a; k < b; k++) sum += s[k];
            out[i] = (float)(b > a ? sum / (double)(b - a) : s[a < n ? a : n - 1]);
        } else {
            int64_t a = (int64_t)at;
            double f = at - (double)a;
            float x = s[a < n ? a : n - 1], y = s[a + 1 < n ? a + 1 : n - 1];
            out[i] = (float)(x + (y - x) * f);
        }
    }
    queue_samples(id, out, m, first, last);
    free(out);
    free(s);
}

/* The speaker's rate: Kokoro's, once it is loaded. */
int32_t pv_rate(void) {
    return tts_rate;
}

/* A soft, short tick, so the user knows a turn was heard: 50 ms of a falling tone. */
void pv_tick(void) {
    int n = tts_rate / 20;
    float *s = malloc(sizeof(float) * (size_t)n);
    for (int i = 0; i < n; i++) {
        double t = (double)i / tts_rate;
        s[i] = (float)(0.12 * sin(2 * M_PI * (880 - 2400 * t) * t) * exp(-t * 60));
    }
    queue_samples(-1, s, n, 0, 0);
    free(s);
}

/* Stops at once and forgets what is queued; the numbers of the says that were dropped go in
   `ids`, and how many is returned. */
int32_t pv_hush(int64_t *ids, int32_t cap) {
    int32_t n = 0;
    /* Sentences not made yet, and the one being made, are dropped too. */
    pthread_mutex_lock(&say_lock);
    say_round++;
    for (Say *s = say_head; s; s = s->next) {
        int seen = 0;
        for (int32_t i = 0; i < n; i++) seen |= ids[i] == s->id;
        if (!seen && s->id >= 0 && n < cap) ids[n++] = s->id;
    }
    pthread_mutex_unlock(&say_lock);
    pthread_mutex_lock(&out_lock);
    Chunk *c = head;
    while (c) {
        Chunk *next = c->next;
        int seen = 0;
        for (int32_t i = 0; i < n; i++) seen |= ids[i] == c->id;
        if (!seen && c->id >= 0 && n < cap) ids[n++] = c->id;
        free(c->samples);
        free(c);
        c = next;
    }
    head = tail = NULL;
    playing_since = -1;
    gain_now = gain_want = 1.0f;
    pthread_mutex_unlock(&out_lock);
    return n;
}

/* How long the speaker has been playing without a break, in milliseconds; -1 when silent. */
double pv_speaking_ms(void) {
    pthread_mutex_lock(&out_lock);
    double since = playing_since;
    pthread_mutex_unlock(&out_lock);
    return since < 0 ? -1 : now_ms() - since;
}

/* Whether anything is queued to play. */
int32_t pv_busy(void) {
    pthread_mutex_lock(&say_lock);
    int32_t b = say_head != NULL || say_making;
    pthread_mutex_unlock(&say_lock);
    pthread_mutex_lock(&out_lock);
    b = b || head != NULL;
    pthread_mutex_unlock(&out_lock);
    return b;
}

/* The next thing that happened to the queue: 0 none, 1 a say started to sound, 2 a say was
   played to the end; its number in `id`. */
int32_t pv_event(int64_t *id) {
    pthread_mutex_lock(&out_lock);
    int32_t k = 0;
    if (ev_out < ev_in) {
        k = ev_kind[ev_out % EVENTS];
        *id = ev_id[ev_out % EVENTS];
        ev_out++;
    }
    pthread_mutex_unlock(&out_lock);
    return k;
}

/* ---- The devices */

#ifdef __APPLE__

static AudioQueueRef in_q, out_q;

static void heard(void *user, AudioQueueRef q, AudioQueueBufferRef b, const AudioTimeStamp *t,
                  UInt32 packets, const AudioStreamPacketDescription *d) {
    (void)user;
    (void)t;
    (void)packets;
    (void)d;
    mix_in((float *)b->mAudioData, b->mAudioDataByteSize / sizeof(float));
    mic_put((const float *)b->mAudioData, b->mAudioDataByteSize / sizeof(float));
    if (mic_on) AudioQueueEnqueueBuffer(q, b, 0, NULL);
}

static void play(void *user, AudioQueueRef q, AudioQueueBufferRef b) {
    (void)user;
    int64_t n = b->mAudioDataBytesCapacity / sizeof(float);
    fill((float *)b->mAudioData, n);
    b->mAudioDataByteSize = (UInt32)(n * sizeof(float));
    AudioQueueEnqueueBuffer(q, b, 0, NULL);
}

static AudioStreamBasicDescription mono(double rate) {
    AudioStreamBasicDescription f;
    memset(&f, 0, sizeof f);
    f.mSampleRate = rate;
    f.mFormatID = kAudioFormatLinearPCM;
    f.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    f.mBytesPerPacket = 4;
    f.mFramesPerPacket = 1;
    f.mBytesPerFrame = 4;
    f.mChannelsPerFrame = 1;
    f.mBitsPerChannel = 32;
    return f;
}

/* Voice Processing I/O, while the microphone is open: the microphone and the speaker in one
   unit, so that what Pilot says is taken back out of what the microphone hears (Apple's echo
   canceller, with its noise suppression), and the user can be heard over it. Other apps' sound
   isn't taken out by it; their ducking is kept at its least, so music doesn't drop when Pilot
   listens. PILOT_NO_VPIO=1 in the environment uses the plain microphone. */
static void vp_say(const char *what, OSStatus s) {
    const char *on = getenv("PILOT_VPIO_DEBUG");
    if (on && on[0] == '1') fprintf(stderr, "%.0f vpio: %s (%d)\n", fmod(now_ms(), 100000.0), what, (int)s);
}

static AudioUnit vp;
static int vp_running;
/* The unit runs both sides at Kokoro's rate (it takes only one); the microphone is brought down
   to MIC_RATE as it comes, by linear interpolation: where the next sample falls between two of
   the unit's, and the last of the unit's before it. */
static double vp_pos;
static float vp_last;

static OSStatus vp_heard(void *user, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *t,
                         UInt32 bus, UInt32 n, AudioBufferList *unused) {
    (void)user;
    (void)bus;
    (void)unused;
    float s[4096];
    if (n > 4096) n = 4096;
    AudioBufferList l;
    l.mNumberBuffers = 1;
    l.mBuffers[0].mNumberChannels = 1;
    l.mBuffers[0].mDataByteSize = n * sizeof(float);
    l.mBuffers[0].mData = s;
    if (AudioUnitRender(vp, flags, t, 1, n, &l) != 0 || !mic_on) return 0;
    float down[4096];
    int64_t k = 0;
    const double step = (double)tts_rate / MIC_RATE;
    /* vp_pos counts from the sample before this buffer (vp_last), at index -1. */
    while (vp_pos < n - 1 && k < 4096) {
        int64_t i = (int64_t)floor(vp_pos);
        double f = vp_pos - i;
        float a = i < 0 ? vp_last : s[i], b = s[i + 1];
        down[k++] = (float)(a + (b - a) * f);
        vp_pos += step;
    }
    vp_pos -= n;
    vp_last = s[n - 1];
    mix_in(down, k);
    mic_put(down, k);
    return 0;
}

static OSStatus vp_play(void *user, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *t,
                        UInt32 bus, UInt32 n, AudioBufferList *out) {
    (void)user;
    (void)flags;
    (void)t;
    (void)bus;
    fill((float *)out->mBuffers[0].mData, n);
    return 0;
}

static AudioStreamBasicDescription mono(double rate);

static int vp_open(void) {
    const char *off = getenv("PILOT_NO_VPIO");
    if (off && off[0] == '1') return 0;
    vp_say("opening", 0);
    AudioComponentDescription d = {kAudioUnitType_Output, kAudioUnitSubType_VoiceProcessingIO,
                                   kAudioUnitManufacturer_Apple, 0, 0};
    AudioComponent c = AudioComponentFindNext(NULL, &d);
    if (!c || AudioComponentInstanceNew(c, &vp) != 0) return 0;
    UInt32 one = 1;
    AudioStreamBasicDescription in = mono(tts_rate), out = mono(tts_rate);
    vp_pos = -1;
    vp_last = 0;
    AURenderCallbackStruct heard_cb = {vp_heard, NULL}, play_cb = {vp_play, NULL};
    int ok = AudioUnitSetProperty(vp, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &one,
                                  sizeof one) == 0 &&
             AudioUnitSetProperty(vp, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &in,
                                  sizeof in) == 0 &&
             AudioUnitSetProperty(vp, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &out,
                                  sizeof out) == 0 &&
             AudioUnitSetProperty(vp, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 1,
                                  &heard_cb, sizeof heard_cb) == 0 &&
             AudioUnitSetProperty(vp, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &play_cb,
                                  sizeof play_cb) == 0;
    vp_say(ok ? "set up" : "setting up failed", 0);
    if (ok) {
        if (__builtin_available(macOS 14.0, *)) {
            AUVoiceIOOtherAudioDuckingConfiguration duck = {true, kAUVoiceIOOtherAudioDuckingLevelMin};
            AudioUnitSetProperty(vp, kAUVoiceIOProperty_OtherAudioDuckingConfiguration, kAudioUnitScope_Global, 0,
                                 &duck, sizeof duck);
        }
        OSStatus st = AudioUnitInitialize(vp);
        vp_say("initialized", st);
        ok = st == 0;
    }
    mic_on = ok;
    OSStatus started = ok ? AudioOutputUnitStart(vp) : -1;
    vp_say("started", started);
    if (ok && started != 0) {
        AudioUnitUninitialize(vp);
        ok = 0;
    }
    if (!ok) {
        mic_on = 0;
        AudioComponentInstanceDispose(vp);
        vp = NULL;
        return 0;
    }
    vp_running = 1;
    /* What Pilot says goes through the unit now, for it to know what to take out. */
    if (out_q) AudioQueuePause(out_q);
    return 1;
}

static void vp_close(void) {
    mic_on = 0;
    AudioOutputUnitStop(vp);
    AudioUnitUninitialize(vp);
    AudioComponentInstanceDispose(vp);
    vp = NULL;
    vp_running = 0;
    if (out_q) AudioQueueStart(out_q, NULL);
}

/* The user taking over while Pilot works, as Skydive stops: moving or clicking the mouse, or
   pressing Esc twice. A thread looks every 30 ms at the system's input state, which needs no
   permission beyond what Pilot has; Pilot's own clicks and keys (`pv_own_input`) don't count. */
static volatile int32_t took_over;
/* Whether the mouse counts: not with Pilot in its chat window, where the user goes on using
   their Mac beside it (`pv_mouse_takes_over`). Esc twice always does. */
static volatile int32_t mouse_counts = 1;
/* Whether Pilot guides the user, who does the steps with the mouse (`pv_guiding`). */
static volatile int32_t guiding;
static volatile int32_t hushed_for_user;
static int watching_user;
int32_t pv_hush(int64_t *ids, int32_t cap);

/* The user took over (`kind`): noted for the command, and Pilot's voice, if it is speaking,
   stops at once, whatever the rest of Pilot is busy with. */
static void user_took_over(int32_t kind) {
    took_over = kind;
    if (pv_speaking_ms() >= 0 || pv_busy()) {
        int64_t ids[64];
        pv_hush(ids, 64);
        hushed_for_user = 1;
    }
}

static double since_ms(CGEventType t) {
    return CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateHIDSystemState, t) * 1000.0;
}

int32_t pd_watch_escape(void);
void pd_stop_pen(void);
/* Gives the user's pointer back after a click of Pilot's, for so many ms (pilot_pointer.c). */
void pp_watch(int32_t ms);

/* Esc was pressed `ago_ms` ago, seen in `where`. The same press may be told of more than once, by
   the windows it goes through (`pd_watch_escape`) and by the look at the keyboard below, and later
   than the next one is. Twice within 0.7 s, the user takes over, and the pen stops, which may draw
   on after the command is over. PILOT_KEY_TRACE=1 says what was seen. */
void pv_escape_pressed(double ago_ms, const char *where) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static double seen = -1e12, last = -1e12;
    double at = now_ms() - ago_ms;
    int twice = 0;
    pthread_mutex_lock(&lock);
    if (at > seen + 60 && at > own_input_at + 500) {
        seen = at;
        twice = at - last < 700;
        last = twice ? -1e12 : at;
        if (getenv("PILOT_KEY_TRACE")) fprintf(stderr, "esc in %s%s\n", where, twice ? ", twice" : "");
    }
    pthread_mutex_unlock(&lock);
    if (!twice) return;
    user_took_over(2);
    pd_stop_pen();
}

static void *watch_user(void *unused) {
    (void)unused;
    int esc_was_down = 0, looks = 0, esc_watched = 0;
    for (;;) {
        double now = now_ms();
        double idle = since_ms(kCGEventMouseMoved);
        double d = since_ms(kCGEventLeftMouseDragged);
        if (d < idle) idle = d;
        d = since_ms(kCGEventLeftMouseDown);
        if (d < idle) idle = d;
        d = since_ms(kCGEventRightMouseDown);
        if (d < idle) idle = d;
        if (mouse_counts && !guiding && idle < 100 && now - idle > own_input_at + 500 && took_over != 1) user_took_over(1);
        int down = CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, (CGKeyCode)53);
        if (down && !esc_was_down) pv_escape_pressed(0, "the keyboard");
        esc_was_down = down;
        if (!esc_watched && looks++ % 32 == 0) esc_watched = pd_watch_escape();
        pp_watch(30);
    }
    return NULL;
}

/* Starts watching for the user taking over, once. */
void pv_watch_user(void) {
    start_inject_watch();
    if (watching_user) return;
    watching_user = 1;
    pthread_t t;
    if (pthread_create(&t, NULL, watch_user, NULL) == 0) pthread_detach(t);
}

/* Whether moving or clicking the mouse is the user taking over (1) or not (0). Turned off, a
   move already noted and not yet asked for is forgotten. */
void pv_mouse_takes_over(int32_t on) {
    mouse_counts = on ? 1 : 0;
    if (!on && took_over == 1) took_over = 0;
}

/* A guide starts or is over: meanwhile moving the mouse is doing what Pilot shows, not taking
   over. A move already noted is forgotten. */
void pv_guiding(int32_t on) {
    guiding = on ? 1 : 0;
    if (on && took_over == 1) took_over = 0;
}

/* The live screen picture: the Accessibility notifications of the app in front, and of the app
   Pilot reads when that is another (`pv_screen_hint`), are counted as changes, so that Pilot
   reads the screen again only once it has changed, and after acting waits for the change
   rather than looking every quarter second. A thread with its own run loop holds the
   observers, and every 100 ms looks which app has the window on top. */
static volatile int64_t screen_changes;
static volatile double screen_changed_at;
static volatile int64_t pages_loaded;
static volatile int32_t screen_hint;
static volatile int32_t screen_on;
static int watching_screen;

static const char *SCREEN_NOTES[] = {
    "AXFocusedWindowChanged", "AXMainWindowChanged", "AXWindowCreated", "AXUIElementDestroyed",
    "AXTitleChanged", "AXValueChanged", "AXLayoutChanged", "AXCreated",
    "AXFocusedUIElementChanged", "AXSelectedChildrenChanged", "AXSelectedTextChanged",
    "AXRowCountChanged", "AXWindowMoved", "AXWindowResized", "AXWindowMiniaturized",
    "AXLoadComplete", "AXMenuOpened", "AXMenuClosed", "AXSheetCreated", "AXDrawerCreated"};

/* One app watched: its pid, and the observer on it, in this thread's run loop. */
typedef struct {
    pid_t pid;
    AXObserverRef observer;
    AXUIElementRef app;
} Watched;

static Watched watched[2];

static void screen_changed(void) {
    screen_changed_at = now_ms();
    screen_changes = screen_changes + 1;
}

static void screen_note(AXObserverRef o, AXUIElementRef e, CFStringRef name, void *refcon) {
    (void)o;
    (void)e;
    (void)refcon;
    if (CFStringCompare(name, CFSTR("AXLoadComplete"), 0) == kCFCompareEqualTo) pages_loaded = pages_loaded + 1;
    screen_changed();
}

static void unwatch(Watched *w) {
    if (w->observer) {
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(w->observer), kCFRunLoopDefaultMode);
        CFRelease(w->observer);
    }
    if (w->app) CFRelease(w->app);
    w->observer = NULL;
    w->app = NULL;
    w->pid = 0;
}

/* Watches `pid` in slot `w`, in place of what it watched; a new app is itself a change. */
static void watch_app(Watched *w, pid_t pid) {
    if (w->pid == pid) return;
    unwatch(w);
    if (pid <= 0) return;
    AXObserverRef o = NULL;
    if (AXObserverCreate(pid, screen_note, &o) != kAXErrorSuccess || !o) return;
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    AXUIElementSetMessagingTimeout(app, 0.25f);
    int added = 0;
    for (size_t i = 0; i < sizeof SCREEN_NOTES / sizeof SCREEN_NOTES[0]; i++) {
        CFStringRef n = CFStringCreateWithCString(NULL, SCREEN_NOTES[i], kCFStringEncodingUTF8);
        if (AXObserverAddNotification(o, app, n, NULL) == kAXErrorSuccess) added++;
        CFRelease(n);
    }
    if (!added) {
        CFRelease(o);
        CFRelease(app);
        return;
    }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(o), kCFRunLoopDefaultMode);
    w->pid = pid;
    w->observer = o;
    w->app = app;
    screen_changed();
}

static pid_t front_was;

/* The app with the window on top, from the window server's list, front to back; 0 for none.
   Not from Accessibility: with Pilot in front, that question is answered inside Pilot, on
   this thread, by window code that belongs to the main thread. */
static pid_t front_pid(void) {
    pid_t out = 0;
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
    if (!list) return 0;
    for (CFIndex i = 0; i < CFArrayGetCount(list) && !out; i++) {
        CFDictionaryRef w = CFArrayGetValueAtIndex(list, i);
        int layer = -1;
        CFNumberRef n = CFDictionaryGetValue(w, kCGWindowLayer);
        if (!n || !CFNumberGetValue(n, kCFNumberIntType, &layer) || layer != 0) continue;
        CGRect r;
        CFDictionaryRef b = CFDictionaryGetValue(w, kCGWindowBounds);
        if (!b || !CGRectMakeWithDictionaryRepresentation(b, &r) || r.size.width < 40 || r.size.height < 40) continue;
        int pid = 0;
        n = CFDictionaryGetValue(w, kCGWindowOwnerPID);
        if (n && CFNumberGetValue(n, kCFNumberIntType, &pid)) out = pid;
    }
    CFRelease(list);
    return out;
}

static void screen_tick(CFRunLoopTimerRef t, void *unused) {
    (void)t;
    (void)unused;
    pid_t front = watched[0].pid;
    pid_t pid = front_pid();
    // Pilot's own window in front (a typed command) leaves the app behind it watched; but it
    // is a change, as an app read from behind Pilot is brought forward before acting.
    if (pid > 0) {
        if (pid != front_was) {
            front_was = pid;
            screen_changed();
        }
        if (pid != getpid()) front = pid;
    }
    watch_app(&watched[0], front);
    pid_t hint = screen_hint;
    watch_app(&watched[1], hint != front ? hint : 0);
    screen_on = watched[0].observer != NULL || watched[1].observer != NULL;
}

static void *watch_screen(void *unused) {
    (void)unused;
    CFRunLoopTimerRef t = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(), 0.1, 0, 0, screen_tick, NULL);
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), t, kCFRunLoopDefaultMode);
    CFRunLoopRun();
    return NULL;
}

/* Starts watching the screen for changes, once. */
void pv_watch_screen(void) {
    if (watching_screen) return;
    watching_screen = 1;
    pthread_t t;
    if (pthread_create(&t, NULL, watch_screen, NULL) == 0) pthread_detach(t);
}

/* The app Pilot reads, when it isn't the one in front, is watched too. */
void pv_screen_hint(int32_t pid) {
    screen_hint = pid;
}

/* The displays, four numbers each (x, y, width, height), in points from the top left of the main
   one. How many there are. */
int32_t pv_displays(double *out, int32_t cap) {
    CGDirectDisplayID ids[16];
    uint32_t n = 0;
    if (CGGetActiveDisplayList(cap < 16 ? (uint32_t)cap : 16, ids, &n) != kCGErrorSuccess) return 0;
    for (uint32_t i = 0; i < n; i++) {
        CGRect r = CGDisplayBounds(ids[i]);
        out[i * 4] = r.origin.x;
        out[i * 4 + 1] = r.origin.y;
        out[i * 4 + 2] = r.size.width;
        out[i * 4 + 3] = r.size.height;
    }
    return (int32_t)n;
}

/* Whether an app is being watched; when not, changes aren't counted and Pilot looks as before. */
int32_t pv_screen_watched(void) {
    return screen_on;
}

/* How many changes have been seen. */
int64_t pv_screen_changes(void) {
    return screen_changes;
}

/* How long ago the last change was, in ms. */
int64_t pv_screen_quiet_ms(void) {
    return (int64_t)(now_ms() - screen_changed_at);
}

/* How many web pages have finished loading. */
int64_t pv_pages_loaded(void) {
    return pages_loaded;
}

/* Whether Pilot may use the microphone, as macOS says without asking the user: 3 allowed,
   2 denied, 1 restricted, 0 not asked yet (AVCaptureDevice's authorization status, read
   through the Objective-C runtime so that Pilot needs no AVFoundation headers). */
int32_t pv_mic_permission(void) {
    void *av = dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", RTLD_LAZY);
    (void)av;
    void *(*get_class)(const char *) = (void *(*)(const char *))dlsym(RTLD_DEFAULT, "objc_getClass");
    void *(*sel)(const char *) = (void *(*)(const char *))dlsym(RTLD_DEFAULT, "sel_registerName");
    void *send = dlsym(RTLD_DEFAULT, "objc_msgSend");
    if (!get_class || !sel || !send) return 0;
    void *device = get_class("AVCaptureDevice");
    if (!device) return 0;
    long (*status)(void *, void *, CFStringRef) = (long (*)(void *, void *, CFStringRef))send;
    return (int32_t)status(device, sel("authorizationStatusForMediaType:"), CFSTR("soun"));
}

/* Whether Pilot may record the screen, without asking the user. */
int32_t pv_screen_permission(void) {
    return CGPreflightScreenCaptureAccess() ? 1 : 0;
}

/* What macOS lets Pilot control, without asking the user: 0 nothing, 1 only the apps the user
   picked, 2 every app. Since macOS 27.3 (System & App Protection Override) AXIsProcessTrusted
   says yes as soon as one app is picked, and a check for all of them needs two constants that
   earlier systems and SDKs don't have, so they are looked up as Pilot runs. */
static CFTypeRef ax_constant(const char *name) {
    CFTypeRef *at = (CFTypeRef *)dlsym(RTLD_DEFAULT, name);
    return at ? *at : NULL;
}

int32_t pv_control_permission(void) {
    if (!AXIsProcessTrusted()) return 0;
    const void *key = ax_constant("kAXTrustedCheckOptionTargetBundleIdentifier");
    const void *all = ax_constant("kAXTrustedCheckTargetAllApplications");
    if (!key || !all) return 2;
    CFDictionaryRef options = CFDictionaryCreate(NULL, &key, &all, 1, &kCFTypeDictionaryKeyCallBacks,
                                                 &kCFTypeDictionaryValueCallBacks);
    if (!options) return 2;
    Boolean every = AXIsProcessTrustedWithOptions(options);
    CFRelease(options);
    return every ? 2 : 1;
}

/* Whether this macOS gives that permission app by app, or for all of them: 27.3 and later. */
int32_t pv_control_by_app(void) {
    return ax_constant("kAXTrustedCheckTargetAllApplications") ? 1 : 0;
}

/* Whether Pilot's voice was stopped for the user taking over since this was last asked. */
int32_t pv_hushed_for_user(void) {
    int32_t h = hushed_for_user;
    hushed_for_user = 0;
    return h;
}

/* Whether the user took over since this was last asked: 0 no, 1 the mouse, 2 Esc twice. */
int32_t pv_took_over(void) {
    int32_t k = took_over;
    took_over = 0;
    return k;
}

/* Whether the microphone is heard through Voice Processing I/O. */
int32_t pv_echo_cancelled(void) {
    return vp_running;
}

/* Opens the microphone (macOS asks the user the first time); 1 when it is open. */
int32_t pv_mic_open(void) {
    start_inject_watch();
    if (in_q || vp_running) return 1;
    if (vp_open()) return 1;
    AudioStreamBasicDescription f = mono(MIC_RATE);
    OSStatus s = AudioQueueNewInput(&f, heard, NULL, NULL, NULL, 0, &in_q);
    if (s != 0) {
        in_q = NULL;
        set_error("the microphone didn't open (%s)", "AudioQueueNewInput");
        return 0;
    }
    mic_on = 1;
    for (int i = 0; i < 4; i++) {
        AudioQueueBufferRef b;
        AudioQueueAllocateBuffer(in_q, FRAME * sizeof(float), &b);
        AudioQueueEnqueueBuffer(in_q, b, 0, NULL);
    }
    if (AudioQueueStart(in_q, NULL) != 0) {
        AudioQueueDispose(in_q, true);
        in_q = NULL;
        mic_on = 0;
        set_error("the microphone didn't start (%s)", "is Pilot allowed to use it?");
        return 0;
    }
    return 1;
}

/* Closes the microphone, so macOS shows it off, and forgets what it heard. */
void pv_mic_close(void) {
    if (vp_running) vp_close();
    if (in_q) {
        mic_on = 0;
        AudioQueueStop(in_q, true);
        AudioQueueDispose(in_q, true);
        in_q = NULL;
    }
    pthread_mutex_lock(&mic_lock);
    ring_out = ring_in;
    pthread_mutex_unlock(&mic_lock);
}

/* Opens the speaker, at Kokoro's rate, and keeps it open: 20 ms buffers, so a hush is heard at
   once. */
int32_t pv_out_open(void) {
    if (out_q) return 1;
    AudioStreamBasicDescription f = mono(tts_rate);
    if (AudioQueueNewOutput(&f, play, NULL, NULL, NULL, 0, &out_q) != 0) {
        out_q = NULL;
        set_error("the speaker didn't open (%s)", "AudioQueueNewOutput");
        return 0;
    }
    for (int i = 0; i < 3; i++) {
        AudioQueueBufferRef b;
        AudioQueueAllocateBuffer(out_q, (UInt32)(tts_rate / 50 * sizeof(float)), &b);
        play(NULL, out_q, b);
    }
    AudioQueueStart(out_q, NULL);
    return 1;
}

static UInt32 get_size(AudioObjectID obj, UInt32 selector) {
    AudioObjectPropertyAddress a = {selector, kAudioObjectPropertyScopeGlobal, 0};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(obj, &a, 0, NULL, &size) != 0) return 0;
    return size;
}

static int get(AudioObjectID obj, UInt32 selector, void *out, UInt32 size) {
    AudioObjectPropertyAddress a = {selector, kAudioObjectPropertyScopeGlobal, 0};
    return AudioObjectGetPropertyData(obj, &a, 0, NULL, &size, out) == 0;
}

#define FOURCC(a, b, c, d) (((UInt32)(a) << 24) | ((UInt32)(b) << 16) | ((UInt32)(c) << 8) | (UInt32)(d))

/* The other processes playing sound now, by name, one a line, into `out` (macOS 14.2 and
   later, through Core Audio's process objects); the length, or -1 where it can't be read. */
int64_t pv_playing(char *out, int64_t cap) {
    UInt32 size = get_size(kAudioObjectSystemObject, FOURCC('p', 'r', 's', '#'));
    if (size == 0) return -1;
    AudioObjectID *objs = malloc(size);
    if (!get(kAudioObjectSystemObject, FOURCC('p', 'r', 's', '#'), objs, size)) {
        free(objs);
        return -1;
    }
    int64_t n = 0;
    pid_t me = getpid();
    for (UInt32 i = 0; i < size / sizeof(AudioObjectID); i++) {
        UInt32 running = 0;
        pid_t pid = 0;
        if (!get(objs[i], FOURCC('p', 'i', 'r', 'o'), &running, sizeof running) || !running) continue;
        if (!get(objs[i], FOURCC('p', 'p', 'i', 'd'), &pid, sizeof pid) || pid <= 0 || pid == me) continue;
        char name[256];
        if (proc_name(pid, name, sizeof name) <= 0) continue;
        int64_t len = (int64_t)strlen(name);
        if (n + len + 1 > cap) break;
        memcpy(out + n, name, (size_t)len);
        n += len;
        out[n++] = '\n';
    }
    free(objs);
    return n;
}

#else

/* No device, so no echo cancelling, and no user input to watch. */
int32_t pv_echo_cancelled(void) {
    return 0;
}

void pv_watch_user(void) {}
void pv_guiding(int32_t on) {
    (void)on;
}
void pv_mouse_takes_over(int32_t on) {
    (void)on;
}
void pv_watch_screen(void) {}
int32_t pv_mic_permission(void) {
    return 3;
}
int32_t pv_screen_permission(void) {
    return 1;
}
int32_t pv_control_permission(void) {
    return 2;
}
int32_t pv_control_by_app(void) {
    return 0;
}
void pv_screen_hint(int32_t pid) {
    (void)pid;
}
int32_t pv_displays(double *out, int32_t cap) {
    (void)out;
    (void)cap;
    return 0;
}
int32_t pv_screen_watched(void) {
    return 0;
}
int64_t pv_screen_changes(void) {
    return 0;
}
/* Pictures of the screen are macOS's (pilot_stream.m): elsewhere there are none. */
int32_t ps_stream_start(int32_t width) {
    (void)width;
    return 0;
}
void ps_stream_stop(void) {}
int32_t ps_stream_state(void) {
    return 0;
}
void ps_stream_ready(void) {}
int32_t ps_stream_take(int64_t age, int64_t wait) {
    (void)age;
    (void)wait;
    return 0;
}
int32_t ps_stream_changed(double *box) {
    (void)box;
    return 0;
}
void ps_stream_mark(void) {}
int64_t ps_stream_picture(double x, double y, double w, double h, int32_t most, uint8_t *out, int64_t cap, int32_t *size, double *box) {
    (void)box;
    (void)x;
    (void)y;
    (void)w;
    (void)h;
    (void)most;
    (void)out;
    (void)cap;
    (void)size;
    return 0;
}
int32_t ps_sharp_take(double x, double y, double w, double h, int64_t wait, int32_t *size, double *box) {
    (void)x, (void)y, (void)w, (void)h, (void)wait, (void)size, (void)box;
    return 0;
}
int64_t ps_sharp_copy(uint8_t *out, int64_t cap) {
    (void)out, (void)cap;
    return 0;
}
int64_t ps_stream_stats(int32_t *size) {
    size[0] = size[1] = size[2] = 0;
    return 0;
}

/* Drawing on the screen (native/pilot_draw.m) and finding words in a picture
   (native/pilot_words.m): macOS only. */
int64_t pw_all(const uint8_t *rgba, int32_t w, int32_t h, char *out, int64_t cap) {
    (void)rgba, (void)w, (void)h, (void)out, (void)cap;
    return 0;
}
void pd_open(void) {}
int32_t pd_displays(double *out, int32_t cap) {
    (void)out, (void)cap;
    return 0;
}
void pd_measure(const char *text, double size, int32_t bold, double most, double *out) {
    (void)text, (void)size, (void)bold, (void)most;
    out[0] = out[1] = 0;
}
void pd_begin(int64_t id, int32_t sheet, double x, double y, double w, double h) {
    (void)id, (void)sheet, (void)x, (void)y, (void)w, (void)h;
}
void pd_piece(int32_t kind, int32_t tone, const double *path, int32_t points, const double *frame, double size, const char *text, int32_t bold, int32_t after, int32_t takes) {
    (void)kind, (void)tone, (void)path, (void)points, (void)frame, (void)size, (void)text, (void)bold, (void)after, (void)takes;
}
void pd_settle(void) {}
/* In one process here, as a test has them. */
static int32_t pen_draws, pen_told;
void pd_pen(int32_t draws) {
    pen_draws = draws;
}
int32_t pd_pen_draws(void) {
    return pen_draws;
}
void pd_stop_pen(void) {
    pen_told = 1;
}
int32_t pd_escaped(void) {
    int32_t told = pen_told;
    pen_told = 0;
    return told;
}
void pd_more(int64_t id) {
    (void)id;
}
void pd_ink(const double *path, const int32_t *lens, int32_t lines, const double *look, const char *text, int32_t after, int32_t takes) {
    (void)path, (void)lens, (void)lines, (void)look, (void)text, (void)after, (void)takes;
}
void pd_end(void) {}
void pd_remove(int64_t id, int32_t ms) {
    (void)id, (void)ms;
}
void pd_move(int64_t id, double x, double y) {
    (void)id, (void)x, (void)y;
}
int32_t pd_place(int64_t id, double *out) {
    (void)id, (void)out;
    return 0;
}
int32_t pd_closed(void) {
    return 0;
}
double pd_moved_ms(void) {
    return 1e12;
}
void pc_go(int32_t does, double x, double y) {
    (void)does;
    (void)x;
    (void)y;
}
void pc_away(void) {}
void pd_say(const char *line) {
    (void)line;
}
void po_watch(void) {}
int32_t pg_give(int32_t pid, int64_t window, const double *at, int32_t kind, double x0, double y0, double x1, double y1, int32_t count, int32_t how) {
    (void)pid;
    (void)window;
    (void)at;
    (void)kind;
    (void)x0;
    (void)y0;
    (void)x1;
    (void)y1;
    (void)count;
    (void)how;
    return 0;
}
void pg_reads(int64_t window, const double *at, double x, double y, int32_t how, double *out) {
    (void)window;
    (void)at;
    (void)x;
    (void)y;
    (void)how;
    out[0] = out[1] = out[2] = -1;
}
int32_t po_holds(void) {
    return 0;
}
int64_t po_kept_out(void) {
    return 0;
}
int32_t po_clip_hidden(void) {
    return 0;
}
int32_t po_menu_open(void) {
    return 0;
}
void pd_hand(double *out) {
    out[0] = out[1] = 1e12;
    out[2] = out[3] = 0;
}
int32_t pw_text(int32_t pid, double x, double y, const char *want, int32_t letters, double *box) {
    (void)pid, (void)x, (void)y, (void)want, (void)box;
    return 0;
}
void pw_warm(void) {}
int32_t pw_find(const uint8_t *rgba, int32_t w, int32_t h, const char *want, double px, double py, int32_t letters, double *box) {
    (void)rgba, (void)w, (void)h, (void)want, (void)px, (void)py, (void)box;
    return 0;
}
int64_t pv_screen_quiet_ms(void) {
    return 0;
}
int64_t pv_pages_loaded(void) {
    return 0;
}
int32_t pv_hushed_for_user(void) {
    return 0;
}
int32_t pv_took_over(void) {
    return 0;
}

/* No device: the microphone is what `pv_feed` gives, and a thread plays the speaker's queue to
   nowhere, at real speed times `pace`. */
static int out_open;
static double pace = 1.0;

int32_t pv_mic_open(void) {
    mic_on = 1;
    return 1;
}

void pv_mic_close(void) {
    mic_on = 0;
    pthread_mutex_lock(&mic_lock);
    ring_out = ring_in;
    pthread_mutex_unlock(&mic_lock);
}

static void *nowhere(void *arg) {
    (void)arg;
    float buf[480];
    for (;;) {
        int64_t n = tts_rate / 50;
        if (n > 480) n = 480;
        fill(buf, n);
        usleep((useconds_t)(20000 / pace));
    }
    return NULL;
}

int32_t pv_out_open(void) {
    if (out_open) return 1;
    pthread_t t;
    if (pthread_create(&t, NULL, nowhere, NULL) != 0) return 0;
    pthread_detach(t);
    out_open = 1;
    return 1;
}

int64_t pv_playing(char *out, int64_t cap) {
    (void)out;
    (void)cap;
    return -1;
}

#endif

/* Whether a key or a click that reached a window of Pilot's isn't the user's, by who posted it
   (`from`, a process; 0 for the keyboard and the mouse themselves). Pilot's own (`me`) isn't, when
   Pilot has just typed or clicked (`just_did`): what AppKit makes up inside Pilot may carry its
   number too. Nor is what a command line of Pilot's has another program press (`works_for_it`),
   while it runs (`line_runs`). Any other program is one of the user's: their dictation, a text
   expander, a remote desktop. */
int32_t pv_not_yours(int64_t from, int64_t me, int32_t just_did, int32_t line_runs, int32_t works_for_it) {
    if (from == 0) return 0;
    if (from == me) return just_did != 0;
    return line_runs && works_for_it;
}

/* The command lines of Pilot's that run now: one starts (1) or is over (0). What it had pressed
   may arrive a moment later. */
static pthread_mutex_t line_lock = PTHREAD_MUTEX_INITIALIZER;
static int32_t lines_now;
static double line_over_at = -1e12;

void pv_line(int32_t starts) {
    pthread_mutex_lock(&line_lock);
    if (starts) {
        lines_now++;
    } else {
        if (lines_now > 0) lines_now--;
        line_over_at = now_ms();
    }
    pthread_mutex_unlock(&line_lock);
}

int32_t pv_line_runs(void) {
    pthread_mutex_lock(&line_lock);
    int32_t on = lines_now > 0 || now_ms() - line_over_at < 1500;
    pthread_mutex_unlock(&line_lock);
    return on;
}

/* When the text in one of Pilot's message boxes last changed under the user's hands, or by their
   dictation; sent or left (0), it is over. */
static volatile double typed_at = -1e12;

void pv_typed(int32_t goes_on) {
    typed_at = goes_on ? now_ms() : -1e12;
}

double pv_typed_ms(void) {
    return now_ms() - typed_at;
}

/* Gives the microphone samples, as if heard: for tests, and on systems with no device. */
void pv_feed(const double *samples, int64_t n) {
    float buf[1024];
    for (int64_t i = 0; i < n; i += 1024) {
        int64_t k = n - i < 1024 ? n - i : 1024;
        for (int64_t j = 0; j < k; j++) buf[j] = (float)samples[i + j];
        mic_put(buf, k);
    }
}

/* Mixes a WAV file (16 kHz) into what the microphone hears from now on, in real time; its length
   in samples, or -1. */
int64_t pv_mix_wav(const char *path) {
    if (!lib) return -1;
    const SherpaOnnxWave *w = p_SherpaOnnxReadWave(path);
    if (!w) return -1;
    pthread_mutex_lock(&mix_lock);
    free(mix);
    mix = malloc(sizeof(float) * (size_t)(w->num_samples > 0 ? w->num_samples : 1));
    memcpy(mix, w->samples, sizeof(float) * (size_t)w->num_samples);
    mix_n = w->num_samples;
    mix_at = 0;
    pthread_mutex_unlock(&mix_lock);
    int64_t n = w->num_samples;
    p_SherpaOnnxFreeWave(w);
    return n;
}

/* For testing a running Pilot end to end: with PILOT_TEST_INJECT=1 in its environment, a WAV
   file put at /tmp/pilot-inject.wav is said into the microphone (`pv_mix_wav`) and removed. */
#ifdef __APPLE__
/* Presses hot key `id` of the program's global keys (ui's, signature 'Uni+'... as the host
   registers them) by posting the event the system posts for it: for testing ⌥Space on a Mac
   nobody sits at, which a key pressed by a program can't do. */
/* On the main thread (Carbon's event queues belong to it): sent to the application's event
   target, where the host's hot key handler takes it, as the system's would be. */
static void send_hot_key(void *id) {
    EventRef e = NULL;
    if (CreateEvent(NULL, kEventClassKeyboard, kEventHotKeyPressed, 0, kEventAttributeNone, &e) != noErr) return;
    EventHotKeyID key = {1433299275u, (UInt32)(uintptr_t)id};
    SetEventParameter(e, kEventParamDirectObject, typeEventHotKeyID, sizeof key, &key);
    SendEventToEventTarget(e, GetApplicationEventTarget());
    ReleaseEvent(e);
}

static void press_hot_key(uint32_t id) {
    dispatch_async_f(dispatch_get_main_queue(), (void *)(uintptr_t)id, send_hot_key);
}
#endif

static void *inject_watch(void *unused) {
    (void)unused;
    for (;;) {
#ifdef __APPLE__
        if (exists("/tmp/pilot-hotkey")) {
            uint32_t id = 1;
            FILE *f = fopen("/tmp/pilot-hotkey", "r");
            if (f) {
                if (fscanf(f, "%u", &id) != 1) id = 1;
                fclose(f);
            }
            unlink("/tmp/pilot-hotkey");
            press_hot_key(id);
        }
#endif
        if (exists("/tmp/pilot-inject.wav")) {
            usleep(50000);
            pv_mix_wav("/tmp/pilot-inject.wav");
            unlink("/tmp/pilot-inject.wav");
        }
        usleep(20000);
    }
    return NULL;
}

static void start_inject_watch(void) {
    static int started;
    const char *on = getenv("PILOT_TEST_INJECT");
    if (started || !on || on[0] != '1') return;
    started = 1;
    pthread_t t;
    if (pthread_create(&t, NULL, inject_watch, NULL) == 0) pthread_detach(t);
}

/* Gives the microphone a WAV file, at 16 kHz; its length in samples, or -1. */
int64_t pv_feed_wav(const char *path) {
    if (!lib) return -1;
    const SherpaOnnxWave *w = p_SherpaOnnxReadWave(path);
    if (!w) return -1;
    int64_t n = w->num_samples;
    if (w->sample_rate == MIC_RATE) {
        mic_put(w->samples, n);
    } else {
        /* Nearest sample is enough for a test. */
        int64_t m = n * MIC_RATE / w->sample_rate;
        float *s = malloc(sizeof(float) * (size_t)m);
        for (int64_t i = 0; i < m; i++) s[i] = w->samples[i * w->sample_rate / MIC_RATE];
        mic_put(s, m);
        free(s);
        n = m;
    }
    p_SherpaOnnxFreeWave(w);
    return n;
}

/* How many cores the models may use: the fast ones, on a Mac with two kinds. */
int64_t pv_cores(void) {
#ifdef __APPLE__
    int n = 0;
    size_t size = sizeof n;
    if (sysctlbyname("hw.perflevel0.logicalcpu", &n, &size, NULL, 0) == 0 && n > 0) return n;
#endif
    long c = sysconf(_SC_NPROCESSORS_ONLN);
    return c > 0 ? c : 2;
}
