import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums/input_type.dart';
import '../../core/enums/message_sender.dart';
import '../../core/llama/llama_bridge.dart' as bridge;
import '../../core/models/attachment_model.dart';
import '../../core/models/chat_message.dart' show ChatMessage;
import '../../core/models/conversation_model.dart';
import '../../core/providers/providers.dart';
import '../../core/services/attachment_storage_service.dart';
import '../../core/services/database_service.dart';
import '../../core/services/llm_service.dart';
import '../../core/services/pdf_text_service.dart';
import 'chat_state.dart';

class ChatController extends StateNotifier<ChatState> {
  ChatController(this._llm, this._db, this._attachments, this._pdf)
    : super(ChatState.initial) {
    _ensureModelLoaded();
    _eventSub = _llm.events.listen(_onLlmEvent);
  }

  final LlmService _llm;
  final DatabaseService _db;
  final AttachmentStorageService _attachments;
  final PdfTextService _pdf;
  StreamSubscription<bridge.LlamaEvent>? _eventSub;

  static const int _maxAttachments = 2;
  static const int _maxInputChars = 8192;
  // nCtx is 2048 — leave room for system prompt + history before maxing out.
  static const int _maxResponseTokens = 512;

  // ── Bootstrap ───────────────────────────────────────────────────────────────

  Future<void> _ensureModelLoaded() async {
    if (_llm.isInitialized) {
      if (!mounted) return;
      state = state.copyWith(modelReady: true);
      return;
    }
    if (!mounted) return;
    state = state.copyWith(isModelLoading: true);
    try {
      final ok = await _llm.initializeIfReady();
      if (!mounted) return;
      state = state.copyWith(isModelLoading: false, modelReady: ok);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isModelLoading: false,
        modelReady: false,
        errorMessage: 'Could not load model: $e',
      );
    }
  }

  // ── Attachment management ──────────────────────────────────────────────────

  void addAttachment(Attachment attachment) {
    if (state.pendingAttachments.length >= _maxAttachments) {
      state = state.copyWith(
        errorMessage:
            'You can attach up to $_maxAttachments files per message.',
      );
      return;
    }
    state = state.copyWith(
      pendingAttachments: [...state.pendingAttachments, attachment],
      clearError: true,
    );
  }

  void removeAttachment(String id) {
    state = state.copyWith(
      pendingAttachments: state.pendingAttachments
          .where((a) => a.id != id)
          .toList(),
    );
  }

  void clearAttachments() {
    state = state.copyWith(pendingAttachments: const []);
  }

  // ── Send ───────────────────────────────────────────────────────────────────

  Future<void> sendMessage(String text) async {
    final trimmed = text.trim();
    final attachments = state.pendingAttachments;
    if (trimmed.isEmpty && attachments.isEmpty) return;
    if (state.isGenerating || !_llm.isInitialized) return;

    try {
      // Lazy-create the conversation on first message.
      var conversation = state.conversation;
      if (conversation == null) {
        final now = DateTime.now();
        final id = await _db.createConversation(
          Conversation(
            name: _deriveName(trimmed.isNotEmpty ? trimmed : 'Attachments'),
            createdAt: now,
            updatedAt: now,
          ),
        );
        conversation = (await _db.getConversation(id))!;
        if (!mounted) return;
        state = state.copyWith(conversation: conversation);
      }

      final persistedAttachments = await _attachments.persistAll(attachments);
      final pdfText = await _extractPdfText(persistedAttachments);
      final composed = _composeUserMessage(trimmed, pdfText);

      final userMessage = ChatMessage(
        conversationId: conversation.id,
        content: composed.isEmpty ? '(attachments)' : composed,
        sender: MessageSender.user,
        timestamp: DateTime.now(),
        attachments: persistedAttachments,
      );
      final userId = await _db.createMessage(userMessage);
      final saved = userMessage.copyWith(id: userId);

      final updatedMessages = [...state.messages, saved];
      if (!mounted) return;
      state = state.copyWith(
        messages: updatedMessages,
        streamingText: '',
        isGenerating: true,
        pendingAttachments: const [],
        clearError: true,
      );

      final imagePaths = persistedAttachments
          .where((a) => a.type == InputType.photo && a.filePath != null)
          .map((a) => a.filePath!)
          .toList();

      final history = updatedMessages.length > 1
          ? updatedMessages.sublist(0, updatedMessages.length - 1)
          : const <ChatMessage>[];

      if (imagePaths.isNotEmpty) {
        // Phi-4 vision needs an actual user prompt; an empty string makes it
        // fall through with no output. Default to a generic "describe" ask.
        final prompt = composed.trim().isEmpty
            ? 'Describe this image in detail.'
            : composed;
        _llm.sendWithImages(
          prompt,
          imagePaths,
          history: history,
          maxTokens: _maxResponseTokens,
        );
      } else {
        _llm.sendText(
          composed,
          history: history,
          maxTokens: _maxResponseTokens,
        );
      }
    } catch (e, st) {
      if (mounted) {
        state = state.copyWith(
          isGenerating: false,
          clearStreamingText: true,
          errorMessage: 'Failed to send message: $e',
        );
      }
      // ignore: avoid_print
      print('ChatController.sendMessage failed: $e\n$st');
    }
  }

  // ── Other public ───────────────────────────────────────────────────────────

  Future<void> newConversation() async {
    if (state.isGenerating) return;
    state = state.copyWith(
      conversation: null,
      messages: const [],
      pendingAttachments: const [],
      clearStreamingText: true,
      isGenerating: false,
    );
    _llm.resetContext();
  }

  Future<void> loadConversation(int conversationId) async {
    if (state.isGenerating) return;
    if (state.conversation?.id == conversationId) return;

    try {
      _llm.resetContext();
      final conversation = await _db.getConversation(conversationId);
      if (conversation == null || !mounted) return;
      final messages = await _db.getMessagesForConversation(conversationId);
      if (!mounted) return;
      state = state.copyWith(
        conversation: conversation,
        messages: messages,
        pendingAttachments: const [],
        clearStreamingText: true,
        isGenerating: false,
        clearError: true,
      );
    } catch (e, st) {
      if (mounted) {
        state = state.copyWith(errorMessage: 'Failed to load conversation: $e');
      }
      // ignore: avoid_print
      print('ChatController.loadConversation failed: $e\n$st');
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  // ── Internal: event handling ───────────────────────────────────────────────

  void _onLlmEvent(bridge.LlamaEvent event) {
    if (event is bridge.TokenEvent) {
      final buffer = (state.streamingText ?? '') + event.token;
      state = state.copyWith(streamingText: buffer);
    } else if (event is bridge.DoneEvent) {
      _finalizeAiMessage();
    } else if (event is bridge.ErrorEvent) {
      state = state.copyWith(
        isGenerating: false,
        clearStreamingText: true,
        errorMessage: event.error,
      );
    }
  }

  Future<void> _finalizeAiMessage() async {
    final fullText = state.streamingText?.trim() ?? '';
    final conversationId = state.conversation?.id;
    if (fullText.isEmpty || conversationId == null) {
      state = state.copyWith(isGenerating: false, clearStreamingText: true);
      return;
    }

    final aiMessage = ChatMessage(
      conversationId: conversationId,
      content: fullText,
      sender: MessageSender.ai,
      timestamp: DateTime.now(),
    );
    final aiId = await _db.createMessage(aiMessage);
    final saved = aiMessage.copyWith(id: aiId);

    state = state.copyWith(
      messages: [...state.messages, saved],
      isGenerating: false,
      clearStreamingText: true,
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  String _deriveName(String firstMessage) {
    final words = firstMessage.split(RegExp(r'\s+')).take(6).join(' ');
    return words.length > 48 ? '${words.substring(0, 48)}…' : words;
  }

  Future<String> _extractPdfText(List<Attachment> attachments) async {
    final pdfs = attachments
        .where((a) => a.type == InputType.file && a.filePath != null)
        .toList();
    if (pdfs.isEmpty) return '';

    final buffers = <String>[];
    for (final pdf in pdfs) {
      final text = await _pdf.extractText(pdf.filePath!);
      if (text.isNotEmpty) buffers.add(text);
    }
    return buffers.join('\n\n---\n\n');
  }

  String _composeUserMessage(String userText, String pdfText) {
    if (pdfText.isEmpty) return userText;
    final preamble = userText.isEmpty ? 'Here is a document:' : userText;
    final combined = '$preamble\n\n```\n$pdfText\n```';
    return combined.length > _maxInputChars
        ? combined.substring(0, _maxInputChars)
        : combined;
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    super.dispose();
  }
}

final chatControllerProvider = StateNotifierProvider<ChatController, ChatState>(
  (ref) {
    // IMPORTANT: use read, not watch. LlmService is a ChangeNotifier that
    // notifies on every state change (including every token). If we watched
    // it, this provider would rebuild on every notify — destroying and
    // recreating the controller, which wipes the message list mid-stream.
    // We don't need to rebuild on service state changes — we listen to the
    // LLM event stream and surface state through our own ChatState.
    final llm = ref.read(llmServiceProvider);
    final db = ref.read(databaseServiceProvider);
    final attachments = ref.read(attachmentStorageServiceProvider);
    final pdf = ref.read(pdfTextServiceProvider);
    return ChatController(llm, db, attachments, pdf);
  },
);
