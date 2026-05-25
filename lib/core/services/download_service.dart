import 'dart:async';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:background_downloader/background_downloader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_local_llm/core/constants/file_names.dart';
import 'package:flutter_local_llm/core/enums/download_phase_enum.dart';
import 'package:flutter_local_llm/core/models/model_download_update.dart';
import 'package:flutter_local_llm/core/services/download_state_service.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Top-level function required by compute() — cannot be an instance method.
Future<bool> _extractArchive(Map<String, String> args) async {
  final archiveName = args['archiveName']!;
  final tempDir = args['tempDir']!;
  final modelDir = args['modelDir']!;
  final archivePath = '$tempDir/$archiveName';

  try {
    debugPrint("[ExtractionIsolate] Starting extraction for $archiveName");

    final folderName = archiveName.replaceAll('.tar.bz2', '');
    final partialDir = Directory('$modelDir/$folderName');
    if (partialDir.existsSync()) partialDir.deleteSync(recursive: true);

    debugPrint("[ExtractionIsolate] Step 0 complete, starting Step 1");
    final tarPath = archivePath.replaceAll('.bz2', '');
    final bz2Input = InputFileStream(archivePath);
    final tarOutput = OutputFileStream(tarPath);
    BZip2Decoder().decodeStream(bz2Input, tarOutput);
    bz2Input.close();
    tarOutput.close();

    debugPrint("[ExtractionIsolate] Step 1 complete, starting Step 2");
    final tarInput = InputFileStream(tarPath);
    final archive = TarDecoder().decodeStream(tarInput);
    for (final file in archive.files) {
      final outputPath = '$modelDir/${file.name}';
      if (file.isFile) {
        final outFile = File(outputPath);
        outFile.createSync(recursive: true);
        outFile.writeAsBytesSync(file.content as List<int>);
      } else {
        Directory(outputPath).createSync(recursive: true);
      }
    }
    tarInput.close();

    debugPrint("[ExtractionIsolate] Step 2 complete, starting Step 3");
    final targetDir = Directory('$modelDir/$folderName');
    if (targetDir.existsSync()) {
      for (final name in [
        'test_wavs',
        'README.md',
        'encoder-epoch-99-avg-1.onnx',
        'decoder-epoch-99-avg-1.int8.onnx',
        'joiner-epoch-99-avg-1.int8.onnx',
      ]) {
        final f = File('${targetDir.path}/$name');
        final d = Directory('${targetDir.path}/$name');
        if (f.existsSync()) f.deleteSync();
        if (d.existsSync()) d.deleteSync(recursive: true);
      }
    }

    debugPrint("[ExtractionIsolate] Step 3 complete, starting Step 4");
    final archiveFile = File(archivePath);
    final tarFile = File(tarPath);
    if (archiveFile.existsSync()) archiveFile.deleteSync();
    if (tarFile.existsSync()) tarFile.deleteSync();

    debugPrint("[ExtractionIsolate] Step 4 complete, extraction successful");
    return true;
  } catch (e) {
    debugPrint('[ExtractionIsolate] Error: $e');
    return false;
  }
}

class DownloadService {
  final DownloadStateService _stateManager;

  // ── Streams ──────────────────────────────────────────────────────────────
  final _updateController = StreamController<ModelDownloadUpdate>.broadcast();
  Stream<ModelDownloadUpdate> get updateStream => _updateController.stream;

  final _extractionProgressController = StreamController<double>.broadcast();
  Stream<double> get sttExtractionProgress =>
      _extractionProgressController.stream;

  /// User-friendly step messages during STT processing (e.g. "Unpacking model files...").
  final _sttProcessingStepController = StreamController<String>.broadcast();
  Stream<String> get sttProcessingStep =>
      _sttProcessingStepController.stream;

  final Map<String, DownloadTask> _taskCache = {};

  /// Completes once FileDownloader is configured and listeners are attached.
  final Completer<void> _configReady = Completer<void>();

  bool isInitializing = false;

  Future<String> get _basePath async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/assets/models';
  }

  Future<String> get _tempPath async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/temp_archives';
  }

  // ── Initialization ────────────────────────────────────────────────────────

  DownloadService(this._stateManager) {
    _configure();
  }

  void _configure() {
    FileDownloader()
        .configure(
          globalConfig: [
            (Config.requestTimeout, const Duration(minutes: 15)),
          ],
          androidConfig: [
            (Config.runInForeground, Config.always),
          ],
        )
        .then((_) {
          _attachListeners();
          _configReady.complete();
        })
        .catchError((Object e) {
          debugPrint('[DownloadService] Configuration error: $e');
          if (!_configReady.isCompleted) _configReady.complete();
        });
  }

  void _attachListeners() {
    FileDownloader().updates.listen((update) {
      if (update is TaskStatusUpdate) {
        _handleStatusUpdate(update);

        if (update.task.group == 'stt' &&
            update.status == TaskStatus.complete) {
          _handleSttPostProcess(update.task.filename);
        }
      } else if (update is TaskProgressUpdate) {
        _handleProgressUpdate(update);
      }
    });
  }

  Future<void> initializeAndResume() async {
    await _configReady.future;

    if (_stateManager.wasExtractionInterrupted) {
      final archiveValid = await _isSttArchivePresent();
      if (archiveValid) {
        _updateController.add(const ModelDownloadUpdate(
          filename: kSttArchiveName,
          progress: ModelDownloadUpdate.kProcessingStartSentinel,
          status: TaskStatus.running,
        ));
        Future.microtask(() => _handleSttPostProcess(kSttArchiveName));
      } else {
        await _stateManager.markExtractionCompleted();
        await _stateManager.saveSttPhase(DownloadPhase.failed);
        _updateController.add(
          const ModelDownloadUpdate(
            filename: kSttArchiveName,
            progress: 0.0,
            status: TaskStatus.failed,
          ),
        );
      }
      return;
    }

    final liveTasks = await FileDownloader().allTasks(allGroups: true);
    for (final t in liveTasks) {
      if (t is DownloadTask) _taskCache[t.filename] = t;
    }

    for (final task in liveTasks) {
      if (task is! DownloadTask) continue;

      final record = await FileDownloader().database.recordForId(task.taskId);
      if (record == null) continue;

      // Only resume tasks the OS actually paused (e.g. after app restart).
      // NEVER call resume() on already-running tasks — that creates duplicates.
      if (record.status == TaskStatus.paused) {
        final persistedPhase = _persistedPhaseFor(task.filename);
        if (persistedPhase == DownloadPhase.downloading) {
          await FileDownloader().resume(task);
          await _persistPhase(task.filename, DownloadPhase.downloading);
        }
      }
    }
  }

  Future<DownloadPhase> resolvePhase(
      String taskId, String finalFilePath) async {
    final file = File(finalFilePath);
    if (file.existsSync() && file.lengthSync() > 0) {
      return DownloadPhase.completed;
    }

    final record = await FileDownloader().database.recordForId(taskId);
    if (record == null) return DownloadPhase.notStarted;

    switch (record.status) {
      case TaskStatus.running:
        return DownloadPhase.downloading;
      case TaskStatus.paused:
        return DownloadPhase.paused;
      case TaskStatus.failed:
        return DownloadPhase.failed;
      case TaskStatus.enqueued:
      case TaskStatus.waitingToRetry:
        return DownloadPhase.downloading;
      default:
        return DownloadPhase.notStarted;
    }
  }

  Future<void> startSttDownload({
    required String url,
    required String filename,
  }) async {
    await _cancelExistingTask(filename);

    final task = DownloadTask(
      url: url,
      filename: filename,
      group: 'stt',
      directory: 'temp_archives',
      baseDirectory: BaseDirectory.applicationDocuments,
      updates: Updates.statusAndProgress,
      allowPause: true,
    );
    _taskCache[filename] = task;
    await _stateManager.saveSttPhase(DownloadPhase.downloading);
    await _stateManager.saveSttProgress(0.0);
    await FileDownloader().enqueue(task);
  }

  Future<void> startLlmDownload({
    required String mainModelUrl,
    required String mainFilename,
    required String visionModelUrl,
    required String visionFilename,
  }) async {
    await _cancelExistingTask(mainFilename);
    await _cancelExistingTask(visionFilename);

    final task1 = DownloadTask(
      url: mainModelUrl,
      filename: mainFilename,
      group: 'llm',
      directory: 'assets/models/llm',
      baseDirectory: BaseDirectory.applicationDocuments,
      updates: Updates.statusAndProgress,
      allowPause: true,
    );
    final task2 = DownloadTask(
      url: visionModelUrl,
      filename: visionFilename,
      group: 'llm',
      directory: 'assets/models/llm',
      baseDirectory: BaseDirectory.applicationDocuments,
      updates: Updates.statusAndProgress,
      allowPause: true,
    );
    _taskCache[mainFilename] = task1;
    _taskCache[visionFilename] = task2;

    await _stateManager.saveLlmMainPhase(DownloadPhase.downloading);
    await _stateManager.saveLlmVisionPhase(DownloadPhase.downloading);
    await FileDownloader().enqueue(task1);
    await FileDownloader().enqueue(task2);
  }

  Future<void> startSingleLlmDownload({
    required String url,
    required String filename,
  }) async {
    await _cancelExistingTask(filename);

    final task = DownloadTask(
      url: url,
      filename: filename,
      group: 'llm',
      directory: 'assets/models/llm',
      baseDirectory: BaseDirectory.applicationDocuments,
      updates: Updates.statusAndProgress,
      allowPause: true,
    );
    _taskCache[filename] = task;

    if (filename == kLlmMainFile) {
      await _stateManager.saveLlmMainPhase(DownloadPhase.downloading);
    } else if (filename == kLlmVisionFile) {
      await _stateManager.saveLlmVisionPhase(DownloadPhase.downloading);
    }
    await FileDownloader().enqueue(task);
  }

  Future<bool> pauseDownload(String filename) async {
    final task = _taskCache[filename];
    if (task == null) return false;
    final success = await FileDownloader().pause(task);
    if (success) await _persistPhase(filename, DownloadPhase.paused);
    return success;
  }

  /// Resume a paused task. Guards against resuming an already-running task
  /// (which would create a duplicate), but otherwise lets the downloader
  /// decide whether the resume is valid.
  Future<bool> resumeDownload(String filename) async {
    final task = _taskCache[filename];
    if (task == null) return false;

    // Only guard against the case that caused duplicates: resuming a task
    // that is already actively running at the OS level.
    final record = await FileDownloader().database.recordForId(task.taskId);
    if (record != null && record.status == TaskStatus.running) {
      debugPrint(
          '[DownloadService] $filename is already running, skipping resume');
      return true;
    }

    final success = await FileDownloader().resume(task);
    if (success) await _persistPhase(filename, DownloadPhase.downloading);
    return success;
  }

  Future<bool> cancelDownload(String filename) async {
    final task = _taskCache[filename];
    if (task == null) return false;
    final success = await FileDownloader().cancel(task);
    if (success) {
      await _persistPhase(filename, DownloadPhase.notStarted);
      _taskCache.remove(filename);
    }
    return success;
  }

  Future<void> retryDownload({
    required String filename,
    required String url,
    required String group,
    required String directory,
  }) async {
    await cancelDownload(filename);

    final task = DownloadTask(
      url: url,
      filename: filename,
      group: group,
      directory: directory,
      baseDirectory: BaseDirectory.applicationDocuments,
      updates: Updates.statusAndProgress,
      allowPause: true,
    );
    _taskCache[filename] = task;
    await _persistPhase(filename, DownloadPhase.downloading);
    await FileDownloader().enqueue(task);
  }

  // ── File utilities ────────────────────────────────────────────────────────

  Future<void> deleteModel(String pathSuffix) async {
    final base = await _basePath;
    final file = File('$base/$pathSuffix');
    final dir = Directory('$base/$pathSuffix');
    if (await file.exists()) await file.delete();
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<bool> isModelDownloaded(String pathSuffix) async {
    final base = await _basePath;
    return File('$base/$pathSuffix').exists();
  }

  Future<bool> isFileValid(String relativePath) async {
    final base = await _basePath;
    final file = File('$base/$relativePath');
    if (!await file.exists()) return false;
    return (await file.length()) > 0;
  }

  Future<bool> verifyFileIntegrity(
      String filePath, String expectedHash) async {
    final file = File(filePath);
    if (!await file.exists()) return false;
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString() == expectedHash;
  }

  Future<List<Task>> getPendingDownloads(String group) async {
    try {
      final tasks = await FileDownloader().allTasks(group: group);
      return tasks;
    } catch (e) {
      debugPrint('[DownloadService] getPendingDownloads error: $e');
      return [];
    }
  }

  // ── Persistence accessors (used by ViewModel on cold start) ──────────────

  DownloadPhase get persistedSttPhase => _stateManager.sttPhase;
  double get persistedSttProgress => _stateManager.sttProgress;
  DownloadPhase get persistedLlmMainPhase => _stateManager.llmMainPhase;
  double get persistedLlmMainProgress => _stateManager.llmMainProgress;
  DownloadPhase get persistedLlmVisionPhase => _stateManager.llmVisionPhase;
  double get persistedLlmVisionProgress => _stateManager.llmVisionProgress;

  // ── Private: event handlers ───────────────────────────────────────────────

  Future<void> _handleStatusUpdate(TaskStatusUpdate update) async {
    final progress = update.status == TaskStatus.complete ? 1.0 : null;
    final phase = _taskStatusToPhase(update.status);
    await _persistPhase(update.task.filename, phase);
    debugPrint(
        "[DownloadService] Status update: ${update.task.filename} → ${update.status}");

    _updateController.add(
      ModelDownloadUpdate(
        filename: update.task.filename,
        progress: progress,
        status: update.status,
      ),
    );
  }

  Future<void> _handleProgressUpdate(TaskProgressUpdate update) async {
    await _persistProgress(update.task.filename, update.progress);
    _updateController.add(ModelDownloadUpdate(
      filename: update.task.filename,
      progress: update.progress,
      status: TaskStatus.running,
    ));
  }

  // ── Private: STT post-processing ─────────────────────────────────────────

  Future<void> _handleSttPostProcess(String archiveName) async {
    if (isInitializing) return;
    isInitializing = true;
    _updateController.add(ModelDownloadUpdate(
      filename: archiveName,
      progress: ModelDownloadUpdate.kProcessingStartSentinel,
      status: TaskStatus.running,
    ));
    _sttProcessingStepController.add('Preparing…');
    await _stateManager.saveSttPhase(DownloadPhase.processing);

    _sttProcessingStepController.add('Unpacking model files — this may take a minute');
    await _stateManager.markExtractionStarted();

    try {
      final tempDir = await _tempPath;
      final modelDir = await _basePath;

      final success = await compute(_extractArchive, {
        'archiveName': archiveName,
        'tempDir': tempDir,
        'modelDir': modelDir,
      });

      _extractionProgressController.add(1.0);

      if (!success) throw Exception('Extraction isolate reported failure');

      await _stateManager.markExtractionCompleted();
      await _stateManager.saveSttPhase(DownloadPhase.completed);
      await _stateManager.saveSttProgress(1.0);

      _updateController.add(const ModelDownloadUpdate(
        filename: 'stt_final',
        progress: 1.0,
        status: TaskStatus.complete,
      ));
    } catch (e, stack) {
      debugPrint('[DownloadService] Extraction error: $e');
      debugPrintStack(stackTrace: stack);

      await _stateManager.saveSttPhase(DownloadPhase.failed);

      _updateController.add(const ModelDownloadUpdate(
        filename: 'stt_final',
        progress: 0.0,
        status: TaskStatus.failed,
      ));
    } finally {
      isInitializing = false;
    }
  }

  // ── Private: helpers ──────────────────────────────────────────────────────

  /// Cancels any existing task for [filename] to prevent duplicate downloads.
  Future<void> _cancelExistingTask(String filename) async {
    final existing = _taskCache[filename];
    if (existing != null) {
      await FileDownloader().cancel(existing);
      _taskCache.remove(filename);
    }
  }

  Future<bool> _isSttArchivePresent() async {
    final tempDir = await _tempPath;
    final file = File('$tempDir/$kSttArchiveName');
    debugPrint("Archive path: ${file.path}");
    bool fileExists = await file.exists();
    debugPrint("Archive exists: $fileExists");
    if (!fileExists) return false;
    return (await file.length()) > 0;
  }

  DownloadPhase _taskStatusToPhase(TaskStatus status) {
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

  Future<void> _persistPhase(String filename, DownloadPhase phase) async {
    if (filename == kSttArchiveName) {
      await _stateManager.saveSttPhase(phase);
    } else if (filename == kLlmMainFile) {
      await _stateManager.saveLlmMainPhase(phase);
    } else if (filename == kLlmVisionFile) {
      await _stateManager.saveLlmVisionPhase(phase);
    }
  }

  Future<void> _persistProgress(String filename, double progress) async {
    if (filename == kSttArchiveName) {
      await _stateManager.saveSttProgress(progress);
    } else if (filename == kLlmMainFile) {
      await _stateManager.saveLlmMainProgress(progress);
    } else if (filename == kLlmVisionFile) {
      await _stateManager.saveLlmVisionProgress(progress);
    }
  }

  DownloadPhase _persistedPhaseFor(String filename) {
    if (filename == kSttArchiveName) return _stateManager.sttPhase;
    if (filename == kLlmMainFile) return _stateManager.llmMainPhase;
    if (filename == kLlmVisionFile) return _stateManager.llmVisionPhase;
    return DownloadPhase.notStarted;
  }
}
