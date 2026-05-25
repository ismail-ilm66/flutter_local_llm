import '../../core/models/attachment_model.dart';
import '../../core/models/chat_message.dart';
import '../../core/models/conversation_model.dart';

class ChatState {
  const ChatState({
    this.conversation,
    this.messages = const [],
    this.streamingText,
    this.isGenerating = false,
    this.isModelLoading = false,
    this.modelReady = false,
    this.errorMessage,
    this.pendingAttachments = const [],
  });

  final Conversation? conversation;
  final List<ChatMessage> messages;
  final String? streamingText; // Non-null while AI is mid-stream
  final bool isGenerating;
  final bool isModelLoading;
  final bool modelReady;
  final String? errorMessage;
  final List<Attachment> pendingAttachments;

  static const ChatState initial = ChatState();

  bool get hasMessages => messages.isNotEmpty || streamingText != null;

  ChatState copyWith({
    Conversation? conversation,
    List<ChatMessage>? messages,
    String? streamingText,
    bool clearStreamingText = false,
    bool? isGenerating,
    bool? isModelLoading,
    bool? modelReady,
    String? errorMessage,
    bool clearError = false,
    List<Attachment>? pendingAttachments,
  }) {
    return ChatState(
      conversation: conversation ?? this.conversation,
      messages: messages ?? this.messages,
      streamingText:
          clearStreamingText ? null : (streamingText ?? this.streamingText),
      isGenerating: isGenerating ?? this.isGenerating,
      isModelLoading: isModelLoading ?? this.isModelLoading,
      modelReady: modelReady ?? this.modelReady,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      pendingAttachments: pendingAttachments ?? this.pendingAttachments,
    );
  }
}
