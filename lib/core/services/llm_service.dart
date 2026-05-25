import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_llm/core/constants/file_names.dart';
import 'package:flutter_local_llm/core/services/file_logger.dart';
import 'package:path_provider/path_provider.dart';
import '../llama/llama_bridge.dart' hide ChatMessage;
import '../llama/llama_bridge.dart' as llama_bridge;
import '../models/chat_message.dart';

/// Maximum characters for user input (text + extracted PDF) sent in one message.
/// Aligns with on-device context; nCtx is 2048 tokens — reserve headroom for history/system.
const int kMaxUserInputCharacters = 8192;

/// Maximum attachments allowed per chat message (images + PDFs only).
const int kMaxChatAttachments = 8;

class LlmService extends ChangeNotifier {
  LlamaBridge? _bridge;
  StreamSubscription<LlamaEvent>? _bridgeSub;

  /// Stable broadcast stream that exists for the lifetime of the service.
  /// Subscribers can listen to this before the bridge is initialized; events
  /// from the bridge get forwarded once it comes up.
  final StreamController<LlamaEvent> _eventController =
      StreamController<LlamaEvent>.broadcast();

  bool _isInitialized = false;
  bool _isGenerating = false;
  String _streamBuffer = '';
  bool _disposeRequested = false;
  Future<void>? _initFuture;

  bool get isInitialized => _isInitialized;
  bool get isGenerating => _isGenerating;
  String get streamBuffer => _streamBuffer;

  Stream<LlamaEvent> get events => _eventController.stream;

  LlmService();

  Future<bool> initializeIfReady() async {
    FileLogger.log(
        'LlmService.initializeIfReady: enter, already=$_isInitialized');
    if (_isInitialized) return true;

    // Prevent concurrent init calls — reuse in-flight future.
    if (_initFuture != null) {
      FileLogger.log('LlmService.initializeIfReady: reusing in-flight future');
      await _initFuture;
      return _isInitialized;
    }

    final ready = await areModelFilesReady();
    FileLogger.log('LlmService.initializeIfReady: areModelFilesReady=$ready');
    if (!ready) return false;

    final paths = await resolveModelPaths();
    FileLogger.log('LlmService.initializeIfReady: model=${paths.modelPath}');
    FileLogger.log('LlmService.initializeIfReady: mmproj=${paths.mmprojPath}');
    _initFuture = initialize(
      modelPath: paths.modelPath,
      mmprojPath: paths.mmprojPath,
    );
    try {
      await _initFuture;
    } catch (e, st) {
      FileLogger.log('LlmService.initializeIfReady: initialize THREW $e\n$st');
    }
    _initFuture = null;
    FileLogger.log(
        'LlmService.initializeIfReady: done, isInitialized=$_isInitialized');
    return _isInitialized;
  }

  // TEMP: force CPU-only for TestFlight debugging. Revert to the
  // commented-out body once we've confirmed Metal is or isn't the issue.
  // bool get _shouldUseMetal => false;
  bool get _shouldUseMetal {
    if (!Platform.isIOS) return false;
    // Simulator check — kDebugMode alone isn't reliable
    // Best check is via dart:io
    return !Platform.environment.containsKey('SIMULATOR_DEVICE_NAME');
  }

  Future<void> initialize({
    required String modelPath,
    required String mmprojPath,
    int nCtx = 2048,
    int nThreads = 4,
  }) async {
    if (_isInitialized) return;

    FileLogger.log('LlmService.initialize: calling LlamaBridge.create '
        'useMetal=$_shouldUseMetal nCtx=$nCtx nThreads=$nThreads');
    final bridge = await LlamaBridge.create(
      modelPath: modelPath,
      mmprojPath: mmprojPath,
      nCtx: nCtx,
      nThreads: nThreads,
      useMetal: _shouldUseMetal,
    );
    FileLogger.log('LlmService.initialize: LlamaBridge.create returned');

    if (_disposeRequested) {
      bridge.dispose();
      _disposeRequested = false;
      FileLogger.log(
          'LlmService.initialize: dispose was requested, disposed bridge');
      return;
    }

    _bridge = bridge;
    // Forward bridge events into the stable broadcast stream AND keep the
    // service's own _isGenerating flag in sync so callers can re-send.
    _bridgeSub = bridge.events.listen((event) {
      if (event is DoneEvent || event is ErrorEvent) {
        if (_isGenerating) {
          _isGenerating = false;
          notifyListeners();
        }
      }
      _eventController.add(event);
    });
    _isInitialized = true;
    notifyListeners();
    FileLogger.log('LlmService.initialize: _isInitialized = true');
  }

  void sendText(
    String userText, {
    String systemPrompt = 'You are a helpful AI assistant.',
    List<ChatMessage> history = const [],
    int maxTokens = 256,
    double temperature = 0.7,
    double topP = 0.9,
    double repeatPenalty = 1.1,
  }) {
    FileLogger.log('LlmService.sendText: init=$_isInitialized '
        'gen=$_isGenerating userText.len=${userText.length} '
        'history.len=${history.length}');
    if (!_isInitialized || _isGenerating) {
      FileLogger.log(
          'LlmService.sendText: SKIPPED (not init or already generating)');
      return;
    }
    _isGenerating = true;
    notifyListeners();
    _streamBuffer = '';
    notifyListeners();

    final fullSystemPrompt =
        _appendMaxTokensInstruction(systemPrompt, maxTokens);
    _bridge!.inferText(
      userText,
      systemPrompt: fullSystemPrompt,
      history: _toBlridgeHistory(history),
      maxTokens: maxTokens,
      temperature: temperature,
      topP: topP,
      repeatPenalty: repeatPenalty,
    );
  }

  void sendWithImages(
    String userText,
    List<String> imagePaths, {
    String systemPrompt = 'You are a helpful AI assistant.',
    List<ChatMessage> history = const [],
    int maxTokens = 256,
    double temperature = 0.7,
    double topP = 0.9,
    double repeatPenalty = 1.1,
  }) {
    if (!_isInitialized || _isGenerating) return;
    _isGenerating = true;
    notifyListeners();
    _streamBuffer = '';
    notifyListeners();

    final fullSystemPrompt =
        _appendMaxTokensInstruction(systemPrompt, maxTokens);
    _bridge!.inferWithImages(
      userText,
      imagePaths,
      systemPrompt: fullSystemPrompt,
      history: _toBlridgeHistory(history),
      maxTokens: maxTokens,
      temperature: temperature,
      topP: topP,
      repeatPenalty: repeatPenalty,
    );
  }

  /// Converts model-layer [ChatMessage] list to llama_bridge [ChatMessage] list.
  static List<llama_bridge.ChatMessage> _toBlridgeHistory(
      List<ChatMessage> history) {
    return history
        .map((m) => llama_bridge.ChatMessage(
              role: m.sender.name == 'user' ? 'user' : 'assistant',
              content: m.content,
            ))
        .toList();
  }

  /// Appends an instruction so the model keeps its response within the max token limit.
  static String _appendMaxTokensInstruction(
      String systemPrompt, int maxTokens) {
    return '$systemPrompt\n\nCRITICAL: You MUST limit your response to at most $maxTokens tokens. Do not exceed this limit; keep your answer concise.\nDo NOT include any word count, token count, or similar metadata at the end of your response.';
  }

  static final RegExp _trailingWordCountPattern = RegExp(
    r'(?:\s*(?:\*\*|__)?(?:word\s*count|words|token\s*count|tokens)\s*[:=]\s*\d+(?:\s*(?:\*\*|__))?\s*)$'
    r'|(?:\s*\(\s*(?:word\s*count|words|token\s*count|tokens)\s*[:=]?\s*\d+\s*\)\s*)$',
    caseSensitive: false,
    multiLine: false,
  );

  static String _stripTrailingWordCount(String value) {
    return value.replaceFirst(_trailingWordCountPattern, '').trimRight();
  }

  void onTokenReceived(String token) {
    _streamBuffer += token;
    notifyListeners();
  }

  void onGenerationDone() {
    _streamBuffer = _stripTrailingWordCount(_streamBuffer);
    notifyListeners();
    _isGenerating = false;
    notifyListeners();
  }

  void resetContext() {
    _bridge?.resetContext();
    _streamBuffer = '';
    notifyListeners();
    _isGenerating = false;
    notifyListeners();
  }

  void disposeService() {
    _disposeRequested = true;

    if (_bridge != null) {
      _bridgeSub?.cancel();
      _bridgeSub = null;
      _bridge!.dispose();
      _bridge = null;
      _isInitialized = false;
      notifyListeners();
      _disposeRequested = false;
    }
  }

  // Helpers:
  static Future<({String modelPath, String mmprojPath})>
      resolveModelPaths() async {
    final appDir = await getApplicationDocumentsDirectory();
    final base = '${appDir.path}/assets/models/llm';
    return (
      modelPath: '$base/$kLlmMainFile',
      mmprojPath: '$base/$kLlmVisionFile',
    );
  }

  static Future<bool> areModelFilesReady() async {
    final paths = await resolveModelPaths();
    return _isValidFile(paths.modelPath) && _isValidFile(paths.mmprojPath);
  }

  static bool _isValidFile(String path) {
    final f = File(path);
    return f.existsSync() && f.lengthSync() > 0;
  }
}
