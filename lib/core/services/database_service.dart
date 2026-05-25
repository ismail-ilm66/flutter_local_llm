import 'dart:io';

import 'package:flutter_local_llm/core/models/attachment_model.dart';
import 'package:flutter_local_llm/core/models/chat_message.dart';
import 'package:flutter_local_llm/core/models/conversation_model.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseService {
  static const _kDbName = 'app.db';
  static const _kVersion = 7;
  Database? _database;

  Future<Database> get database async {
    try {
      if (_database != null) return _database!;
      _database = await _initDB('notifications.db');
      return _database!;
    } catch (e, stackTrace) {
      debugPrint("Error getting database instance: $e");
      debugPrint("StackTrace: $stackTrace");
      rethrow;
    }
  }

  Future<Database> _initDB(String filePath) async {
    try {
      final dbPath = await getDatabasesPath();
      final oldDbpath = join(dbPath, 'notifications.db');
      final newDbPath = join(dbPath, _kDbName);
      if (await File(oldDbpath).exists()) {
        await File(oldDbpath).rename(newDbPath);
      }

      return await openDatabase(
        newDbPath,
        version: _kVersion,
        onCreate: _createDB,
        onUpgrade: _onUpgrade,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      );
    } catch (e, stackTrace) {
      debugPrint("Error initializing database: $e");
      debugPrint("StackTrace: $stackTrace");
      rethrow;
    }
  }

  Future<void> _createDB(Database db, int version) async {
    try {
      await _createConversationsTable(db);
      await _createMessagesTable(db);
      await _createAttachmentsTable(db);
      debugPrint('DatabaseService: all tables created at v$version');
      debugPrint("Database table created successfully");
    } catch (e, stackTrace) {
      debugPrint("Error creating database table: $e");
      debugPrint("StackTrace: $stackTrace");
      rethrow;
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    debugPrint('DatabaseService: upgrading from v$oldVersion → v$newVersion');
    if (oldVersion < 4) {
      await _createConversationsTable(db);
      await _createMessagesTable(db);
      await _createAttachmentsTable(db);
    }
    if (oldVersion < 6) {
      await db.execute(
        "ALTER TABLE conversations ADD COLUMN category TEXT NOT NULL DEFAULT 'personal'",
      );
      await db.execute(
        "ALTER TABLE conversations ADD COLUMN isManualSpace INTEGER NOT NULL DEFAULT 0",
      );
    }
  }

  Future<void> _createConversationsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS conversations (
        id            INTEGER PRIMARY KEY AUTOINCREMENT,
        name          TEXT    NOT NULL,
        createdAt     TEXT    NOT NULL,
        updatedAt     TEXT    NOT NULL,
        category      TEXT    NOT NULL DEFAULT 'personal',
        isManualSpace INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> _createMessagesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS messages (
        id             INTEGER PRIMARY KEY AUTOINCREMENT,
        conversationId INTEGER NOT NULL,
        content        TEXT    NOT NULL,
        sender         TEXT    NOT NULL,
        timestamp      TEXT    NOT NULL,
        isVectorized   INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (conversationId)
          REFERENCES conversations (id) ON DELETE CASCADE
      )
    ''');
    // Index used by the sync poller — keeps polling fast even with many rows.
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_messages_is_vectorized
        ON messages (isVectorized)
    ''');
  }

  Future<void> _createAttachmentsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS attachments (
        id         TEXT    PRIMARY KEY,
        messageId  INTEGER NOT NULL,
        type       TEXT    NOT NULL,
        filePath   TEXT,
        url        TEXT,
        thumbnail  TEXT,
        transcript TEXT,
        FOREIGN KEY (messageId)
          REFERENCES messages (id) ON DELETE CASCADE
      )
    ''');
  }

// -- CRUD Operations For Conversations:
  Future<int> createConversation(Conversation conversation) async {
    try {
      final db = await database;
      final id = await db.insert(
        'conversations',
        conversation.toMap()..remove('id'),
      );
      debugPrint('DatabaseService: conversation created id=$id');
      return id;
    } catch (e) {
      debugPrint('Error creating conversation: $e');
      rethrow;
    }
  }

  Future<Conversation?> getConversation(int id) async {
    try {
      final db = await database;
      final rows = await db.query(
        'conversations',
        where: 'id = ?',
        whereArgs: [id],
      );

      return rows.isEmpty ? null : Conversation.fromMap(rows.first);
    } catch (e) {
      debugPrint('Error fetching conversation (id=$id): $e');
      rethrow;
    }
  }

  /// Returns chat-created conversations only (no manual spaces).
  Future<List<Conversation>> getAllConversations() async {
    try {
      final db = await database;
      final rows = await db.query(
        'conversations',
        where: 'isManualSpace = 0',
        orderBy: 'updatedAt DESC',
      );
      return rows.map(Conversation.fromMap).toList();
    } catch (e) {
      debugPrint('Error fetching all conversations: $e');
      rethrow;
    }
  }

  /// Returns all conversations including manual spaces (used by SpacesView).
  Future<List<Conversation>> getAllConversationsIncludingSpaces() async {
    try {
      final db = await database;
      final rows = await db.query('conversations', orderBy: 'updatedAt DESC');
      return rows.map(Conversation.fromMap).toList();
    } catch (e) {
      debugPrint('Error fetching all conversations (with spaces): $e');
      rethrow;
    }
  }

  Future<void> updateConversationCategory(
    int id,
    String category,
  ) async {
    try {
      final db = await database;
      await db.update(
        'conversations',
        {
          'category': category,
          'updatedAt': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    } catch (e) {
      debugPrint('Error updating conversation category (id=$id): $e');
      rethrow;
    }
  }

  Future<void> updateConversationName(int id, String name) async {
    try {
      final db = await database;

      await db.update(
        'conversations',
        {
          'name': name,
          'updatedAt': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    } catch (e) {
      debugPrint('Error updating conversation name (id=$id): $e');
      rethrow;
    }
  }

  Future<void> deleteConversation(int id) async {
    try {
      final db = await database;

      await db.delete(
        'conversations',
        where: 'id = ?',
        whereArgs: [id],
      );
    } catch (e) {
      debugPrint('Error deleting conversation (id=$id): $e');
      rethrow;
    }
  }

  Future<int> createMessage(ChatMessage message) async {
    try {
      final db = await database;
      late int messageId;

      await db.transaction((txn) async {
        final row = message.toJson()..remove('id');
        messageId = await txn.insert('messages', row);

        for (final attachment in message.attachments) {
          await txn.insert(
            'attachments',
            attachment.copyWith(messageId: messageId).toJson(),
          );
        }
      });

      await db.update(
        'conversations',
        {'updatedAt': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [message.conversationId],
      );

      debugPrint('DatabaseService: message created id=$messageId');
      return messageId;
    } catch (e) {
      debugPrint('Error creating message: $e');
      rethrow;
    }
  }

  Future<List<ChatMessage>> getMessagesForConversation(
    int conversationId,
  ) async {
    try {
      final db = await database;
      final messageRows = await db.query(
        'messages',
        where: 'conversationId = ?',
        whereArgs: [conversationId],
        orderBy: 'timestamp ASC',
      );

      return await _hydrateMessages(db, messageRows);
    } catch (e) {
      debugPrint(
          'Error fetching messages for conversation (id=$conversationId): $e');
      rethrow;
    }
  }

  Future<List<ChatMessage>> getUnvectorizedMessages({int limit = 20}) async {
    try {
      final db = await database;
      final rows = await db.query(
        'messages',
        where: 'isVectorized = 0',
        orderBy: 'timestamp ASC',
        limit: limit,
      );

      return await _hydrateMessages(db, rows);
    } catch (e) {
      debugPrint('Error fetching unvectorized messages: $e');
      rethrow;
    }
  }

  Future<List<ChatMessage>> getMessagesByIds(List<int> ids) async {
    try {
      if (ids.isEmpty) return [];

      final db = await database;
      final placeholders = List.filled(ids.length, '?').join(',');

      final rows = await db.rawQuery(
        'SELECT * FROM messages WHERE id IN ($placeholders)',
        ids,
      );

      final messages = await _hydrateMessages(db, rows);
      final indexed = {for (final m in messages) m.id!: m};

      return ids.map((id) => indexed[id]).whereType<ChatMessage>().toList();
    } catch (e) {
      debugPrint('Error fetching messages by ids: $e');
      rethrow;
    }
  }

  Future<void> markMessageVectorized(int messageId) async {
    try {
      final db = await database;
      await db.update(
        'messages',
        {'isVectorized': 1},
        where: 'id = ?',
        whereArgs: [messageId],
      );
    } catch (e) {
      debugPrint('Error marking message vectorized (id=$messageId): $e');
      rethrow;
    }
  }

  Future<void> deleteMessage(int id) async {
    try {
      final db = await database;
      await db.delete(
        'messages',
        where: 'id = ?',
        whereArgs: [id],
      );
    } catch (e) {
      debugPrint('Error deleting message (id=$id): $e');
      rethrow;
    }
  }

// ══════════════════════════════════════════════════════════════════════════
// ATTACHMENTS
// ══════════════════════════════════════════════════════════════════════════

  Future<List<Attachment>> getAttachmentsForMessage(int messageId) async {
    try {
      final db = await database;
      final rows = await db.query(
        'attachments',
        where: 'messageId = ?',
        whereArgs: [messageId],
      );

      return rows.map(Attachment.fromJson).toList();
    } catch (e) {
      debugPrint('Error fetching attachments for message (id=$messageId): $e');
      rethrow;
    }
  }

  Future<void> upsertAttachment(Attachment attachment) async {
    try {
      final db = await database;
      await db.insert(
        'attachments',
        attachment.toJson(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('Error upserting attachment: $e');
      rethrow;
    }
  }

  Future<List<ChatMessage>> getAllMessages() async {
    try {
      final db = await database;
      final rows = await db.query('messages',
          orderBy: 'conversationId ASC, timestamp ASC');
      return await _hydrateMessages(db, rows);
    } catch (e) {
      debugPrint('Error fetching all messages: $e');
      rethrow;
    }
  }

  Future<void> updateMessageContent(int id, String newContent) async {
    try {
      final db = await database;
      await db.update(
        'messages',
        {'content': newContent, 'isVectorized': 0},
        where: 'id = ?',
        whereArgs: [id],
      );
    } catch (e) {
      debugPrint('Error updating message content (id=$id): $e');
      rethrow;
    }
  }

  Future<void> resetAllVectorization() async {
    try {
      final db = await database;
      await db.update('messages', {'isVectorized': 0});
    } catch (e) {
      debugPrint('Error resetting vectorization flags: $e');
      rethrow;
    }
  }

// Helper:
  Future<List<ChatMessage>> _hydrateMessages(
    Database db,
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return [];

    final ids = rows.map((r) => r['id'] as int).toList();
    final placeholders = List.filled(ids.length, '?').join(',');
    final attachmentRows = await db.rawQuery(
      'SELECT * FROM attachments WHERE messageId IN ($placeholders)',
      ids,
    );

    // Group attachments by messageId for O(n) hydration.
    final attachmentsByMessage = <int, List<Attachment>>{};
    for (final row in attachmentRows) {
      final mid = row['messageId'] as int;
      attachmentsByMessage
          .putIfAbsent(mid, () => [])
          .add(Attachment.fromJson(row));
    }

    return rows
        .map((row) => ChatMessage.fromJson(
              row,
              attachments: attachmentsByMessage[row['id'] as int] ?? [],
            ))
        .toList();
  }
}
