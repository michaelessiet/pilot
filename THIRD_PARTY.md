# What Pilot is built with, and its licences

Pilot's own code is under the [Apache License 2.0](LICENSE). This page lists what comes from others: what is in this
repository, what ends up inside a built app, and what Pilot downloads to your Mac when you use it. Model licences were
read on their publishers' pages in December 2026; go by the publisher's page if they differ.

## In this repository

| What | Licence |
|---|---|
| [`native/sherpa-onnx/c-api/c-api.h`](native/sherpa-onnx/c-api/c-api.h), unchanged from [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 1.13.8, © 2023 Xiaomi Corporation | Apache 2.0 |
| [`native/pilot_device.m`](native/pilot_device.m), in part adapted from [idb](https://github.com/facebook/idb), by way of [Vitre](https://github.com/michaelessiet/vitre), © Meta Platforms, Inc. and affiliates | MIT, given in the file |
| [`native/bearssl`](native/bearssl), the parts of [BearSSL](https://bearssl.org) 0.6 that the phone page's keys need (P-256, AES-GCM), unchanged, © 2016 Thomas Pornin | [MIT](native/bearssl/LICENSE.txt) |

The icon is drawn by [`scripts/icon.swift`](scripts/icon.swift) and is Pilot's own.
[`assets/pilot_mlx_server.py`](assets/pilot_mlx_server.py) takes ideas, and no code, from oMLX and Splash (both Apache 2.0).

## Inside a built Pilot.app

The app is compiled by [uni](https://github.com/michaelessiet/uni-lang) (MIT), whose standard library brings these in.
Their full texts are in uni's
[`compiler/third_party`](https://github.com/michaelessiet/uni-lang/tree/main/compiler/third_party), and together in
[`licences/in-the-app.txt`](licences/in-the-app.txt), which `scripts/release` puts inside the app with Pilot's own licence
(`Pilot.app/Contents/Resources/Licences`). Anyone who hands out a built app has to include them.

| What | Licence |
|---|---|
| uni's standard library and runtime | MIT |
| BearSSL, in part (see above) | MIT |
| idb, in part (see above) | MIT |
| musl's maths functions, in part, © 2005-2020 Rich Felker, et al., © 2018 Arm Limited and © 1993, 2004 Sun Microsystems | MIT, and Sun's notice |
| FreeType | FreeType Licence. *Portions of this software are copyright © 2026 The FreeType Project (https://freetype.org). All rights reserved.* |
| HarfBuzz | Old MIT |
| Noto Sans, cut down | SIL Open Font License 1.1 |
| Lucide icons | ISC |

## Downloaded when you use it

None of these is in the repository or in the app.

| What | When | Licence |
|---|---|---|
| sherpa-onnx's library, with ONNX Runtime | The voice's first start | Apache 2.0 and MIT. **The library also contains eSpeak NG, which is GPL 3.0 or later** |
| Kokoro 82M (Pilot's voice) | The voice's first start | Apache 2.0; its archive also carries eSpeak NG's data (GPL 3.0 or later) |
| Parakeet TDT 0.6B v2, NVIDIA | The voice's first start | CC BY 4.0 |
| Qwen3-ASR 0.6B, Alibaba | The voice's first start | Apache 2.0 |
| Silero VAD | The voice's first start | MIT |
| CAM++ speaker model, 3D-Speaker | The voice's first start | Apache 2.0 |
| Nemotron Speech Streaming 0.6B, NVIDIA | If you choose it | NVIDIA Open Model License |
| Caramel-2, naklecha | If you choose it | Apache 2.0 |
| The language model (Qwen4-35B-A3B, Muse Glimmer 1.5 or your own) | You download it | Its own; those two are Apache 2.0 |

Because of eSpeak NG, don't put the voice kit inside the app or its disk image without following the GPL for it. Pilot
opens the library at run time, after each person has downloaded it from sherpa-onnx's own releases, and builds and runs
without it. `scripts/release` stops if any of the kit is in the app.

Programs Pilot can start but doesn't bring: LM Studio, oMLX, Splash, `mlx-lm`, `mlx-vlm`, `mlx-audio`, whisper.cpp,
SoX, Claude Code, Codex, and any connector you install. Each has its own terms.
