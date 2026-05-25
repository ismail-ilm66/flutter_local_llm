import 'package:flutter_local_llm/core/models/objectbox/message_vector.dart';
import 'package:flutter_local_llm/objectbox.g.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class VectorStoreService {
  Store? _store;
  Box<MessageVector>? _box;

  Future<void> init() async {
    final docsDir = await getApplicationDocumentsDirectory();
    _store = await openStore(directory: '${docsDir.path}/objectbox');
    _box = _store!.box<MessageVector>();
    debugPrint('VectorStoreService: ObjectBox store opened');
  }

  void close() {
    _store?.close();
    _store = null;
    _box = null;
  }

  Box<MessageVector> get _b {
    assert(_box != null, 'VectorStoreService.init() was not called');
    return _box!;
  }

  // ── Write ────────────────────────────────────────────────────────────────

  /// Persists (or replaces) the embedding for a Sqflite message.
  void saveVector({
    required int sqfliteMessageId,
    required int conversationId,
    required String content,
    required List<double> embedding,
    required DateTime timestamp,
  }) {
    // Replace any existing vector for the same Sqflite message.
    final existing = _b
        .query(MessageVector_.sqfliteMessageId.equals(sqfliteMessageId))
        .build()
        .findFirst();

    final entity = MessageVector(
      id: existing?.id ?? 0,
      sqfliteMessageId: sqfliteMessageId,
      conversationId: conversationId,
      content: content,
      embedding: embedding,
      timestampMs: timestamp.millisecondsSinceEpoch,
    );

    _b.put(entity);
  }

  /// Removes the vector entry for a message (call when deleting the message).
  void deleteVector(int sqfliteMessageId) {
    final id = _b
        .query(MessageVector_.sqfliteMessageId.equals(sqfliteMessageId))
        .build()
        .findFirst()
        ?.id;
    if (id != null) _b.remove(id);
  }

  /// Removes all vector entries.
  void clearAllVectors() {
    _b.removeAll();
    debugPrint('VectorStoreService: all vectors cleared');
  }

  // ── Read / Search ─────────────────────────────────────────────────────────

  /// HNSW approximate nearest-neighbour search.
  ///
  /// [queryVector]    384-dimensional L2-normalised embedding.
  /// [topK]           Maximum number of results to return.
  /// [conversationId] When non-null, restricts search to one conversation.
  ///
  /// Returns a list of [MessageVector]s in relevance order (most similar first).
  List<MessageVector> search(
    List<double> queryVector, {
    required int topK,
    int? conversationId,
  }) {
    final nearestCondition =
        MessageVector_.embedding.nearestNeighborsF32(queryVector, topK);

    // Optionally narrow to a single conversation.
    final condition = conversationId != null
        ? nearestCondition
            .and(MessageVector_.conversationId.equals(conversationId))
        : nearestCondition;

    final query = _b.query(condition).build();
    // findWithScores returns ObjectWithScore<MessageVector> sorted by distance.
    final results = query.findWithScores();
    query.close();

    return results.map((r) => r.object).toList();
  }
}
