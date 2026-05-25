import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/enums/input_type.dart';
import '../../../core/enums/message_sender.dart';
import '../../../core/models/attachment_model.dart';
import '../../../core/models/chat_message.dart';
import '../../../core/providers/providers.dart';
import '../../../shared/theme/app_theme.dart';

class MessageBubble extends ConsumerWidget {
  const MessageBubble({super.key, required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUser = message.sender == MessageSender.user;
    return Padding(
      padding: EdgeInsets.only(
        top: 6,
        bottom: 6,
        left: isUser ? 48 : 0,
      ),
      child: Column(
        crossAxisAlignment:
            isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (message.attachments.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _AttachmentStrip(attachments: message.attachments),
            ),
          if (message.content.trim().isNotEmpty)
            Row(
              mainAxisAlignment:
                  isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
              children: [
                if (isUser)
                  Flexible(child: _UserBubble(text: message.content))
                else
                  Expanded(
                    child: GestureDetector(
                      onLongPress: () =>
                          _showAiActions(context, ref, message.content),
                      child: _AiText(text: message.content),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  void _showAiActions(BuildContext context, WidgetRef ref, String text) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            _ActionTile(
              icon: Icons.copy_rounded,
              label: 'Copy',
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
            _ActionTile(
              icon: Icons.volume_up_rounded,
              label: 'Read aloud',
              onTap: () async {
                Navigator.of(ctx).pop();
                final ttsAsync = ref.read(textToSpeechServiceProvider);
                final tts = ttsAsync.valueOrNull;
                if (tts != null) {
                  await tts.stop();
                  await tts.speak(text);
                }
              },
            ),
            _ActionTile(
              icon: Icons.stop_circle_outlined,
              label: 'Stop reading',
              onTap: () async {
                final ttsAsync = ref.read(textToSpeechServiceProvider);
                await ttsAsync.valueOrNull?.stop();
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.textPrimary),
            const SizedBox(width: 14),
            Text(
              label,
              style: const TextStyle(
                fontSize: 15,
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 15,
          color: AppColors.textPrimary,
          height: 1.4,
        ),
      ),
    );
  }
}

class _AiText extends StatelessWidget {
  const _AiText({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return MarkdownBody(
      data: text,
      selectable: true,
      styleSheet: MarkdownStyleSheet(
        p: const TextStyle(
          fontSize: 15,
          color: AppColors.textPrimary,
          height: 1.5,
        ),
        h1: const TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
          height: 1.3,
        ),
        h2: const TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
          height: 1.3,
        ),
        h3: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
        listBullet: const TextStyle(
          fontSize: 15,
          color: AppColors.textPrimary,
        ),
        code: TextStyle(
          fontSize: 13.5,
          color: AppColors.textPrimary,
          backgroundColor: AppColors.surfaceMuted,
          fontFamily: 'monospace',
        ),
        codeblockDecoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(8),
        ),
        codeblockPadding: const EdgeInsets.all(12),
        blockquoteDecoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: AppColors.border, width: 3),
          ),
        ),
        blockquotePadding: const EdgeInsets.only(left: 12),
        a: const TextStyle(
          color: AppColors.accent,
          decoration: TextDecoration.underline,
        ),
      ),
    );
  }
}

class StreamingBubble extends StatelessWidget {
  const StreamingBubble({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: _TypingDots(),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: _AiText(text: text),
    );
  }
}

/// Shows image thumbnails and PDF chips for a message's attachments.
class _AttachmentStrip extends StatelessWidget {
  const _AttachmentStrip({required this.attachments});

  final List<Attachment> attachments;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [
        for (final a in attachments) _AttachmentItem(attachment: a),
      ],
    );
  }
}

class _AttachmentItem extends StatelessWidget {
  const _AttachmentItem({required this.attachment});

  final Attachment attachment;

  @override
  Widget build(BuildContext context) {
    final filePath = attachment.filePath;
    final isImage = attachment.type == InputType.photo;

    if (isImage && filePath != null && File(filePath).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.file(
          File(filePath),
          width: 160,
          height: 160,
          fit: BoxFit.cover,
        ),
      );
    }

    // PDF / other → small chip.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.picture_as_pdf_rounded,
              size: 18, color: AppColors.accent),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text(
              filePath != null ? p.basename(filePath) : 'Attachment',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final t = (_ctrl.value + i * 0.2) % 1.0;
            final scale = 0.6 + (0.4 * (1 - (t - 0.5).abs() * 2).clamp(0, 1));
            return Padding(
              padding: const EdgeInsets.only(right: 5),
              child: Transform.scale(
                scale: scale,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: AppColors.textMuted,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}
