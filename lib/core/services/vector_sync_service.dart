import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chat_message.dart';
import 'database_service.dart';
import 'embedding_service.dart';
import 'vector_store_service.dart';

class VectorSyncService {
  final DatabaseService _databaseService;
  final EmbeddingService _embedder;
  final VectorStoreService _vectorStore;

  /// How often to poll for unvectorized messages.
  final Duration pollInterval;

  /// Maximum messages to embed per polling tick.
  /// Keeps each tick short so the event loop stays responsive.
  final int batchSize;

  Timer? _timer;
  bool _running = false; // guards against overlapping ticks

  VectorSyncService({
    required DatabaseService databaseService,
    required EmbeddingService embedder,
    required VectorStoreService vectorStore,
    this.pollInterval = const Duration(minutes: 3),
    this.batchSize = 5,
  }) : _databaseService = databaseService,
       _embedder = embedder,
       _vectorStore = vectorStore;

  // ── Lifecycle ────────────────────────────────────────────────────────────

  /// Start the background sync loop.
  /// Safe to call multiple times — subsequent calls are no-ops.
  void start() {
    if (_timer != null) return;
    debugPrint(
        'VectorSyncService: started (interval=${pollInterval.inSeconds}s)');
    // Fire immediately so freshly sent messages don't wait a full interval.
    _tick();
    _timer = Timer.periodic(pollInterval, (_) => _tick());
  }

  /// Pause the sync loop (e.g. when the app goes to the background).
  void stop() {
    _timer?.cancel();
    _timer = null;
    debugPrint('VectorSyncService: stopped');
  }

  bool get isRunning => _timer != null;

  /// Whether a sync tick is currently in progress (from timer or manual sync).
  bool get isSyncing => _running;

  /// Run sync immediately. Processes unsynced messages in batches until none
  /// remain. Returns true if sync ran, false if another sync was already in
  /// progress (e.g. background timer) — caller can show "Already syncing" in that case.
  /// Safe to call from UI.
  ///
  /// If the background timer fires while we're syncing, its _tick no-ops
  /// (guarded by _running). If user taps while background is syncing,
  /// we return false immediately.
  Future<bool> syncNow() async {
    if (_running) return false;
    try {
      await _tick();
      while (true) {
        if (_running) break; // Background grabbed control; we're done.
        final messages =
            await _databaseService.getUnvectorizedMessages(limit: 1);
        if (messages.isEmpty) break;
        await _tick();
      }
    } catch (e, st) {
      debugPrint('VectorSyncService: syncNow error — $e\n$st');
    }
    return true;
  }


  // ── Core logic ────────────────────────────────────────────────────────────

  Future<void> _tick() async {
    print('VectorSyncService: tick');
    if (_running) return;
    _running = true;
    print('VectorSyncService: tick started');
    try {
      final messages =
          await _databaseService.getUnvectorizedMessages(limit: batchSize);
      if (messages.isEmpty) {
        debugPrint('VectorSyncService: no messages to vectorize');
        return;
      }

      debugPrint('VectorSyncService: processing ${messages.length} messages');
      for (final message in messages) {
        await _processMessage(message);
      }
    } catch (e, st) {
      // Never let an exception kill the timer.
      debugPrint('VectorSyncService: tick error — $e\n$st');
    } finally {
      _running = false;
    }
  }

  Future<void> _processMessage(ChatMessage message) async {
    try {
      final text = _buildEmbeddingText(message);

      // ORT runAsync() moves inference off the Dart event loop internally.
      // For very high throughput you can wrap this in compute() to also
      // offload the Dart tokenisation work:
      //
      //   final embedding = await compute(_embedInIsolate, text);
      //
      // But for typical chat volumes the current approach is sufficient.
      final embedding = await _embedder.embed(text);

      _vectorStore.saveVector(
        sqfliteMessageId: message.id!,
        conversationId: message.conversationId ?? 0,
        content: message.content,
        embedding: embedding,
        timestamp: message.timestamp,
      );

      await _databaseService.markMessageVectorized(message.id!);

      debugPrint('VectorSyncService: vectorized message ${message.id}');
    } catch (e, st) {
      // Log and skip — the message stays isVectorized=0 and will be retried
      // on the next tick.  This prevents one bad message from blocking others.
      debugPrint('VectorSyncService: failed message ${message.id} — $e\n$st');
    }
  }

  /// Builds a rich text string from the message and its attachments for
  /// embedding.  Concatenating transcripts gives the model more semantic
  /// signal than the bare message text alone.
  String _buildEmbeddingText(ChatMessage message) {
    final buffer = StringBuffer(message.content);

    for (final attachment in message.attachments) {
      if (attachment.transcript != null &&
          attachment.transcript!.trim().isNotEmpty) {
        buffer
          ..write(' ')
          ..write(attachment.transcript!.trim());
      }
    }

    return buffer.toString().trim();
  }
}

// ── Top-level function for compute() use (if needed in the future) ──────────
//
// Must be a top-level function to be used with compute().
// Uncomment if you switch to isolate-based tokenisation.
//
// Future<List<double>> _embedInIsolate(String text) async {
//   final service = EmbeddingService();
//   await service.initialize();
//   return service.embed(text);
// }
