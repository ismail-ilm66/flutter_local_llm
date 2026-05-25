import 'package:flutter_local_llm/core/enums/download_phase_enum.dart';

extension DownloadPhaseX on DownloadPhase {
  // Convenience helpers used by the ViewModel and View
  bool get isActive =>
      this == DownloadPhase.downloading || this == DownloadPhase.processing;
  bool get canPause => this == DownloadPhase.downloading;
  bool get canResume =>
      this == DownloadPhase.paused || this == DownloadPhase.failed;
  bool get isTerminal =>
      this == DownloadPhase.completed || this == DownloadPhase.failed;
  bool get isDone => this == DownloadPhase.completed;

  String get label {
    switch (this) {
      case DownloadPhase.notStarted:
        return 'Not started';
      case DownloadPhase.downloading:
        return 'Downloading';
      case DownloadPhase.paused:
        return 'Paused';
      case DownloadPhase.processing:
        return 'Processing';
      case DownloadPhase.completed:
        return 'Ready';
      case DownloadPhase.failed:
        return 'Failed tap to retry';
    }
  }

  String get storedName => name;
  static DownloadPhase fromStored(String? s) => DownloadPhase.values
      .firstWhere((e) => e.name == s, orElse: () => DownloadPhase.notStarted);
}
