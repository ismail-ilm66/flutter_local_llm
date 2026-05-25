// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:flutter_local_llm/core/enums/input_type.dart';
import 'package:flutter_local_llm/core/enums/message_sender.dart';
import 'package:flutter_local_llm/core/models/attachment_model.dart';

class ChatMessage {
  final int? id;
  final int? conversationId;
  final String content;
  final MessageSender sender;
  final DateTime timestamp;
  final List<Attachment> attachments;
  final bool isVectorized;

  bool get hasVoice => attachments.any((a) => a.type == InputType.voice);

  ChatMessage({
    this.id,
    this.conversationId,
    required this.content,
    required this.sender,
    required this.timestamp,
    this.attachments = const [],
    this.isVectorized = false,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json,
      {List<Attachment> attachments = const []}) {
    return ChatMessage(
      id: json['id'] as int,
      conversationId: json['conversationId'] as int,
      content: json['content'] as String,
      sender: MessageSender.values
          .firstWhere((e) => e.toString() == 'MessageSender.${json['sender']}'),
      timestamp: DateTime.parse(json['timestamp'] as String),
      attachments: attachments,
      isVectorized: (json['isVectorized'] as int) == 1,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'conversationId': conversationId,
      'content': content,
      'sender': sender.toString().split('.').last,
      'timestamp': timestamp.toIso8601String(),
      // 'attachments': attachments.map((e) => e.toJson()).toList(),
      'isVectorized': isVectorized ? 1 : 0,
    };
  }

  ChatMessage copyWith({
    int? id,
    String? content,
    int? conversationId,
    MessageSender? sender,
    DateTime? timestamp,
    List<Attachment>? attachments,
    bool? isVectorized,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      content: content ?? this.content,
      conversationId: conversationId ?? this.conversationId,
      sender: sender ?? this.sender,
      timestamp: timestamp ?? this.timestamp,
      attachments: attachments ?? this.attachments,
      isVectorized: isVectorized ?? this.isVectorized,
    );
  }
}
