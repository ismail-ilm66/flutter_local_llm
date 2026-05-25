// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:flutter_local_llm/core/enums/input_type.dart';

class Attachment {
  final String id;
  final InputType type;

  final int? messageId;

  /// Set when this attachment belongs to a notification (separate table).
  final int? notificationId;

  /// Local path for files/images selected from device
  final String? filePath;

  /// Remote URL for links or uploaded files
  final String? url;

  /// Preview image (for videos or link interactions)
  final String? thumbnail;

  /// Extracted text or user-provided description
  final String? transcript;

  Attachment({
    required this.id,
    required this.type,
    this.messageId,
    this.notificationId,
    this.filePath,
    this.url,
    this.thumbnail,
    this.transcript,
  });

  factory Attachment.fromJson(Map<String, dynamic> json) {
    return Attachment(
      id: json['id'] as String,
      type: InputType.values
          .firstWhere((e) => e.toString() == 'InputType.${json['type']}'),
      messageId: json['messageId'] as int?,
      notificationId: json['notificationId'] as int?,
      filePath: json['filePath'] as String?,
      url: json['url'] as String?,
      thumbnail: json['thumbnail'] as String?,
      transcript: json['transcript'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'messageId': messageId,
      'type': type.toString().split('.').last,
      'filePath': filePath,
      'url': url,
      'thumbnail': thumbnail,
      'transcript': transcript,
    };
  }

  Attachment copyWith({
    String? id,
    InputType? type,
    int? messageId,
    int? notificationId,
    String? filePath,
    String? url,
    String? thumbnail,
    String? transcript,
  }) {
    return Attachment(
      id: id ?? this.id,
      type: type ?? this.type,
      messageId: messageId ?? this.messageId,
      notificationId: notificationId ?? this.notificationId,
      filePath: filePath ?? this.filePath,
      url: url ?? this.url,
      thumbnail: thumbnail ?? this.thumbnail,
      transcript: transcript ?? this.transcript,
    );
  }
}
