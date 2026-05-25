import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/attachment_model.dart';
import '../../core/providers/providers.dart';
import '../../core/services/llm_service.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/model_not_ready_dialog.dart';
import '../conversations/conversations_controller.dart';
import '../conversations/conversations_drawer.dart';
import '../voice/voice_input_sheet.dart';
import 'chat_controller.dart';
import 'chat_state.dart';
import 'widgets/attachment_picker_sheet.dart';
import 'widgets/message_bubble.dart';
import 'widgets/pending_attachment_chip.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final text = _inputController.text;
    final hasAttachments =
        ref.read(chatControllerProvider).pendingAttachments.isNotEmpty;
    if (text.trim().isEmpty && !hasAttachments) return;

    if (!await _ensureModelReady()) return;

    ref.read(chatControllerProvider.notifier).sendMessage(text);
    _inputController.clear();
    _scrollToBottom();
  }

  /// Checks whether the LLM model files are downloaded. If not, prompts the
  /// user to download them. Returns true if the model is ready to use.
  Future<bool> _ensureModelReady() async {
    final ready = await LlmService.areModelFilesReady();
    if (ready) return true;
    if (!mounted) return false;
    await showModelNotReadyDialog(
      context,
      title: 'Model not ready',
      description:
          'The AI model is not downloaded yet. Please download it first to start chatting.',
    );
    return false;
  }

  Future<void> _openAttachmentPicker() async {
    if (!await _ensureModelReady()) return;
    if (!mounted) return;
    final attachment = await showAttachmentPickerSheet(context);
    if (attachment != null) {
      ref.read(chatControllerProvider.notifier).addAttachment(attachment);
    }
  }

  Future<void> _openVoiceInput() async {
    if (!await _ensureModelReady()) return;
    if (!mounted) return;
    final transcript = await showVoiceInputSheet(context);
    if (transcript == null || transcript.trim().isEmpty) return;
    final current = _inputController.text;
    _inputController.text =
        current.isEmpty ? transcript : '$current $transcript';
    _inputController.selection = TextSelection.collapsed(
      offset: _inputController.text.length,
    );
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    // Boot the RAG vector sync loop in the background. This watches the
    // provider just enough to kick it off; we don't care about the value.
    ref.watch(vectorSyncBootstrapProvider);

    // Trigger autoscroll whenever messages or streaming text change.
    // Also refresh the conversations list when a new conversation appears or
    // generation completes (so the drawer reflects new titles/timestamps).
    ref.listen<ChatState>(chatControllerProvider, (prev, next) {
      if (prev?.messages.length != next.messages.length ||
          prev?.streamingText != next.streamingText) {
        _scrollToBottom();
      }
      final newConvo = prev?.conversation?.id != next.conversation?.id;
      final justFinished = (prev?.isGenerating ?? false) && !next.isGenerating;
      if (newConvo || justFinished) {
        ref.read(conversationsControllerProvider.notifier).refresh();
      }
    });

    final state = ref.watch(chatControllerProvider);

    return Scaffold(
      drawer: const ConversationsDrawer(),
      appBar: AppBar(
        title: Text(
          state.conversation?.name ?? 'New chat',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
          overflow: TextOverflow.ellipsis,
        ),
        leading: Builder(
          builder: (ctx) => IconButton(
            icon: const Icon(Icons.menu_rounded),
            onPressed: () => Scaffold.of(ctx).openDrawer(),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_rounded),
            onPressed: state.isGenerating
                ? null
                : () =>
                    ref.read(chatControllerProvider.notifier).newConversation(),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (state.errorMessage != null) _ErrorBanner(text: state.errorMessage!),
            Expanded(
              child: state.hasMessages
                  ? _MessageList(state: state, scrollController: _scrollController)
                  : _EmptyState(
                      loading: state.isModelLoading,
                      modelReady: state.modelReady,
                      onDownload: () => context.push('/onboarding'),
                    ),
            ),
            _InputBar(
              controller: _inputController,
              focusNode: _focusNode,
              enabled: !state.isGenerating,
              isGenerating: state.isGenerating,
              pendingAttachments: state.pendingAttachments,
              onSend: _send,
              onMicTap: _openVoiceInput,
              onAttachTap: _openAttachmentPicker,
              onRemoveAttachment: (id) => ref
                  .read(chatControllerProvider.notifier)
                  .removeAttachment(id),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Message list ────────────────────────────────────────────────────────────

class _MessageList extends StatelessWidget {
  const _MessageList({required this.state, required this.scrollController});

  final ChatState state;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final itemCount = state.messages.length + (state.streamingText != null ? 1 : 0);

    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (index < state.messages.length) {
          return MessageBubble(message: state.messages[index]);
        }
        return StreamingBubble(text: state.streamingText ?? '');
      },
    );
  }
}

// ── Empty state ─────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.loading,
    required this.modelReady,
    required this.onDownload,
  });

  final bool loading;
  final bool modelReady;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final needsDownload = !loading && !modelReady;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.accentMuted,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                needsDownload
                    ? Icons.cloud_download_outlined
                    : Icons.auto_awesome_rounded,
                color: AppColors.accent,
                size: 26,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              loading
                  ? 'Warming up the model…'
                  : (needsDownload
                      ? 'Download the model to get started'
                      : 'How can I help you today?'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              loading
                  ? 'This takes a few seconds the first time'
                  : (needsDownload
                      ? 'The AI runs entirely on your device — no cloud needed'
                      : 'Running entirely on your device'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textMuted,
                  ),
            ),
            if (needsDownload) ...[
              const SizedBox(height: 20),
              InkWell(
                onTap: onDownload,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 18, vertical: 11),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Set up your model',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Error banner ────────────────────────────────────────────────────────────

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: const Color(0xFFFCEAE3),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, color: Colors.red.shade700),
      ),
    );
  }
}

// ── Input bar ───────────────────────────────────────────────────────────────

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.isGenerating,
    required this.pendingAttachments,
    required this.onSend,
    required this.onMicTap,
    required this.onAttachTap,
    required this.onRemoveAttachment,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool isGenerating;
  final List<Attachment> pendingAttachments;
  final VoidCallback onSend;
  final VoidCallback onMicTap;
  final VoidCallback onAttachTap;
  final void Function(String id) onRemoveAttachment;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.border),
        ),
        padding: EdgeInsets.fromLTRB(
            8, pendingAttachments.isEmpty ? 4 : 12, 8, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pendingAttachments.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                child: SizedBox(
                  height: 84,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    children: [
                      for (final a in pendingAttachments)
                        PendingAttachmentChip(
                          attachment: a,
                          onRemove: () => onRemoveAttachment(a.id),
                        ),
                    ],
                  ),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  icon: const Icon(Icons.add_rounded,
                      color: AppColors.textSecondary),
                  onPressed: enabled ? onAttachTap : null,
                ),
                Expanded(
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    enabled: enabled,
                    maxLines: 6,
                    minLines: 1,
                    textInputAction: TextInputAction.newline,
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: enabled ? 'Ask anything' : 'Model loading…',
                      hintStyle: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 15,
                      ),
                      border: InputBorder.none,
                      isCollapsed: true,
                      contentPadding:
                          const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.mic_none_rounded,
                      color: AppColors.textSecondary),
                  onPressed: enabled ? onMicTap : null,
                ),
                _SendButton(
                  enabled: enabled,
                  isGenerating: isGenerating,
                  onTap: onSend,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.enabled,
    required this.isGenerating,
    required this.onTap,
  });

  final bool enabled;
  final bool isGenerating;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 2),
      decoration: BoxDecoration(
        color: enabled ? AppColors.accent : AppColors.surfaceMuted,
        shape: BoxShape.circle,
      ),
      child: IconButton(
        icon: isGenerating
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Icon(
                Icons.arrow_upward_rounded,
                color: enabled ? Colors.white : AppColors.textMuted,
                size: 20,
              ),
        onPressed: enabled && !isGenerating ? onTap : null,
      ),
    );
  }
}
