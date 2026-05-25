import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/constants/app_const.dart';
import '../../core/constants/file_names.dart';
import '../../core/enums/download_phase_enum.dart';
import '../../core/models/model_download_update.dart';
import '../../core/providers/providers.dart';
import '../../core/services/download_service.dart';

class SttDownloadState {
  const SttDownloadState({
    this.phase = DownloadPhase.notStarted,
    this.progress = 0.0,
    this.processingStep,
  });

  final DownloadPhase phase;
  final double progress;
  final String? processingStep;

  bool get isReady => phase == DownloadPhase.completed;
  bool get isBusy =>
      phase == DownloadPhase.downloading || phase == DownloadPhase.processing;

  SttDownloadState copyWith({
    DownloadPhase? phase,
    double? progress,
    String? processingStep,
    bool clearStep = false,
  }) =>
      SttDownloadState(
        phase: phase ?? this.phase,
        progress: progress ?? this.progress,
        processingStep:
            clearStep ? null : (processingStep ?? this.processingStep),
      );
}

class LlmFilesState {
  const LlmFilesState({this.mainReady = false, this.visionReady = false});

  final bool mainReady;
  final bool visionReady;

  bool get isFullyReady => mainReady && visionReady;
  bool get isPartial => (mainReady ^ visionReady);

  /// Short status label for UI.
  String label() {
    if (isFullyReady) return 'Ready';
    if (isPartial) return '1 of 2 ready';
    return 'Setup needed';
  }
}

class SettingsState {
  const SettingsState({
    this.stt = const SttDownloadState(),
    this.llm = const LlmFilesState(),
  });

  final SttDownloadState stt;
  final LlmFilesState llm;

  SettingsState copyWith({SttDownloadState? stt, LlmFilesState? llm}) =>
      SettingsState(stt: stt ?? this.stt, llm: llm ?? this.llm);
}

class SettingsController extends StateNotifier<SettingsState> {
  SettingsController(this._download) : super(const SettingsState()) {
    _hydrate();
    _updateSub = _download.updateStream.listen(_onUpdate);
    _stepSub = _download.sttProcessingStep.listen((step) {
      state = state.copyWith(
        stt: state.stt.copyWith(processingStep: step),
      );
    });
  }

  final DownloadService _download;
  StreamSubscription? _updateSub;
  StreamSubscription? _stepSub;

  Future<void> _hydrate() async {
    final sttReady = await _isSttPresent();
    final stt = sttReady
        ? const SttDownloadState(
            phase: DownloadPhase.completed,
            progress: 1.0,
          )
        : SttDownloadState(
            phase: _download.persistedSttPhase,
            progress: _download.persistedSttProgress,
          );

    final llm = await _checkLlmFiles();
    state = SettingsState(stt: stt, llm: llm);
  }

  /// Re-checks LLM file presence. Call after returning from the onboarding
  /// screen in case the user downloaded files there.
  Future<void> refresh() async {
    final llm = await _checkLlmFiles();
    state = state.copyWith(llm: llm);
  }

  Future<bool> _isSttPresent() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/assets/models/$kSttFolderName/tokens.txt');
      return f.existsSync();
    } catch (_) {
      return false;
    }
  }

  Future<LlmFilesState> _checkLlmFiles() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final base = '${dir.path}/assets/models/llm';
      return LlmFilesState(
        mainReady: _isValid('$base/$kLlmMainFile'),
        visionReady: _isValid('$base/$kLlmVisionFile'),
      );
    } catch (_) {
      return const LlmFilesState();
    }
  }

  bool _isValid(String path) {
    final f = File(path);
    return f.existsSync() && f.lengthSync() > 0;
  }

  void _onUpdate(ModelDownloadUpdate update) {
    // STT updates
    if (update.filename == kSttArchiveName || update.filename == 'stt_final') {
      _applySttUpdate(update);
      return;
    }
    // LLM updates — re-scan files when one of them completes
    if (update.filename == kLlmMainFile || update.filename == kLlmVisionFile) {
      if (update.status == TaskStatus.complete) {
        refresh();
      }
    }
  }

  void _applySttUpdate(ModelDownloadUpdate update) {
    final progress = update.progress;
    if (progress == ModelDownloadUpdate.kProcessingStartSentinel) {
      state = state.copyWith(
        stt: state.stt.copyWith(
          phase: DownloadPhase.processing,
          progress: 0.95,
        ),
      );
      return;
    }

    final phase = switch (update.status) {
      TaskStatus.complete => DownloadPhase.completed,
      TaskStatus.failed => DownloadPhase.failed,
      TaskStatus.paused => DownloadPhase.paused,
      TaskStatus.canceled || TaskStatus.notFound => DownloadPhase.notStarted,
      _ => DownloadPhase.downloading,
    };

    state = state.copyWith(
      stt: state.stt.copyWith(
        phase: phase,
        progress: progress ?? state.stt.progress,
        clearStep: phase == DownloadPhase.completed,
      ),
    );
  }

  // ── Public actions ────────────────────────────────────────────────────────

  Future<void> startDownload() async {
    await _download.startSttDownload(
      url: AppConst.sttDownloadUrl,
      filename: kSttArchiveName,
    );
  }

  Future<void> pauseDownload() => _download.pauseDownload(kSttArchiveName);
  Future<void> resumeDownload() => _download.resumeDownload(kSttArchiveName);
  Future<void> retryDownload() => _download.retryDownload(
        filename: kSttArchiveName,
        url: AppConst.sttDownloadUrl,
        group: 'stt',
        directory: 'temp_archives',
      );

  Future<void> deleteSttModel() async {
    await _download.deleteModel(kSttFolderName);
    state = state.copyWith(stt: const SttDownloadState());
  }

  @override
  void dispose() {
    _updateSub?.cancel();
    _stepSub?.cancel();
    super.dispose();
  }
}

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, SettingsState>((ref) {
  final downloadAsync = ref.watch(downloadServiceProvider);
  return SettingsController(downloadAsync.requireValue);
});
