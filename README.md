# flutter-local-llm

> **Run Microsoft's Phi-4-multimodal (5.6B) on iPhone & Android — Flutter + llama.cpp, no cloud, no API keys.**

A production-grade Flutter app that runs **Phi-4 Multimodal** entirely on-device using a custom build of [llama.cpp](https://github.com/ggml-org/llama.cpp). The app handles text chat, image understanding (vision adapter), PDF analysis and voice input, and builds a semantic index of your conversations — all without sending a single byte to the cloud.

This repo is a **complete reference implementation** for anyone who wants to ship a local-LLM mobile app: how to compile llama.cpp for iOS and Android, how to wire it through Dart FFI, how to stream tokens across isolates, how to package the binaries, and the dozen subtle gotchas that bite you in the first week.

---

## Keywords

`flutter` · `llama.cpp` · `on-device llm` · `local llm` · `mobile llm` · `phi-4` · `gguf` · `dart ffi` · `metal gpu` · `edge ai` · `private ai` · `multimodal` · `vision language model` · `ios llm` · `android llm` · `xcframework` · `rag` · `objectbox` · `sherpa onnx` · `speech-to-text` · `flutter ai` · `offline chatbot` · `riverpod`

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Quick Start](#quick-start)
- [On-Device LLM](#on-device-llm)
  - [The Model](#the-model)
  - [Building the C++ Libraries](#building-the-c-libraries)
  - [iOS Native Setup (step-by-step in Xcode)](#ios-native-setup-step-by-step-in-xcode)
  - [Android Native Setup](#android-native-setup)
  - [Dart FFI Bridge](#dart-ffi-bridge)
  - [Isolate Architecture](#isolate-architecture)
  - [Token Streaming Flow](#token-streaming-flow)
- [Model Download & Storage](#model-download--storage)
- [Chat & Conversation Storage](#chat--conversation-storage)
- [RAG — Retrieval-Augmented Generation](#rag--retrieval-augmented-generation)
- [Speech-to-Text](#speech-to-text)
- [Text-to-Speech](#text-to-speech)
- [Attachments (Images & PDFs)](#attachments-images--pdfs)
- [State Management (Riverpod)](#state-management-riverpod)
- [Project Structure](#project-structure)
- [Build & Run](#build--run)
- [Troubleshooting & Lessons Learned](#troubleshooting--lessons-learned)
- [Credits](#credits)
- [License](#license)

---

## Features

| Capability | Implementation |
|---|---|
| **Text chat** | Phi-4 Multimodal Instruct, Q4_K_M quantization, 2 048-token context |
| **Image understanding** | mtmd vision projector, multimodal Phi-4 |
| **PDF analysis** | Text extraction via `syncfusion_flutter_pdf`, prepended as context |
| **Voice input** | On-device Sherpa ONNX (streaming Paraformer) |
| **Read aloud** | System TTS with language auto-detection |
| **Semantic index** | all-MiniLM-L6-v2 embeddings + ObjectBox HNSW vector store (retrieval not yet connected to chat) |
| **Local persistence** | SQLite for conversations & messages; ObjectBox for vectors |
| **Background model download** | Pause / resume / retry via `background_downloader` |
| **Token streaming UI** | Dart isolate → SendPort → broadcast stream → Markdown bubble |

Models are **not bundled** — they're downloaded at first launch (~3 GB total). The app boots in under a second; the LLM warms up the first time you tap "Send".

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────┐
│                    Flutter UI                       │
│  (ChatScreen, OnboardingScreen, SettingsScreen)     │
├─────────────────────────────────────────────────────┤
│              Riverpod Providers                     │
│  (chatControllerProvider, llmServiceProvider, ...)  │
├─────────────────────────────────────────────────────┤
│                    Services                         │
│  LlmService │ RagService │ DatabaseService │ ...    │
├─────────────────────────────────────────────────────┤
│               LlamaBridge (Dart)                    │
│        Spawns isolate, manages lifecycle            │
├─────────────────────────────────────────────────────┤
│             Dart FFI (llama_ffi.dart)               │
│     DynamicLibrary.process() / .open()              │
├─────────────────────────────────────────────────────┤
│           C++ Bridge (llama_bridge.cpp)             │
│     Wraps llama.cpp, mtmd, chat templates           │
├─────────────────────────────────────────────────────┤
│              llama.cpp / ggml / mtmd                │
│   Static libs (iOS) or shared libs (Android)        │
│         Metal GPU (iOS) / CPU (Android)             │
└─────────────────────────────────────────────────────┘
```

State management is **Riverpod**. Navigation is **GoRouter**. The C++ bridge code is **identical between iOS and Android** — the only difference is how it's linked.

---

## Quick Start

```bash
# 1. Clone
git clone https://github.com/<you>/flutter-local-llm.git
cd flutter-local-llm

# 2. Install Flutter deps
flutter pub get

# 3. iOS: install pods
cd ios && pod install && cd ..

# 4. Run on a physical device (highly recommended)
flutter run -d <device-id>
```

On first launch you'll be taken to the chat screen with a "Set up your model" button. Tap it to download the Phi-4 weights (~2.3 GB) and vision adapter (~585 MB). Once both are present the LLM warms up automatically and you can chat.

---

## On-Device LLM

### The Model

- **Phi-4 Multimodal Instruct** — 5.6B parameters in the full model (3.8B language model plus vision and speech components), `phi3` architecture in GGUF
- Quantization: **Q4_K_M** (~2.3 GB)
- Vision projector: **phi4-mm-omni.gguf** (~585 MB)
- Context window: 131 072 tokens (model max); the app uses **2 048** to stay within phone memory limits
- Chat template: embedded in GGUF metadata, auto-detected by llama.cpp
- EOG tokens: `<|endoftext|>` (199 999), `<|end|>` (200 020)

This project uses a [pre-quantized fork](https://huggingface.co/ShayanCyan/phi4-multimodal-quantisized-gguf) hosted on HuggingFace.

### Building the C++ Libraries

You don't strictly *need* to rebuild — the repo includes pre-compiled artifacts. But if you want to rebuild (newer llama.cpp, different quant, different target), here's how.

#### iOS — Real Device (arm64)

```bash
cmake -B build-ios \
  -DCMAKE_TOOLCHAIN_FILE="ios.toolchain.cmake" \
  -DPLATFORM=OS64 \
  -DGGML_METAL=ON \
  -DGGML_SVE=OFF -DGGML_NATIVE=OFF -DGGML_AVX=OFF -DGGML_AVX2=OFF -DGGML_FMA=OFF \
  -DBUILD_SHARED_LIBS=OFF \
  -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_SERVER=OFF \
  -DCMAKE_DISABLE_FIND_PACKAGE_OpenSSL=TRUE \
  -DCMAKE_DISABLE_FIND_PACKAGE_CURL=TRUE \
  -DCMAKE_IGNORE_PATH=/opt/homebrew

cmake --build build-ios --config Release --target ggml
cmake --build build-ios --config Release --target llama
cmake --build build-ios --config Release --target mtmd
```

Outputs: `libggml.a`, `libggml-base.a`, `libggml-cpu.a`, `libggml-blas.a`, `libggml-metal.a`, `libllama.a`, `libmtmd.a`.

#### iOS — Simulator (arm64, no Metal)

```bash
cmake -B build-sim \
  -DCMAKE_TOOLCHAIN_FILE="ios.toolchain.cmake" \
  -DPLATFORM=SIMULATORARM64 \
  -DGGML_METAL=OFF \
  # ... rest same as device
```

#### Metal Shader

The Metal shader source is **embedded directly** into `libggml-metal.a` at build time. At runtime, ggml compiles it via `[device newLibraryWithSource:...]`. No separate `.metallib` file is loaded by the runtime.

> The `ggml-metal.metallib` file in the iOS bundle is dead weight from an earlier integration — Xcode still requires it to exist as a Copy Bundle Resource, but nothing reads it. Keep it; removing it requires editing `project.pbxproj`.

#### xcframework Packaging

```bash
xcodebuild -create-xcframework \
  -library build-ios/ggml/src/libggml.a \
  -library build-sim/ggml/src/libggml.a \
  -output xcframeworks/libggml.xcframework

# Repeat for libggml-base, libggml-cpu, libggml-blas, libllama, libmtmd
```

`libggml-metal.a` is **device-only** (no simulator variant) and linked as a loose static archive with `PLATFORM_FILTER = ios` in the Xcode project.

#### Android — arm64-v8a

```bash
export ANDROID_NDK=~/Library/Android/sdk/ndk/28.2.13676358

cmake -B build-android \
  -DCMAKE_TOOLCHAIN_FILE=$ANDROID_NDK/build/cmake/android.toolchain.cmake \
  -DANDROID_ABI=arm64-v8a \
  -DANDROID_PLATFORM=android-26 \
  -DGGML_METAL=OFF -DGGML_NEON=ON -DGGML_ARM_FMA=ON \
  -DBUILD_SHARED_LIBS=ON \
  # ... same disabled flags as iOS

cmake --build build-android --config Release --target ggml llama mtmd
```

Outputs: `libggml.so`, `libggml-base.so`, `libggml-cpu.so`, `libllama.so`, `libmtmd.so` — copy into `android/app/src/main/jniLibs/arm64-v8a/`.

### iOS Native Setup (step-by-step in Xcode)

The `.xcframeworks`, the C++ bridge source, the headers, and the entitlements all live in the repo. Here's how to wire them into the Xcode Runner target by hand (you only need this if you're starting from a blank Flutter project — this repo's `project.pbxproj` is already configured).

#### Folder layout

```
ios/
├── Frameworks/
│   ├── libggml.xcframework          ← device + simulator
│   ├── libggml-base.xcframework
│   ├── libggml-cpu.xcframework
│   ├── libggml-blas.xcframework
│   ├── libllama.xcframework
│   ├── libmtmd.xcframework
│   └── libggml-metal.a              ← device only
├── llama_bridge.cpp                 ← compiled in Runner target
├── llama_bridge.h
├── ggml-metal.metallib              ← Copy Bundle Resources (unused at runtime)
└── Runner/
    ├── BridgeHeaders/               ← llama.h, ggml.h, mtmd.h, clip.h, ...
    ├── Runner.entitlements          ← memory entitlements
    └── Info.plist
```

#### Step-by-step in Xcode

1. **Open `ios/Runner.xcworkspace`** (not `.xcodeproj` — Pods need the workspace).
2. **Add the xcframeworks**:
   - Select the **Runner** target → **General** tab → **Frameworks, Libraries, and Embedded Content**.
   - Click `+` → **Add Other → Add Files** → select all six `.xcframework` folders from `ios/Frameworks/`.
   - Set each one to **Do Not Embed** (they're static archives, not dynamic frameworks).
3. **Add `libggml-metal.a`** the same way, but set its **PLATFORM_FILTER** to `ios` (device only). In the project file you'll see:
   ```
   { isa = PBXBuildFile; settings = { ATTRIBUTES = (Required, ); PLATFORM_FILTER = ios; }; }
   ```
4. **Add the bridge source**:
   - Right-click the **Runner** group → **Add Files to "Runner"** → select `ios/llama_bridge.cpp` and `ios/llama_bridge.h`.
   - Make sure **Target Membership** is checked for **Runner**.
5. **Add the bundle resource**: drag `ios/ggml-metal.metallib` into the Runner group as a Copy Bundle Resource.
6. **Set Build Settings** on the Runner target:

| Setting                       | Value                              | Why                                                  |
| ----------------------------- | ---------------------------------- | ---------------------------------------------------- |
| `CLANG_CXX_LANGUAGE_STANDARD` | `c++17`                            | llama.cpp requires C++17                             |
| `HEADER_SEARCH_PATHS`         | `$(SRCROOT)/Runner/BridgeHeaders`  | Find llama.h, ggml.h, mtmd.h                         |
| `STRIP_STYLE`                 | `debugging`                        | Preserve external symbols for `dlsym` (Dart FFI)     |
| `STRIP_INSTALLED_PRODUCT`     | `NO`                               | Prevent Archive's post-link strip                    |
| `CODE_SIGN_ENTITLEMENTS`      | `Runner/Runner.entitlements`       | Memory entitlements for large models                 |
| `IPHONEOS_DEPLOYMENT_TARGET`  | `16.0`                             | Required by `background_downloader` and modern pods  |

7. **Entitlements** (`Runner/Runner.entitlements`):
   ```xml
   <key>com.apple.developer.kernel.increased-memory-limit</key>
   <true/>
   <key>com.apple.developer.kernel.extended-virtual-addressing</key>
   <true/>
   ```
   Required because Phi-4 Q4_K_M is ~2.3 GB and gets `mmap`'d into the process address space.

8. **Info.plist** — add usage descriptions:
   ```xml
   <key>NSCameraUsageDescription</key>
   <string>Take photos to share with the AI assistant.</string>
   <key>NSPhotoLibraryUsageDescription</key>
   <string>Attach photos from your library to chat with the AI assistant.</string>
   <key>NSMicrophoneUsageDescription</key>
   <string>Speak to the AI assistant using voice input.</string>
   ```

9. **Symbol visibility** — all C bridge functions use the `LLAMA_EXPORT` macro:
   ```c
   #define LLAMA_EXPORT \
       __attribute__((visibility("default"))) \
       __attribute__((used))
   ```
   This prevents the compiler and linker from dead-stripping functions that are only referenced at runtime via `dlsym`. Combined with `STRIP_STYLE = debugging`, your symbols survive into TestFlight builds.

### Android Native Setup

Android is dramatically simpler — Gradle + CMake do most of the work.

```
android/app/src/main/
├── jniLibs/arm64-v8a/
│   ├── libllama.so
│   ├── libggml.so
│   ├── libggml-base.so
│   ├── libggml-cpu.so
│   └── libmtmd.so
└── cpp/
    ├── CMakeLists.txt
    ├── llama_bridge.cpp             ← same source as iOS
    └── include/                     ← llama.h, ggml.h, mtmd.h, clip.h
```

**`CMakeLists.txt`** builds `libllama_bridge.so`, links it against the five prebuilt `.so` files, and exposes the same C ABI Dart expects:

```cmake
cmake_minimum_required(VERSION 3.18)
project(llama_bridge)

add_library(llama_bridge SHARED llama_bridge.cpp)

set(JNI_DIR ${CMAKE_SOURCE_DIR}/../jniLibs/${ANDROID_ABI})

add_library(llama     SHARED IMPORTED)
add_library(ggml      SHARED IMPORTED)
add_library(ggml_base SHARED IMPORTED)
add_library(ggml_cpu  SHARED IMPORTED)
add_library(mtmd      SHARED IMPORTED)

set_target_properties(llama     PROPERTIES IMPORTED_LOCATION ${JNI_DIR}/libllama.so)
set_target_properties(ggml      PROPERTIES IMPORTED_LOCATION ${JNI_DIR}/libggml.so)
set_target_properties(ggml_base PROPERTIES IMPORTED_LOCATION ${JNI_DIR}/libggml-base.so)
set_target_properties(ggml_cpu  PROPERTIES IMPORTED_LOCATION ${JNI_DIR}/libggml-cpu.so)
set_target_properties(mtmd      PROPERTIES IMPORTED_LOCATION ${JNI_DIR}/libmtmd.so)

target_include_directories(llama_bridge PRIVATE
    ${CMAKE_SOURCE_DIR}
    ${CMAKE_SOURCE_DIR}/include
)

target_link_libraries(llama_bridge llama ggml ggml_base ggml_cpu mtmd android log)
target_compile_features(llama_bridge PRIVATE cxx_std_17)
```

**`android/app/build.gradle.kts`** wires CMake into the Flutter build:

```kotlin
android {
    defaultConfig {
        minSdk = 26
        multiDexEnabled = true

        ndk { abiFilters += setOf("arm64-v8a") }

        externalNativeBuild {
            cmake {
                cppFlags += "-std=c++17"
                arguments += listOf(
                    "-DANDROID_STL=c++_shared",
                    "-DANDROID_ABI=arm64-v8a"
                )
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    packaging {
        jniLibs.pickFirsts.add("lib/**/libc++_shared.so")
    }
}
```

**`AndroidManifest.xml`** — declare the permissions the app actually uses:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
<uses-permission android:name="android.permission.RECORD_AUDIO"/>
<uses-permission android:name="android.permission.CAMERA"/>
<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC"/>
<uses-feature android:name="android.hardware.camera" android:required="false"/>
```

### Dart FFI Bridge

[`lib/core/llama/llama_ffi.dart`](lib/core/llama/llama_ffi.dart) defines C-to-Dart type mappings and a singleton that looks up the seven exported functions:

```dart
class LlamaFFI {
  static LlamaFFI get instance => _instance ??= LlamaFFI._();

  LlamaFFI._() {
    _lib = Platform.isIOS
        ? DynamicLibrary.process()                      // statically linked in Runner binary
        : DynamicLibrary.open('libllama_bridge.so');    // Android shared lib
    _bind();
  }
}
```

On iOS, `DynamicLibrary.process()` calls `dlsym(RTLD_DEFAULT, name)` which searches the main executable's symbol table. This is why `STRIP_STYLE = debugging` is critical: without it, Xcode's archive step strips the names from the symbol table and `dlsym` returns null at runtime — your app launches fine but generation silently fails.

### Isolate Architecture

LLM inference is CPU/GPU-intensive and would block the UI if it ran on the main isolate. The bridge spawns a dedicated isolate for all native calls:

```dart
@pragma('vm:entry-point')  // prevents AOT tree-shaker from stripping
void _isolateMain(_InitArgs args) {
  // 1. Send ReceivePort back to main isolate (handshake)
  args.mainPort.send(receivePort.sendPort);

  // 2. Look up FFI symbols
  final ffi = LlamaFFI.instance;

  // 3. Call llama_bridge_init (synchronous, takes 3–60 s on first run)
  final ctx = ffi.init(modelPath, mmprojPath, nCtx, nThreads, useMetal);

  // 4. Set up NativeCallable for token streaming
  final nativeCallback = NativeCallable<TokenCallbackC>.isolateLocal(onToken);

  // 5. Listen for messages from main isolate
  receivePort.listen((msg) {
    switch (msg) {
      case _InferText m:     ffi.inferText(...); mainPort.send(DoneEvent());
      case _InferWithImages: ffi.inferWithImages(...); mainPort.send(DoneEvent());
      case _Reset:           ffi.resetContext(ctx);
      case _Shutdown:        ffi.free(ctx); receivePort.close();
    }
  });
}
```

### Token Streaming Flow

```
User taps Send
    │
    ▼
ChatController.sendMessage()
    │
    ▼
LlmService.sendText(userText, history, systemPrompt, ...)
    │  sends _InferText to isolate via SendPort
    ▼
Isolate: ffi.inferText(ctx, ..., callback, ...)
    │
    ▼
C++: llama_bridge_infer_text()
    │  tokenizes prompt via model's chat template
    │  evaluates prompt in batches (llama_decode)
    │  enters generation loop:
    │
    ├──▶ For each token:
    │      llama_sampler_sample() → token_id
    │      llama_token_to_piece() → "Hello"
    │      callback("Hello", user_data)
    │          │
    │          ▼
    │      Dart onToken() — runs in isolate:
    │        mainPort.send(TokenEvent("Hello"))
    │          │
    │          ▼
    │      Main isolate: LlmService._eventController.add(TokenEvent("Hello"))
    │          │
    │          ▼
    │      ChatController._onLlmEvent → state.streamingText += "Hello"
    │          │
    │          ▼
    │      Riverpod rebuilds the bubble → user sees "Hello" appear
    │
    ▼
C++ returns → Dart sends DoneEvent → ChatController saves message to DB
```

---

## Model Download & Storage

Models are downloaded at runtime using [`background_downloader`](https://pub.dev/packages/background_downloader), which supports pause, resume, and OS-level background execution.

| File                     | Size    | Source |
| ------------------------ | ------- | ------ |
| `phi4-mm-Q4_K_M.gguf`    | ~2.3 GB | [HuggingFace](https://huggingface.co/ShayanCyan/phi4-multimodal-quantisized-gguf) |
| `phi4-mm-vision-q8.gguf` | ~585 MB | Same repo (saved on the device as `phi4-mm-omni.gguf`) |
| STT model archive        | ~100 MB | [Sherpa ONNX releases](https://github.com/k2-fsa/sherpa-onnx/releases) |

**Storage paths:**

```
ApplicationDocumentsDirectory/
├── assets/models/llm/
│   ├── phi4-mm-Q4_K_M.gguf        ← main LLM weights
│   └── phi4-mm-omni.gguf          ← vision projector
├── assets/models/
│   └── sherpa-onnx-streaming-paraformer-bilingual-zh-en/
│       ├── encoder.int8.onnx
│       ├── decoder.int8.onnx
│       └── tokens.txt
├── embedder/
│   ├── model.onnx                 ← all-MiniLM-L6-v2 (bundled as asset)
│   ├── model.onnx_data
│   └── vocab.txt
├── attachments/                   ← persisted images & PDFs
├── objectbox/                     ← vector DB
└── llm_debug.log                  ← FileLogger output
```

Download state survives process death — `DownloadStateService` persists per-file phase (`notStarted → downloading → paused → processing → completed → failed`) and progress to `SharedPreferences`. On cold start, `DownloadService.initializeAndResume()` reconciles persisted state with what `background_downloader` thinks is going on.

---

## Chat & Conversation Storage

Chat history is stored in **SQLite** via `sqflite`:

```sql
CREATE TABLE conversations (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  name          TEXT NOT NULL DEFAULT '',
  createdAt     TEXT NOT NULL,
  updatedAt     TEXT NOT NULL,
  category      TEXT NOT NULL DEFAULT 'personal',
  isManualSpace INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE messages (
  id              INTEGER PRIMARY KEY AUTOINCREMENT,
  conversationId  INTEGER NOT NULL,
  content         TEXT NOT NULL,
  sender          TEXT NOT NULL,       -- 'user' | 'ai'
  timestamp       TEXT NOT NULL,
  isVectorized    INTEGER NOT NULL DEFAULT 0,
  FOREIGN KEY (conversationId) REFERENCES conversations(id) ON DELETE CASCADE
);

CREATE TABLE attachments (
  id            TEXT PRIMARY KEY,
  messageId     INTEGER,
  type          TEXT NOT NULL,        -- 'photo' | 'file' | 'voice' | ...
  filePath      TEXT,
  url           TEXT,
  thumbnail     TEXT,
  transcript    TEXT,
  FOREIGN KEY (messageId) REFERENCES messages (id) ON DELETE CASCADE
);
```

Conversations are auto-created on the first message. The AI response is persisted only after the `DoneEvent` arrives, so a crash mid-stream won't leave a half-saved bubble.

---

## RAG — Retrieval-Augmented Generation

The app embeds every message on the device and stores the vectors in a local vector database, so past conversations can be searched by meaning.

> **Status:** indexing runs in the background. `RagService` implements retrieval and prompt building, but the chat does not call it yet, so replies use only the current conversation.

### Embedding Model

- **all-MiniLM-L6-v2** — a 384-dimensional sentence transformer
- Runs on-device via **ONNX Runtime** (`onnxruntime_v2`)
- Tokenizer: BERT WordPiece (`dart_bert_tokenizer`, max_length = 128)
- Model files bundled as Flutter assets, copied to Documents on first launch
- Output: L2-normalized embeddings (cosine distance ≡ dot product)

### Vector Store (ObjectBox HNSW)

```dart
@Entity()
class MessageVector {
  @Id() int id;
  int sqfliteMessageId;
  int conversationId;
  String content;

  @HnswIndex(
    dimensions: 384,
    distanceType: VectorDistanceType.cosine,
    neighborsPerNode: 16,
    indexingSearchCount: 200,
  )
  @Property(type: PropertyType.floatVector)
  List<double>? embedding;

  int timestampMs;
}
```

`VectorSyncService` polls every 3 minutes for unvectorized messages, embeds them in batches of 5, and stores vectors in ObjectBox.

### Retrieval Flow (implemented, not yet connected to chat)

```
User sends message
    │
    ▼
RagService.retrieveContextForText(text, conversationId)
    │
    ├── EmbeddingService.embed(text)               → 384-dim vector
    ├── VectorStoreService.search(vec, topK=5)     → HNSW nearest neighbors
    ├── DatabaseService.getMessagesByIds(ids)      → full ChatMessage rows
    │
    └── Returns context string → can be prepended to system prompt
```

---

## Speech-to-Text

On-device speech recognition using [Sherpa ONNX](https://github.com/k2-fsa/sherpa-onnx) — streaming Paraformer bilingual Mandarin/English.

- Model downloaded at runtime (~100 MB compressed `.tar.bz2`)
- Sample rate: 16 kHz
- Recording via the `record` plugin
- Real-time partial transcripts streamed to the UI
- Lazy init: the recognizer is built only after the model files are present, so the app starts instantly even before STT is downloaded

---

## Text-to-Speech

System TTS via `flutter_tts` with language auto-detection:

- Chinese text (Unicode range `一–龥`) → `zh-CN`
- Default → `en-US`
- Numbers normalized digit-by-digit ("300" → "three zero zero")
- Long-press any AI bubble to **copy / read aloud / stop**

---

## Attachments (Images & PDFs)

- **Images**: picked via `image_picker`, routed through `llama_bridge_infer_with_images` for multimodal inference
- **PDFs**: text extracted via `syncfusion_flutter_pdf`, capped at 4 000 characters, appended as a fenced code block in the user's message
- Max **2** attachments per message
- Files persisted to `ApplicationDocumentsDirectory/attachments/`
- Rendered in the bubble as 160×160 thumbnails (images) or filename chips (PDFs)

---

## State Management (Riverpod)

The app uses Riverpod — no Stacked, no Bloc, no GetX. The pattern is:

- **`Provider`** for stateless services (`DatabaseService`, `PdfTextService`)
- **`FutureProvider`** for services with async init (`EmbeddingService`, `VectorStoreService`, `DownloadService`)
- **`StateNotifierProvider`** for UI controllers (`ChatController`, `OnboardingController`, `SettingsController`)
- **`ChangeNotifierProvider`** for `LlmService` (it exposes a stable broadcast stream that consumers listen to directly)

Controllers compose other providers through their constructor:

```dart
final chatControllerProvider =
    StateNotifierProvider<ChatController, ChatState>((ref) {
  // IMPORTANT: use read, not watch. LlmService is a ChangeNotifier that
  // notifies on every state change (including every token). Watching would
  // destroy and recreate the controller mid-stream, wiping the message list.
  final llm = ref.read(llmServiceProvider);
  final db = ref.read(databaseServiceProvider);
  final attachments = ref.read(attachmentStorageServiceProvider);
  final pdf = ref.read(pdfTextServiceProvider);
  return ChatController(llm, db, attachments, pdf);
});
```

That `read`-not-`watch` comment is load-bearing. See [Troubleshooting](#troubleshooting--lessons-learned).

---

## Project Structure

```
lib/
├── core/
│   ├── constants/             # Model URLs, file names, system prompts
│   ├── enums/                 # MessageSender, InputType, DownloadPhase, ...
│   ├── extensions/            # DownloadPhase helpers
│   ├── llama/                 # FFI types + isolate-based bridge
│   │   ├── llama_ffi.dart     # C bindings + DynamicLibrary lookup
│   │   └── llama_bridge.dart  # Isolate spawn, event stream, public API
│   ├── models/                # ChatMessage, Conversation, Attachment
│   │   └── objectbox/         # MessageVector entity
│   ├── providers/             # Single source of truth for DI
│   │   └── providers.dart
│   └── services/              # LLM, DB, download, RAG, STT, TTS, ...
├── features/
│   ├── chat/                  # Chat screen, controller, message bubble
│   ├── conversations/         # Drawer with history + swipe-to-delete
│   ├── onboarding/            # Model download cards
│   ├── settings/              # Model status + STT download UI
│   └── voice/                 # Voice input bottom sheet
├── shared/
│   ├── theme/                 # Claude-inspired warm light theme
│   └── widgets/               # Model-not-ready dialog, ...
├── router.dart                # GoRouter config
└── main.dart                  # ProviderScope + MaterialApp.router

ios/
├── Frameworks/                # xcframeworks + libggml-metal.a
├── llama_bridge.cpp           # C++ bridge (compiled into Runner)
├── llama_bridge.h
├── ggml-metal.metallib        # Copy Bundle Resource (unused)
└── Runner/
    ├── BridgeHeaders/         # llama.h, ggml.h, mtmd.h, clip.h
    ├── Runner.entitlements    # Memory entitlements
    └── Info.plist

android/app/src/main/
├── jniLibs/arm64-v8a/         # 5 prebuilt .so files
└── cpp/
    ├── CMakeLists.txt         # Builds libllama_bridge.so
    ├── llama_bridge.cpp       # Same C++ source as iOS
    └── include/               # Headers
```

---

## Build & Run

### Prerequisites

- Flutter SDK 3.10+ (stable channel)
- **Xcode 16+** (iOS) — deployment target 16.0
- **Android Studio with NDK 28+** (Android)
- **Physical device strongly recommended** — the iOS Simulator and Android emulator can technically run inference but are 5–20× slower than real hardware

### Run

```bash
# iOS
cd ios && pod install && cd ..
flutter run -d <iphone-id>

# Android
flutter run -d <android-id>

# Release builds
flutter build ipa
flutter build apk --release
```

### First launch

1. App boots to the **chat screen**.
2. Empty state shows a **"Set up your model"** button — tap it.
3. Onboarding shows two download cards (LLM, vision adapter). Tap **Download both**.
4. When both complete (~3 GB total), you're auto-routed back to chat.
5. First message takes **2–10 s** on iPhone (Metal shader compilation + model warmup). Subsequent messages stream in real time.
6. Optionally open the drawer → settings → download the **STT model** (~100 MB) for voice input.

---

## Troubleshooting & Lessons Learned

These are the issues I hit while building this. None of them are in any tutorial — saving you the days I lost.

### 1. TestFlight build runs but the LLM does nothing

**Symptom**: locally everything works; in TestFlight, `dlsym(RTLD_DEFAULT, 'llama_bridge_init')` returns null.

**Cause**: Xcode's Archive step runs `strip` on the binary, removing function names from the symbol table. `DynamicLibrary.process()` then can't find them.

**Fix**: in the Runner target's Release and Profile configs, set
```
STRIP_STYLE = debugging
STRIP_INSTALLED_PRODUCT = NO
```
Verify with:
```bash
nm <path-to-Runner-in-xcarchive> | grep llama_bridge_init
# Should show: T _llama_bridge_init  (capital T = external, visible to dlsym)
```

### 2. Tokens generate in the isolate but never reach the UI

**Symptom**: backend logs `onToken #1 "Hello"`, `#2 " world"`, then `DoneEvent` — but the bubble stays empty.

**Cause**: `LlmService.events` was returning `_bridge?.events ?? const Stream.empty()`. The `ChatController` subscribed to that stream in its constructor — **before** the bridge initialized. The subscription was on `Stream.empty()`, which never emits.

**Fix**: `LlmService` owns a long-lived `StreamController<LlamaEvent>.broadcast()`. The `events` getter always returns the same stream. When the bridge is created, its events are forwarded into the controller. Subscribers can listen any time.

### 3. ChatController disposed mid-stream, wiping the message list

**Symptom**: send a message, user bubble appears for a frame, then disappears. AI never responds.

**Cause**: `chatControllerProvider` used `ref.watch(llmServiceProvider)` — because `LlmService` is a `ChangeNotifier`, every `notifyListeners()` call (i.e. every token) caused the provider to rebuild, destroying the controller and recreating one with empty state.

**Fix**: use `ref.read(llmServiceProvider)` — service lookups don't need reactive rebuilding. UI reactivity comes from the controller's own `StateNotifier`.

### 4. `Bad state: Tried to use ChatController after dispose was called.`

**Cause**: a `state = ...` assignment ran after an async gap, by which time the user had navigated away and the controller was disposed.

**Fix**: check `mounted` before every `state =` assignment that follows an `await`:
```dart
final ok = await _llm.initializeIfReady();
if (!mounted) return;
state = state.copyWith(isModelLoading: false, modelReady: ok);
```

### 5. `NOT NULL constraint failed: conversations.updatedAt`

**Cause**: the schema requires `updatedAt`, but `Conversation.toMap()` only emitted it when non-null.

**Fix**: emit `updatedAt ?? createdAt` always. Don't trust callers to remember.

### 6. `pod install` fails: "no matching version for background_downloader"

**Cause**: `background_downloader` requires iOS 16+; the auto-assigned target is 13.

**Fix**: set `platform :ios, '16.0'` in `Podfile` AND `IPHONEOS_DEPLOYMENT_TARGET = 16.0` in `project.pbxproj` (all three build configs).

### 7. iOS build fails: `ggml-metal.metallib` not found

**Cause**: the file is referenced as a Copy Bundle Resource in the pbxproj but doesn't exist on disk.

**Fix**: either copy the `.metallib` from the prebuilt artifacts into `ios/`, or remove the reference from the pbxproj. The file isn't loaded at runtime — ggml compiles the embedded Metal source itself — but Xcode still wants the file present to satisfy the resource phase.

### 8. `dart run build_runner build` fails with `'dart compile' does not support build hooks`

**Cause**: Dart SDK 3.10's `dart compile` is stricter; newer `build_runner` (2.15+) pulls in `hooks` / `native_toolchain_c` packages that conflict.

**Fix**: pin `build_runner: 2.11.1`. Or skip codegen by copying the working `objectbox.g.dart` from another project (with the import path patched).

### 9. ObjectBox + Riverpod codegen pubspec conflict

**Cause**: `objectbox_generator ^5.2.0` needs `build ^4.0.0`; `riverpod_generator <3.0.0-dev.17` needs `build ^2.0.0`.

**Fix**: skip `riverpod_generator` entirely — Riverpod works fine without codegen for a project this size. Drop it from `dev_dependencies`.

---

## Credits

- [llama.cpp](https://github.com/ggml-org/llama.cpp) — the engine
- [Phi-4 Multimodal](https://huggingface.co/microsoft/Phi-4-multimodal-instruct) — the model
- [ShayanCyan/phi4-multimodal-quantisized-gguf](https://huggingface.co/ShayanCyan/phi4-multimodal-quantisized-gguf) — GGUF quants
- [Sherpa ONNX](https://github.com/k2-fsa/sherpa-onnx) — STT
- [ObjectBox](https://objectbox.io/) — vector DB
- [all-MiniLM-L6-v2](https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2) — embeddings

---

## License

MIT. Do whatever you want with this. If it helps you ship something, a star is appreciated.
