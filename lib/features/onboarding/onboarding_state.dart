import '../../core/enums/download_phase_enum.dart';

class FileDownloadState {
  const FileDownloadState({
    required this.phase,
    required this.progress,
  });

  final DownloadPhase phase;
  final double progress; // 0.0–1.0

  static const FileDownloadState idle =
      FileDownloadState(phase: DownloadPhase.notStarted, progress: 0);

  FileDownloadState copyWith({DownloadPhase? phase, double? progress}) =>
      FileDownloadState(
        phase: phase ?? this.phase,
        progress: progress ?? this.progress,
      );

  bool get isCompleted => phase == DownloadPhase.completed;
  bool get isDownloading => phase == DownloadPhase.downloading;
  bool get isPaused => phase == DownloadPhase.paused;
  bool get isFailed => phase == DownloadPhase.failed;
}

class OnboardingState {
  const OnboardingState({
    required this.main,
    required this.vision,
  });

  final FileDownloadState main;
  final FileDownloadState vision;

  static const OnboardingState initial = OnboardingState(
    main: FileDownloadState.idle,
    vision: FileDownloadState.idle,
  );

  OnboardingState copyWith({FileDownloadState? main, FileDownloadState? vision}) =>
      OnboardingState(
        main: main ?? this.main,
        vision: vision ?? this.vision,
      );

  bool get isReady => main.isCompleted && vision.isCompleted;

  bool get isAnyDownloading => main.isDownloading || vision.isDownloading;
}
