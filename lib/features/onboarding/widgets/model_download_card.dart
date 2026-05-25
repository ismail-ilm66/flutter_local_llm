import 'package:flutter/material.dart';

import '../../../core/enums/download_phase_enum.dart';
import '../../../shared/theme/app_theme.dart';
import '../onboarding_state.dart';

class ModelDownloadCard extends StatelessWidget {
  const ModelDownloadCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.size,
    required this.state,
    required this.onStart,
    required this.onPause,
    required this.onResume,
    required this.onRetry,
  });

  final String title;
  final String subtitle;
  final String size;
  final FileDownloadState state;
  final VoidCallback onStart;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.accentMuted,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_iconForPhase(state.phase),
                    color: AppColors.accent, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$subtitle · $size',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              _buildAction(),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: state.isCompleted ? 1.0 : state.progress,
              minHeight: 4,
              backgroundColor: AppColors.surfaceMuted,
              valueColor: AlwaysStoppedAnimation<Color>(
                state.isFailed ? Colors.red.shade400 : AppColors.accent,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _statusText(),
            style: TextStyle(
              fontSize: 12,
              color: state.isFailed
                  ? Colors.red.shade400
                  : AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAction() {
    switch (state.phase) {
      case DownloadPhase.notStarted:
        return _ActionButton(label: 'Download', onTap: onStart);
      case DownloadPhase.downloading:
        return _IconAction(icon: Icons.pause_rounded, onTap: onPause);
      case DownloadPhase.paused:
        return _IconAction(icon: Icons.play_arrow_rounded, onTap: onResume);
      case DownloadPhase.completed:
        return const Icon(Icons.check_rounded,
            color: AppColors.accent, size: 22);
      case DownloadPhase.failed:
        return _ActionButton(label: 'Retry', onTap: onRetry);
      case DownloadPhase.processing:
        return const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(AppColors.accent),
          ),
        );
    }
  }

  String _statusText() {
    switch (state.phase) {
      case DownloadPhase.notStarted:
        return 'Not started';
      case DownloadPhase.downloading:
        return '${(state.progress * 100).toStringAsFixed(0)}% downloaded';
      case DownloadPhase.paused:
        return 'Paused at ${(state.progress * 100).toStringAsFixed(0)}%';
      case DownloadPhase.completed:
        return 'Ready';
      case DownloadPhase.failed:
        return 'Failed — tap retry';
      case DownloadPhase.processing:
        return 'Processing…';
    }
  }

  IconData _iconForPhase(DownloadPhase phase) {
    if (phase == DownloadPhase.completed) return Icons.check_rounded;
    if (phase == DownloadPhase.failed) return Icons.error_outline_rounded;
    return Icons.auto_awesome_rounded;
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.accent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, color: AppColors.textPrimary),
      iconSize: 22,
      onPressed: onTap,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      padding: EdgeInsets.zero,
    );
  }
}
