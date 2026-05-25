import 'package:flutter_local_llm/core/enums/notification_category.dart';

class Conversation {
  final int? id;
  final String name;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final NotificationCategory category;
  /// True for conversations created manually from the Spaces screen (not chat).
  final bool isManualSpace;

  Conversation({
    this.id,
    required this.name,
    required this.createdAt,
    this.updatedAt,
    this.category = NotificationCategory.personal,
    this.isManualSpace = false,
  });

  factory Conversation.fromMap(Map<String, dynamic> map) {
    return Conversation(
      id: map['id'] as int,
      name: map['name'] as String,
      createdAt: DateTime.parse(map['createdAt'] as String),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'] as String)
          : null,
      category: NotificationCategory.values.firstWhere(
        (e) => e.name == map['category'],
        orElse: () => NotificationCategory.personal,
      ),
      isManualSpace: (map['isManualSpace'] as int? ?? 0) == 1,
    );
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': (updatedAt ?? createdAt).toIso8601String(),
        'category': category.name,
        'isManualSpace': isManualSpace ? 1 : 0,
      };

  Conversation copyWith({
    int? id,
    String? name,
    DateTime? createdAt,
    DateTime? updatedAt,
    NotificationCategory? category,
    bool? isManualSpace,
  }) {
    return Conversation(
      id: id ?? this.id,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      category: category ?? this.category,
      isManualSpace: isManualSpace ?? this.isManualSpace,
    );
  }
}
