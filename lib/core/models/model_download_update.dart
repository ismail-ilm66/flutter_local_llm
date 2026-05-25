import 'package:background_downloader/background_downloader.dart';

// progress == -1.0  →  signals the start of the STT processing phase
// progress == -2.0  →  signals an update inside the STT processing phase;
class ModelDownloadUpdate {
  const ModelDownloadUpdate({
    required this.filename,
    required this.progress,
    required this.status,
  });

  final String filename;
  final double? progress; // 0.0–1.0, or sentinel values above
  final TaskStatus status;

  static const double kProcessingStartSentinel = -1.0;
  static const double kProcessingProgressSentinel = -2.0;
}
