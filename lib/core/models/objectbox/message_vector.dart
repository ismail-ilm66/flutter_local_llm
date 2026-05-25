import 'package:objectbox/objectbox.dart';

/// ObjectBox entity that stores the 384-dimensional MiniLM embedding for a
/// chat message, together with enough metadata to:
///   • filter searches by conversation, and
///   • look up the full message in Sqflite.
///
/// The HNSW index uses *cosine* distance so dot-product on L2-normalised
/// vectors equals cosine similarity (matches EmbeddingService output).
@Entity()
class MessageVector {
  @Id()
  int id; // ObjectBox auto-id (different from Sqflite message id)

  /// The Sqflite `messages.id` — used to load the full ChatMessage after search.
  int sqfliteMessageId;

  /// Mirrors `messages.conversationId` — lets us scope searches to one chat.
  int conversationId;

  /// Snapshot of the raw text that was embedded.
  /// Useful for debugging / displaying snippets without a second DB query.
  String content;

  /// 384-dimensional float vector from all-MiniLM-L6-v2.
  ///
  /// @HnswIndex parameters:
  ///   dimensions   — must match the model output (384 for MiniLM-L6).
  ///   distanceType — cosine aligns with the L2-normalised embeddings we produce.
  ///   neighborsPerNode (m) — 16 is a balanced default for mobile datasets.
  ///   indexingSearchCount (efConstruction) — 200 gives good recall at index time.
  @HnswIndex(
    dimensions: 384,
    distanceType: VectorDistanceType.cosine,
    neighborsPerNode: 16,
    indexingSearchCount: 200,
  )
  @Property(type: PropertyType.floatVector)
  List<double>? embedding;

  /// Unix epoch ms — mirrors messages.timestamp for optional time-based filtering.
  int timestampMs;

  MessageVector({
    this.id = 0, // 0 means "let ObjectBox assign"
    required this.sqfliteMessageId,
    required this.conversationId,
    required this.content,
    this.embedding,
    required this.timestampMs,
  });
}
