import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_const.dart';
import '../../core/constants/file_names.dart';
import '../../core/providers/providers.dart';
import '../../shared/theme/app_theme.dart';
import 'onboarding_controller.dart';
import 'widgets/model_download_card.dart';

class OnboardingScreen extends ConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloadServiceAsync = ref.watch(downloadServiceProvider);

    return Scaffold(
      body: SafeArea(
        child: downloadServiceAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.accent),
              strokeWidth: 2,
            ),
          ),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Failed to start downloader\n$e',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ),
          data: (_) => const _Body(),
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(onboardingControllerProvider);
    final controller = ref.read(onboardingControllerProvider.notifier);

    // Auto-navigate to chat once both files are ready.
    ref.listen(onboardingControllerProvider, (prev, next) {
      if ((prev == null || !prev.isReady) && next.isReady) {
        Future.microtask(() {
          if (context.mounted) context.go('/chat');
        });
      }
    });

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              icon: const Icon(Icons.close_rounded,
                  color: AppColors.textSecondary, size: 22),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/chat');
                }
              },
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.accentMuted,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.download_rounded,
                color: AppColors.accent, size: 26),
          ),
          const SizedBox(height: 24),
          Text(
            'Set up your model',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.3,
                ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Download the language model and vision adapter to run AI entirely on your device.',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 28),
          ModelDownloadCard(
            title: 'Language model',
            subtitle: 'Phi-4 Multimodal',
            size: '2.3 GB',
            state: state.main,
            onStart: controller.startMain,
            onPause: () => controller.pause(kLlmMainFile),
            onResume: () => controller.resume(kLlmMainFile),
            onRetry: () => controller.retry(
                kLlmMainFile, AppConst.llmMainFileDownloadUrl),
          ),
          const SizedBox(height: 12),
          ModelDownloadCard(
            title: 'Vision adapter',
            subtitle: 'Image understanding',
            size: '585 MB',
            state: state.vision,
            onStart: controller.startVision,
            onPause: () => controller.pause(kLlmVisionFile),
            onResume: () => controller.resume(kLlmVisionFile),
            onRetry: () => controller.retry(
                kLlmVisionFile, AppConst.llmVisionFileDownloadUrl),
          ),
          const Spacer(),
          SizedBox(
            width: double.infinity,
            child: _PrimaryButton(
              label: state.isReady
                  ? 'Continue'
                  : (state.isAnyDownloading
                      ? 'Downloading…'
                      : 'Download both'),
              enabled: !state.isAnyDownloading || state.isReady,
              onTap: state.isReady
                  ? () => context.go('/chat')
                  : controller.startAll,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Files are stored locally. You can pause and resume anytime.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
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
        padding: const EdgeInsets.symmetric(vertical: 16),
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
