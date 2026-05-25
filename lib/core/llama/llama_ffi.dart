import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

final class LlamaBridgeContext extends Opaque {}

// ── Callback ──────────────────────────────────────────────────────────────────
typedef TokenCallbackC = Bool Function(Pointer<Utf8>, Pointer<Void>);
typedef TokenCallbackDart = bool Function(Pointer<Utf8>, Pointer<Void>);

// ── Native (C) signatures ─────────────────────────────────────────────────────
typedef _InitC = Pointer<LlamaBridgeContext> Function(
    Pointer<Utf8>, Pointer<Utf8>, Int32, Int32, Bool);

// typedef _InferTextC = Bool Function(Pointer<LlamaBridgeContext>, Pointer<Utf8>,
//     Int32, Float, Pointer<NativeFunction<TokenCallbackC>>, Pointer<Void>);

typedef _InferTextC = Bool Function(
    Pointer<LlamaBridgeContext>,
    Pointer<Utf8>, // system_prompt
    Pointer<Utf8>, // messages_json
    Int32,
    Float,
    Float,
    Float, // max_tokens, temp, top_p, repeat_penalty
    Pointer<NativeFunction<TokenCallbackC>>,
    Pointer<Void>);

// typedef _InferMultimodalC = Bool Function(
//     Pointer<LlamaBridgeContext>,
//     Pointer<Utf8>,
//     Pointer<Uint8>,
//     Int32,
//     Int32,
//     Int32,
//     Float,
//     Pointer<NativeFunction<TokenCallbackC>>,
//     Pointer<Void>);

// typedef _InferMultimodalC = Bool Function(
//     Pointer<LlamaBridgeContext>,
//     Pointer<Utf8>, // system_prompt
//     Pointer<Utf8>, // messages_json
//     Pointer<Utf8>, // image_path
//     Int32,
//     Float,
//     Float,
//     Float,
//     Pointer<NativeFunction<TokenCallbackC>>,
//     Pointer<Void>);

typedef _InferWithImagesC = Bool Function(
    Pointer<LlamaBridgeContext>,
    Pointer<Utf8>, // system_prompt
    Pointer<Utf8>, // messages_json
    Pointer<Utf8>, // user_text
    Pointer<Pointer<Utf8>>, // image_paths array
    Int32, // n_images
    Int32,
    Float,
    Float,
    Float, // max_tokens, temp, top_p, repeat_penalty
    Pointer<NativeFunction<TokenCallbackC>>,
    Pointer<Void>);

typedef _ResetC = Void Function(Pointer<LlamaBridgeContext>);
typedef _FreeC = Void Function(Pointer<LlamaBridgeContext>);
typedef _CtxUsedC = Int32 Function(Pointer<LlamaBridgeContext>);
typedef _CtxSizeC = Int32 Function(Pointer<LlamaBridgeContext>);

// ── Dart signatures ───────────────────────────────────────────────────────────
typedef _InitDart = Pointer<LlamaBridgeContext> Function(
    Pointer<Utf8>, Pointer<Utf8>, int, int, bool);

// typedef _InferTextDart = bool Function(
//     Pointer<LlamaBridgeContext>,
//     Pointer<Utf8>,
//     int,
//     double,
//     Pointer<NativeFunction<TokenCallbackC>>,
//     Pointer<Void>);
typedef _InferTextDart = bool Function(
    Pointer<LlamaBridgeContext>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    int,
    double,
    double,
    double,
    Pointer<NativeFunction<TokenCallbackC>>,
    Pointer<Void>);

// typedef _InferMultimodalDart = bool Function(
//     Pointer<LlamaBridgeContext>,
//     Pointer<Utf8>,
//     Pointer<Uint8>,
//     int,
//     int,
//     int,
//     double,
//     Pointer<NativeFunction<TokenCallbackC>>,
//     Pointer<Void>);

// typedef _InferMultimodalDart = bool Function(
//     Pointer<LlamaBridgeContext>,
//     Pointer<Utf8>,
//     Pointer<Utf8>,
//     Pointer<Utf8>,
//     int,
//     double,
//     double,
//     double,
//     Pointer<NativeFunction<TokenCallbackC>>,
//     Pointer<Void>);

typedef _InferWithImagesDart = bool Function(
    Pointer<LlamaBridgeContext>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Pointer<Utf8>>,
    int,
    int,
    double,
    double,
    double,
    Pointer<NativeFunction<TokenCallbackC>>,
    Pointer<Void>);

typedef _ResetDart = void Function(Pointer<LlamaBridgeContext>);
typedef _FreeDart = void Function(Pointer<LlamaBridgeContext>);
typedef _CtxUsedDart = int Function(Pointer<LlamaBridgeContext>);
typedef _CtxSizeDart = int Function(Pointer<LlamaBridgeContext>);

// ── FFI Singleton ─────────────────────────────────────────────────────────────
class LlamaFFI {
  static LlamaFFI? _instance;
  static LlamaFFI get instance => _instance ??= LlamaFFI._();

  late final DynamicLibrary _lib;

  late final _InitDart init;
  late final _InferTextDart inferText;
  // late final _InferMultimodalDart inferMultimodal;
  late final _InferWithImagesDart inferWithImages;
  late final _ResetDart resetContext;
  late final _FreeDart free;
  late final _CtxUsedDart getContextUsed;
  late final _CtxSizeDart getContextSize;

  LlamaFFI._() {
    _lib = Platform.isIOS
        ? DynamicLibrary.process()
        : DynamicLibrary.open('libllama_bridge.so');
    _bind();
  }

  void _bind() {
    init = _lib.lookupFunction<_InitC, _InitDart>('llama_bridge_init');
    inferText = _lib
        .lookupFunction<_InferTextC, _InferTextDart>('llama_bridge_infer_text');
    // inferMultimodal =
    //     _lib.lookupFunction<_InferMultimodalC, _InferMultimodalDart>(
    //         'llama_bridge_infer_multimodal');

    inferWithImages =
        _lib.lookupFunction<_InferWithImagesC, _InferWithImagesDart>(
            'llama_bridge_infer_with_images');
    resetContext =
        _lib.lookupFunction<_ResetC, _ResetDart>('llama_bridge_reset_context');
    free = _lib.lookupFunction<_FreeC, _FreeDart>('llama_bridge_free');
    getContextUsed = _lib.lookupFunction<_CtxUsedC, _CtxUsedDart>(
        'llama_bridge_get_context_used');
    getContextSize = _lib.lookupFunction<_CtxSizeC, _CtxSizeDart>(
        'llama_bridge_get_context_size');
  }
}
