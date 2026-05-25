import '../models/chat_message.dart';
import 'database_service.dart';
import 'embedding_service.dart';
import 'vector_store_service.dart';

/// High-level RAG helper.
///
/// Typical call flow inside your AI handler:
///
/// ```dart
/// // 1. Build query embedding from the user's latest message.
/// final queryEmbedding = await embeddingService.embed(userMessage);
///
/// // 2. Retrieve semantically relevant past messages.
/// final context = await ragService.retrieveContext(
///   queryEmbedding: queryEmbedding,
///   topK: 5,
///   conversationId: currentConversationId,
/// );
///
/// // 3. Build the LLM prompt.
/// final prompt = ragService.buildContextPrompt(context, userMessage);
///
/// // 4. Send prompt to your local / remote LLM.
/// final reply = await llm.complete(prompt);
/// ```
class RagService {
  final DatabaseService _db;
  final EmbeddingService _embedder;
  final VectorStoreService _vectorStore;

  RagService({
    required DatabaseService db,
    required EmbeddingService embedder,
    required VectorStoreService vectorStore,
  }) : _db = db, _embedder = embedder, _vectorStore = vectorStore;

  // ── Core retrieval ────────────────────────────────────────────────────────

  /// Returns the top-[topK] most semantically similar [ChatMessage] objects
  /// to [queryEmbedding], optionally scoped to [conversationId].
  ///
  /// Messages are returned in relevance order (most similar first) so you
  /// can simply take `context.first` for the best match, or pass the full
  /// list to your LLM as few-shot examples.
  Future<List<ChatMessage>> retrieveContext({
    required List<double> queryEmbedding,
    int topK = 5,
    int? conversationId,
  }) async {
    final vectors = _vectorStore.search(
      queryEmbedding,
      topK: topK,
      conversationId: conversationId,
    );

    if (vectors.isEmpty) return [];

    final sqfliteIds = vectors.map((v) => v.sqfliteMessageId).toList();
    // getMessagesByIds preserves relevance order.
    return _db.getMessagesByIds(sqfliteIds);
  }

  /// Convenience: embeds the query text AND retrieves context in one call.
  Future<List<ChatMessage>> retrieveContextForText({
    required String queryText,
    int topK = 5,
    int? conversationId,
  }) async {
    final queryEmbedding = await _embedder.embed(queryText);
    return retrieveContext(
      queryEmbedding: queryEmbedding,
      topK: topK,
      conversationId: conversationId,
    );
  }

  // ── Prompt building ────────────────────────────────────────────────────────

  /// Formats retrieved context messages into a prompt block suitable for
  /// injection before the user's latest message.
  ///
  /// The context is prepended as a plain prose preamble so the model treats
  /// it as background information and does not echo the formatting markers
  /// back in its reply.
  String buildContextPrompt(
    List<ChatMessage> contextMessages,
    String userQuery,
  ) {
    if (contextMessages.isEmpty) return userQuery;

    final buffer = StringBuffer(userQuery);
    buffer.write(
      '\n\nFor reference, here are some relevant excerpts from our conversation:\n\n',
    );
    for (final msg in contextMessages) {
      final role = msg.sender.name == 'user' ? 'You' : 'Assistant';
      buffer
        ..write(role)
        ..write(': ')
        ..writeln(msg.content.trim());
    }
    return buffer.toString();
  }

  // ── Similarity scoring (optional utility) ─────────────────────────────────

  /// Computes cosine similarity between two L2-normalised vectors.
  /// Since EmbeddingService already L2-normalises, this is just a dot product.
  double cosineSimilarity(List<double> a, List<double> b) {
    assert(a.length == b.length, 'Vector dimensions must match');
    double dot = 0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
    }
    return dot; // range: [-1, 1], higher = more similar
  }
}
