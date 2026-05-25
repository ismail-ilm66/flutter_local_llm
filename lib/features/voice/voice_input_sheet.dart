import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/theme/app_theme.dart';
import 'voice_input_controller.dart';

/// Opens the voice input sheet. Returns the transcript if the user accepted it,
/// or null if cancelled / no audio captured.
Future<String?> showVoiceInputSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => const _VoiceInputSheet(),
  );
}

class _VoiceInputSheet extends ConsumerStatefulWidget {
  const _VoiceInputSheet();

  @override
  ConsumerState<_VoiceInputSheet> createState() => _VoiceInputSheetState();
}

class _VoiceInputSheetState extends ConsumerState<_VoiceInputSheet> {
  @override
  void initState() {
    super.initState();
    // Auto-start recording when the sheet opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(voiceInputControllerProvider.notifier).start();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(voiceInputControllerProvider);
    final controller = ref.read(voiceInputControllerProvider.notifier);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              _Header(status: state.status),
              const SizedBox(height: 32),
              _Body(state: state),
              const SizedBox(height: 32),
              _Actions(
                state: state,
                onCancel: () async {
                  await controller.cancel();
                  if (context.mounted) Navigator.of(context).pop();
                },
                onSubmit: () async {
                  final text = await controller.stop();
                  if (context.mounted) {
                    Navigator.of(context).pop(text.trim().isEmpty ? null : text);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.status});

  final VoiceInputStatus status;

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      VoiceInputStatus.idle => 'Ready',
      VoiceInputStatus.initializing => 'Preparing…',
      VoiceInputStatus.listening => 'Listening',
      VoiceInputStatus.modelMissing => 'Voice model not downloaded',
      VoiceInputStatus.error => 'Something went wrong',
    };
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          status == VoiceInputStatus.listening
              ? 'Tap done when you\'re finished'
              : status == VoiceInputStatus.modelMissing
                  ? 'Download it from Settings → Voice input'
                  : 'Powered by Sherpa ONNX',
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.state});

  final VoiceInputState state;

  @override
  Widget build(BuildContext context) {
    if (state.status == VoiceInputStatus.modelMissing ||
        state.status == VoiceInputStatus.error) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          state.errorMessage ??
              'Download the speech-to-text model in Settings before using voice input.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.textSecondary,
          ),
        ),
      );
    }

    return Column(
      children: [
        const _PulsingMicCircle(),
        const SizedBox(height: 28),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: state.transcript.isEmpty
              ? const Text(
                  'Speak now…',
                  key: ValueKey('placeholder'),
                  style: TextStyle(fontSize: 15, color: AppColors.textMuted),
                )
              : Padding(
                  key: const ValueKey('transcript'),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    state.transcript,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17,
                      color: AppColors.textPrimary,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _PulsingMicCircle extends StatefulWidget {
  const _PulsingMicCircle();

  @override
  State<_PulsingMicCircle> createState() => _PulsingMicCircleState();
}

class _PulsingMicCircleState extends State<_PulsingMicCircle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 120,
      height: 120,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              return Stack(
                alignment: Alignment.center,
                children: List.generate(3, (i) {
                  final t = (_ctrl.value + i * 0.33) % 1.0;
                  final size = 60 + t * 60;
                  final opacity = (1.0 - t).clamp(0.0, 1.0);
                  return Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.accent.withValues(alpha: 0.18 * opacity),
                    ),
                  );
                }),
              );
            },
          ),
          Container(
            width: 60,
            height: 60,
            decoration: const BoxDecoration(
              color: AppColors.accent,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.mic_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.state,
    required this.onCancel,
    required this.onSubmit,
  });

  final VoiceInputState state;
  final VoidCallback onCancel;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final canSubmit = state.status == VoiceInputStatus.listening &&
        state.transcript.trim().isNotEmpty;

    return Row(
      children: [
        Expanded(
          child: _SecondaryButton(label: 'Cancel', onTap: onCancel),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _PrimaryButton(
            label: 'Done',
            enabled: canSubmit,
            onTap: onSubmit,
          ),
        ),
      ],
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: enabled ? AppColors.accent : AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: enabled ? Colors.white : AppColors.textMuted,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Center(
          child: Text(
            label,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
