import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import 'package:flutter_local_llm/core/services/file_logger.dart';
import 'llama_ffi.dart';

/// Internal wire message used by the LLM isolate to tunnel log lines back to
/// the main isolate so they end up in FileLogger. Not part of the public
/// LlamaEvent API — consumers of `events` should never see this.
class _IsolateLogLine {
  final String line;
  const _IsolateLogLine(this.line);
}

// Message model
class ChatMessage {
  final String role;
  final String content;
  const ChatMessage({required this.role, required this.content});

  Map<String, String> toJson() => {'role': role, 'content': content};
}

// ─── Events streamed back to UI ───────────────────────────────────────────────

sealed class LlamaEvent {}

class TokenEvent extends LlamaEvent {
  final String token;
  TokenEvent(this.token);
}

class DoneEvent extends LlamaEvent {}

class ErrorEvent extends LlamaEvent {
  final String error;
  ErrorEvent(this.error);
}

// ─── Messages sent to isolate ─────────────────────────────────────────────────

sealed class _LlamaMsg {}

class _InferText extends _LlamaMsg {
  final String systemPrompt;
  final String messagesJson; // ← full history
  final int maxTokens;
  final double temperature;
  final double topP;
  final double repeatPenalty;
  _InferText(this.systemPrompt, this.messagesJson, this.maxTokens,
      this.temperature, this.topP, this.repeatPenalty);
}

String _escapeJson(String s) => s
    .replaceAll('\\', '\\\\')
    .replaceAll('"', '\\"')
    .replaceAll('\n', '\\n')
    .replaceAll('\t', '\\t');

String _buildJson(List<ChatMessage> msgs) =>
    '[${msgs.map((m) => '{"role":"${m.role}","content":"${_escapeJson(m.content)}"}').join(',')}]';

class _InferWithImages extends _LlamaMsg {
  final String systemPrompt;
  final String messagesJson; // history WITHOUT current user message
  final String userText; // current user text
  final List<String> imagePaths; // 1 or more
  final int maxTokens;
  final double temperature, topP, repeatPenalty;
  _InferWithImages(
      this.systemPrompt,
      this.messagesJson,
      this.userText,
      this.imagePaths,
      this.maxTokens,
      this.temperature,
      this.topP,
      this.repeatPenalty);
}

class _Reset extends _LlamaMsg {}

class _Shutdown extends _LlamaMsg {}

// ─── Init args passed to isolate ─────────────────────────────────────────────

class _InitArgs {
  final SendPort mainPort;
  final String modelPath;
  final String mmprojPath;
  final int nCtx;
  final int nThreads;
  final bool useMetal;

  _InitArgs({
    required this.mainPort,
    required this.modelPath,
    required this.mmprojPath,
    required this.nCtx,
    required this.nThreads,
    required this.useMetal,
  });
}

// ─── Public Bridge Class ─────────────────────────────────────────────────────

class LlamaBridge {
  late final Isolate _isolate;
  late final SendPort _toIsolate;
  late final ReceivePort _fromIsolate;

  final _eventController = StreamController<LlamaEvent>.broadcast();
  Stream<LlamaEvent> get events => _eventController.stream;

  LlamaBridge._();

  static Future<LlamaBridge> create({
    required String modelPath,
    required String mmprojPath,
    int nCtx = 4096,
    int nThreads = 6,
    bool useMetal = true,
  }) async {
    FileLogger.log('LlamaBridge.create: spawning isolate '
        'modelPath=$modelPath mmprojPath=$mmprojPath '
        'nCtx=$nCtx nThreads=$nThreads useMetal=$useMetal');

    final bridge = LlamaBridge._();
    bridge._fromIsolate = ReceivePort();

    final completer = Completer<SendPort>();

    bridge._fromIsolate.listen((msg) {
      if (msg is SendPort) {
        FileLogger.log('LlamaBridge.create: received SendPort handshake');
        completer.complete(msg);
      } else if (msg is _IsolateLogLine) {
        // Log messages tunneled from the isolate.
        FileLogger.log('[isolate] ${msg.line}');
      } else if (msg is LlamaEvent) {
        if (msg is ErrorEvent) {
          FileLogger.log('LlamaBridge: ErrorEvent -> ${msg.error}');
        } else if (msg is DoneEvent) {
          FileLogger.log('LlamaBridge: DoneEvent');
        }
        // TokenEvents are high-volume, don't log each one.
        bridge._eventController.add(msg);
      }
    });

    bridge._isolate = await Isolate.spawn(
      _isolateMain,
      _InitArgs(
        mainPort: bridge._fromIsolate.sendPort,
        modelPath: modelPath,
        mmprojPath: mmprojPath,
        nCtx: nCtx,
        nThreads: nThreads,
        useMetal: useMetal,
      ),
    );
    FileLogger.log(
        'LlamaBridge.create: isolate spawned, waiting for handshake');

    bridge._toIsolate = await completer.future;
    FileLogger.log('LlamaBridge.create: handshake complete, bridge ready');
    return bridge;
  }

  // ─── Public Methods ───────────────────────────────────────────────────────

  void inferText(
    String userMessage, {
    String systemPrompt = 'You are a helpful AI assistant.',
    List<ChatMessage> history = const [],
    int maxTokens = 512,
    double temperature = 0.7,
    double topP = 0.9,
    double repeatPenalty = 1.1,
  }) {
    // Build JSON manually to avoid needing dart:convert import issues
    final msgs = [...history, ChatMessage(role: 'user', content: userMessage)];
    final json =
        '[${msgs.map((m) => '{"role":"${m.role}","content":"${_escapeJson(m.content)}"}').join(',')}]';

    _toIsolate.send(_InferText(
        systemPrompt, json, maxTokens, temperature, topP, repeatPenalty));
  }

  void inferWithImages(
    String userText,
    List<String> imagePaths, {
    String systemPrompt = 'You are a helpful AI assistant.',
    List<ChatMessage> history = const [],
    int maxTokens = 512,
    double temperature = 0.7,
    double topP = 0.9,
    double repeatPenalty = 1.1,
  }) {
    // History does NOT include current user message —
    // the C bridge adds it with the image markers
    _toIsolate.send(_InferWithImages(
        systemPrompt,
        _buildJson(history), // ← only past history
        userText,
        imagePaths,
        maxTokens,
        temperature,
        topP,
        repeatPenalty));
  }

  String _escapeJson(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll('"', '\\"')
      .replaceAll('\n', '\\n')
      .replaceAll('\t', '\\t');

  void resetContext() => _toIsolate.send(_Reset());

  Future<void> dispose() async {
    _toIsolate.send(_Shutdown());
    await Future.delayed(const Duration(milliseconds: 200));
    _isolate.kill(priority: Isolate.immediate);
    _fromIsolate.close();
    await _eventController.close();
  }
}

// ─── Isolate Entry Point ──────────────────────────────────────────────────────

// Required so the AOT tree-shaker does not strip this function in release mode.
@pragma('vm:entry-point')
void _isolateMain(_InitArgs args) {
  // Shorthand: send a log line back to the main isolate so it ends up in
  // FileLogger. Never throw from here — logging must not break the isolate.
  void isoLog(String line) {
    try {
      args.mainPort.send(_IsolateLogLine(line));
    } catch (_) {}
  }

  isoLog('isolate started');
  final receivePort = ReceivePort();
  args.mainPort.send(receivePort.sendPort); // handshake
  isoLog('handshake SendPort sent');

  final LlamaFFI ffi;
  try {
    ffi = LlamaFFI.instance;
    isoLog('LlamaFFI.instance OK');
  } catch (e, st) {
    isoLog('LlamaFFI.instance FAILED: $e\n$st');
    args.mainPort.send(ErrorEvent(
        'FFI symbol lookup failed (symbols stripped in release?): $e'));
    return;
  }

  // Validate model files exist on disk BEFORE handing paths to C — in release,
  // if the file is missing llama_load_model_from_file returns null silently
  // and the isolate enters the dead-queue bug described in review notes.
  try {
    final mf = File(args.modelPath);
    final vf = File(args.mmprojPath);
    final mfExists = mf.existsSync();
    final vfExists = vf.existsSync();
    final mfSize = mfExists ? mf.lengthSync() : -1;
    final vfSize = vfExists ? vf.lengthSync() : -1;
    isoLog('file check: model exists=$mfExists size=$mfSize '
        'path=${args.modelPath}');
    isoLog('file check: mmproj exists=$vfExists size=$vfSize '
        'path=${args.mmprojPath}');
    if (!mfExists || mfSize < 1024) {
      isoLog('ABORT: model file missing or truncated');
      args.mainPort.send(
          ErrorEvent('Model file missing or truncated at ${args.modelPath}'));
      return;
    }
  } catch (e) {
    isoLog('file check threw: $e');
  }

  // Initialize model
  isoLog('ffi.init: allocating paths');
  final modelPath = args.modelPath.toNativeUtf8();
  final mmprojPath = args.mmprojPath.toNativeUtf8();

  isoLog('ffi.init: calling C bridge (this may take 10-60s on first run)…');
  final ctx = ffi.init(
    modelPath,
    mmprojPath,
    args.nCtx,
    args.nThreads,
    args.useMetal,
  );
  isoLog(
      'ffi.init: returned ctx=${ctx.address == 0 ? "NULL" : "0x${ctx.address.toRadixString(16)}"}');

  calloc.free(modelPath);
  calloc.free(mmprojPath);

  if (ctx == nullptr) {
    isoLog('ABORT: llama_bridge_init returned NULL');
    args.mainPort.send(ErrorEvent('Failed to initialize model'));
    return;
  }

  // Native callback — called from C for each generated token
  // NativeCallable.isolateLocal is safe to call from C on this isolate's thread
  late NativeCallable<TokenCallbackC> nativeCallback;
  int tokenCount = 0;

  bool onToken(Pointer<Utf8> tokenPtr, Pointer<Void> _) {
    try {
      final token = tokenPtr.toDartString();
      tokenCount++;
      if (tokenCount <= 3 || tokenCount % 50 == 0) {
        isoLog('onToken #$tokenCount: "$token"');
      }
      args.mainPort.send(TokenEvent(token));
      return true; // return false to stop generation
    } catch (e) {
      isoLog('onToken threw: $e');
      return false;
    }
  }

  nativeCallback = NativeCallable<TokenCallbackC>.isolateLocal(
    onToken,
    exceptionalReturn: false,
  );

  isoLog('receivePort.listen installed, ready for messages');

  // Listen for messages from main isolate
  receivePort.listen((msg) {
    switch (msg) {
      case _InferText m:
        isoLog('_InferText received: max=${m.maxTokens} temp=${m.temperature} '
            'messagesJson.len=${m.messagesJson.length}');
        tokenCount = 0;
        final sys = m.systemPrompt.toNativeUtf8();
        final msgs = m.messagesJson.toNativeUtf8();
        isoLog('calling ffi.inferText…');
        final ok = ffi.inferText(ctx, sys, msgs, m.maxTokens, m.temperature,
            m.topP, m.repeatPenalty, nativeCallback.nativeFunction, nullptr);
        isoLog('ffi.inferText returned $ok, total tokens=$tokenCount');
        calloc.free(sys);
        calloc.free(msgs);
        args.mainPort.send(DoneEvent());

      case _InferWithImages m:
        isoLog('_InferWithImages received: n_images=${m.imagePaths.length} '
            'max=${m.maxTokens}');
        tokenCount = 0;
        final sys = m.systemPrompt.toNativeUtf8();
        final msgs = m.messagesJson.toNativeUtf8();
        final userText = m.userText.toNativeUtf8();

        // Allocate array of char* for image paths
        final pathPtrs = calloc<Pointer<Utf8>>(m.imagePaths.length);
        final nativePaths = m.imagePaths.map((p) => p.toNativeUtf8()).toList();
        for (int i = 0; i < nativePaths.length; i++) {
          pathPtrs[i] = nativePaths[i];
        }

        isoLog('calling ffi.inferWithImages…');
        final ok = ffi.inferWithImages(
            ctx,
            sys,
            msgs,
            userText,
            pathPtrs,
            m.imagePaths.length,
            m.maxTokens,
            m.temperature,
            m.topP,
            m.repeatPenalty,
            nativeCallback.nativeFunction,
            nullptr);
        isoLog('ffi.inferWithImages returned $ok, total tokens=$tokenCount');

        calloc.free(sys);
        calloc.free(msgs);
        calloc.free(userText);
        for (final p in nativePaths) {
          calloc.free(p);
        }
        calloc.free(pathPtrs);
        args.mainPort.send(DoneEvent());

      case _Reset _:
        isoLog('_Reset received');
        ffi.resetContext(ctx);

      case _Shutdown _:
        isoLog('_Shutdown received');
        nativeCallback.close();
        ffi.free(ctx);
        receivePort.close();
    }
  });
}
