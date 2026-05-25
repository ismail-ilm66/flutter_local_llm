import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/conversation_model.dart';
import '../../core/providers/providers.dart';
import '../../core/services/database_service.dart';

class ConversationsController extends StateNotifier<AsyncValue<List<Conversation>>> {
  ConversationsController(this._db) : super(const AsyncValue.loading()) {
    refresh();
  }

  final DatabaseService _db;

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    try {
      final list = await _db.getAllConversations();
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> delete(int id) async {
    await _db.deleteConversation(id);
    final current = state.valueOrNull ?? [];
    state = AsyncValue.data(current.where((c) => c.id != id).toList());
  }

  Future<void> rename(int id, String newName) async {
    await _db.updateConversationName(id, newName);
    await refresh();
  }
}

final conversationsControllerProvider = StateNotifierProvider<
    ConversationsController, AsyncValue<List<Conversation>>>((ref) {
  return ConversationsController(ref.watch(databaseServiceProvider));
});
