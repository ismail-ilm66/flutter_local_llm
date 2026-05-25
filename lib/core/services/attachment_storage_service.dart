import 'dart:io';

import 'package:flutter_local_llm/core/models/attachment_model.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class AttachmentStorageService {
  static const _kAttachmentsFolder = 'attachments';
  static const _uuid = Uuid();

  /// Returns the permanent attachments directory, creating it if needed.
  Future<Directory> get _attachmentsDir async {
    final docsDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docsDir.path, _kAttachmentsFolder));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  Future<Attachment> persist(Attachment rawAttachment) async {
    final sourcePath = rawAttachment.filePath;
    if (sourcePath == null) return rawAttachment;

    final source = File(sourcePath);
    if (!source.existsSync()) {
      debugPrint(
        'AttachmentStorageService: source file not found — $sourcePath',
      );
      return rawAttachment;
    }

    // Already in the permanent folder — no copy needed.
    final dir = await _attachmentsDir;
    if (p.isWithin(dir.path, sourcePath)) return rawAttachment;

    final ext = p.extension(sourcePath);
    final fileName = '${_uuid.v4()}$ext';
    final dest = File(p.join(dir.path, fileName));

    try {
      await source.copy(dest.path);
      debugPrint('AttachmentStorageService: copied → ${dest.path}');
      return rawAttachment.copyWith(filePath: dest.path);
    } catch (e, st) {
      debugPrint('AttachmentStorageService: copy failed — $e\n$st');
      rethrow;
    }
  }

  /// Convenience method: persists all attachments in a list.
  Future<List<Attachment>> persistAll(List<Attachment> attachments) async {
    final results = <Attachment>[];
    for (final a in attachments) {
      results.add(await persist(a));
    }
    return results;
  }

  /// Deletes the physical file referenced by an attachment (call before
  /// deleting the Sqflite row to avoid orphaned files).
  Future<void> delete(Attachment attachment) async {
    final path = attachment.filePath;
    if (path == null) return;

    final file = File(path);
    if (file.existsSync()) {
      await file.delete();
      debugPrint('AttachmentStorageService: deleted $path');
    }
  }
}
