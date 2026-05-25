import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/attachment_save_service.dart';
import '../services/attachment_storage_service.dart';
import '../services/database_service.dart';
import '../services/download_service.dart';
import '../services/download_state_service.dart';
import '../services/embedding_service.dart';
import '../services/llm_service.dart';
import '../services/microphone_permission_service.dart';
import '../services/pdf_text_service.dart';
import '../services/permission_service.dart';
import '../services/rag_service.dart';
import '../services/speech_recognition_service_service.dart';
import '../services/text_to_speech_service.dart';
import '../services/vector_store_service.dart';
import '../services/vector_sync_service.dart';

// ── Async primitives ────────────────────────────────────────────────────────

final sharedPreferencesProvider = FutureProvider<SharedPreferences>((ref) {
  return SharedPreferences.getInstance();
});

// ── Singletons (no async init) ──────────────────────────────────────────────

final databaseServiceProvider = Provider<DatabaseService>((ref) {
  return DatabaseService();
});

final permissionServiceProvider = Provider<PermissionService>((ref) {
  return PermissionService();
});

final attachmentStorageServiceProvider =
    Provider<AttachmentStorageService>((ref) {
  return AttachmentStorageService();
});

final attachmentSaveServiceProvider = Provider<AttachmentSaveService>((ref) {
  return AttachmentSaveService.instance;
});

final pdfTextServiceProvider = Provider<PdfTextService>((ref) {
  return PdfTextService.instance;
});

final microphonePermissionServiceProvider =
    Provider<MicrophonePermissionService>((ref) {
  return MicrophonePermissionService.instance;
});

// ── Services with async init ────────────────────────────────────────────────

/// Initializes once; subsequent reads reuse the instance.
final vectorStoreServiceProvider =
    FutureProvider<VectorStoreService>((ref) async {
  final service = VectorStoreService();
  await service.init();
  ref.onDispose(service.close);
  return service;
});

final embeddingServiceProvider = FutureProvider<EmbeddingService>((ref) async {
  final service = EmbeddingService();
  await service.initialize();
  return service;
});

final textToSpeechServiceProvider =
    FutureProvider<TextToSpeechService>((ref) async {
  final service = TextToSpeechService();
  await service.initTts();
  return service;
});

final downloadStateServiceProvider =
    FutureProvider<DownloadStateService>((ref) async {
  final prefs = await ref.watch(sharedPreferencesProvider.future);
  return DownloadStateService(prefs);
});

final downloadServiceProvider = FutureProvider<DownloadService>((ref) async {
  final stateManager = await ref.watch(downloadStateServiceProvider.future);
  return DownloadService(stateManager);
});

final llmServiceProvider = ChangeNotifierProvider<LlmService>((ref) {
  return LlmService();
});

// ── Composed services (depend on others) ────────────────────────────────────

final ragServiceProvider = FutureProvider<RagService>((ref) async {
  final db = ref.watch(databaseServiceProvider);
  final embedder = await ref.watch(embeddingServiceProvider.future);
  final vectorStore = await ref.watch(vectorStoreServiceProvider.future);
  return RagService(db: db, embedder: embedder, vectorStore: vectorStore);
});

final vectorSyncServiceProvider =
    FutureProvider<VectorSyncService>((ref) async {
  final db = ref.watch(databaseServiceProvider);
  final embedder = await ref.watch(embeddingServiceProvider.future);
  final vectorStore = await ref.watch(vectorStoreServiceProvider.future);
  final service = VectorSyncService(
    databaseService: db,
    embedder: embedder,
    vectorStore: vectorStore,
  );
  ref.onDispose(service.stop);
  return service;
});

/// Watch this provider once at startup (e.g. in main App or the chat screen)
/// to kick off the background vector sync loop. Returns true when the service
/// is running so callers can confirm it started without exposing the instance.
final vectorSyncBootstrapProvider = FutureProvider<bool>((ref) async {
  final service = await ref.watch(vectorSyncServiceProvider.future);
  service.start();
  return service.isRunning;
});

/// Returns the STT singleton without initializing the model — initialization
/// only happens when the user actually triggers voice input (and only if the
/// model has been downloaded). This avoids failing the app boot when STT is
/// not yet set up.
final speechRecognitionServiceProvider =
    Provider<SpeechRecognitionService>((ref) {
  return SpeechRecognitionService.instance;
});
