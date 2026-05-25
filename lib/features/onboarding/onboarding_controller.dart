import 'dart:async';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_const.dart';
import '../../core/constants/file_names.dart';
import '../../core/enums/download_phase_enum.dart';
import '../../core/models/model_download_update.dart';
import '../../core/providers/providers.dart';
import '../../core/services/download_service.dart';
import '../../core/services/llm_service.dart';
import 'onboarding_state.dart';

class OnboardingController extends StateNotifier<OnboardingState> {
  OnboardingController(this._download, this._llm) : super(OnboardingState.initial) {
    _hydrate();
    _sub = _download.updateStream.listen(_handleUpdate);
  }

  final DownloadService _download;
  final LlmService _llm;
  StreamSubscription? _sub;

  Future<void> _hydrate() async {
    // Load persisted state on first launch so the UI matches reality.
    final mainPhase = await _resolvePhase(kLlmMainFile);
    final visionPhase = await _resolvePhase(kLlmVisionFile);

    state = OnboardingState(
      main: FileDownloadState(
        phase: mainPhase,
        progress: mainPhase == DownloadPhase.completed
            ? 1.0
            : _download.persistedLlmMainProgress,
      ),
      vision: FileDownloadState(
        phase: visionPhase,
        progress: visionPhase == DownloadPhase.completed
            ? 1.0
            : _download.persistedLlmVisionProgress,
      ),
    );

    await _download.initializeAndResume();
    // After hydration, if both files are already on disk, kick off LLM init.
    if (state.isReady) {
      unawaited(_llm.initializeIfReady());
    }
  }

  Future<DownloadPhase> _resolvePhase(String filename) async {
    final present = await _download.isFileValid('llm/$filename');
    if (present) return DownloadPhase.completed;
    if (filename == kLlmMainFile) return _download.persistedLlmMainPhase;
    if (filename == kLlmVisionFile) return _download.persistedLlmVisionPhase;
    return DownloadPhase.notStarted;
  }

  void _handleUpdate(ModelDownloadUpdate update) {
    if (update.filename == kLlmMainFile) {
      state = state.copyWith(main: _applyUpdate(state.main, update));
    } else if (update.filename == kLlmVisionFile) {
      state = state.copyWith(vision: _applyUpdate(state.vision, update));
    }

    if (state.isReady) {
      unawaited(_llm.initializeIfReady());
    }
  }

  FileDownloadState _applyUpdate(
      FileDownloadState current, ModelDownloadUpdate update) {
    final progress = update.progress ?? current.progress;
    final phase = _statusToPhase(update.status);
    return current.copyWith(
      phase: phase,
      progress: phase == DownloadPhase.completed ? 1.0 : progress,
    );
  }

  DownloadPhase _statusToPhase(TaskStatus status) {
    switch (status) {
      case TaskStatus.enqueued:
      case TaskStatus.running:
      case TaskStatus.waitingToRetry:
        return DownloadPhase.downloading;
      case TaskStatus.paused:
        return DownloadPhase.paused;
      case TaskStatus.complete:
        return DownloadPhase.completed;
      case TaskStatus.failed:
        return DownloadPhase.failed;
      case TaskStatus.canceled:
      case TaskStatus.notFound:
        return DownloadPhase.notStarted;
    }
  }

  // ── Public actions ────────────────────────────────────────────────────────

  Future<void> startAll() async {
    await _download.startLlmDownload(
      mainModelUrl: AppConst.llmMainFileDownloadUrl,
      mainFilename: kLlmMainFile,
      visionModelUrl: AppConst.llmVisionFileDownloadUrl,
      visionFilename: kLlmVisionFile,
    );
  }

  Future<void> startMain() async {
    await _download.startSingleLlmDownload(
      url: AppConst.llmMainFileDownloadUrl,
      filename: kLlmMainFile,
    );
  }

  Future<void> startVision() async {
    await _download.startSingleLlmDownload(
      url: AppConst.llmVisionFileDownloadUrl,
      filename: kLlmVisionFile,
    );
  }

  Future<void> pause(String filename) => _download.pauseDownload(filename);
  Future<void> resume(String filename) => _download.resumeDownload(filename);
  Future<void> retry(String filename, String url) => _download.retryDownload(
        filename: filename,
        url: url,
        group: 'llm',
        directory: 'assets/models/llm',
      );

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

final onboardingControllerProvider =
    StateNotifierProvider<OnboardingController, OnboardingState>((ref) {
  // Watch the FutureProvider (resolves once) but read the LlmService —
  // watching a ChangeNotifier here would rebuild the controller on every
  // notification, wiping download state.
  final download = ref.watch(downloadServiceProvider).requireValue;
  final llm = ref.read(llmServiceProvider);
  return OnboardingController(download, llm);
});
