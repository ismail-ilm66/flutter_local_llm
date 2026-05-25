import 'dart:io';

import 'package:flutter_local_llm/core/constants/helper_functions.dart';
import 'package:flutter_local_llm/core/enums/input_type.dart';
import 'package:flutter_local_llm/core/models/attachment_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Saves chat / space attachments to local storage.
/// Images are copied to a local directory (Photos/gallery save via Gal removed).
/// Other files: Android → public Downloads (MediaStore); iOS → app
/// Documents/Downloads (visible in Files); desktop → user Downloads when available.
class AttachmentSaveService {
  AttachmentSaveService._();
  static final AttachmentSaveService instance = AttachmentSaveService._();

  static const _androidSaveChannel =
      MethodChannel('com.diffusion.agi/save_to_downloads');

  /// Returns true if the attachment has a local file or a downloadable URL.
  bool canSave(Attachment attachment) {
    final path = attachment.filePath;
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      return true;
    }
    final url = attachment.url;
    return url != null && url.isNotEmpty;
  }

  Future<bool> saveToDevice(Attachment attachment) async {
    if (!canSave(attachment)) {
      await HelperFunctions.showAppToast(
        message: 'This attachment can\'t be saved here.',
      );
      return false;
    }
    try {
      switch (attachment.type) {
        case InputType.photo:
          await _savePhotoToLocal(attachment);
          await HelperFunctions.showAppToast(
            message: 'Saved to Photos',
          );
          return true;
        case InputType.file:
        case InputType.voice:
          await _saveFileToUserStorage(attachment);
          await HelperFunctions.showAppToast(
            message: 'Saved to your device',
          );
          return true;
        case InputType.link:
          await _saveLink(attachment);
          return true;
        case InputType.text:
          await HelperFunctions.showAppToast(
            message: 'This attachment can\'t be saved here.',
          );
          return false;
      }
    } on PlatformException catch (e, st) {
      debugPrint('AttachmentSaveService PlatformException: $e\n$st');
      await HelperFunctions.showAppToast(
        message: 'Couldn\'t save. Try again.',
      );
      return false;
    } catch (e, st) {
      debugPrint('AttachmentSaveService: $e\n$st');
      await HelperFunctions.showAppToast(
        message: 'Couldn\'t save. Try again.',
      );
      return false;
    }
  }

  /// Saves photo to local app Documents/Photos directory instead of system gallery.
  Future<void> _savePhotoToLocal(Attachment attachment) async {
    final path = attachment.filePath;
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, 'SavedPhotos'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final ext = p.extension(path).toLowerCase();
      final name = 'photo_${DateTime.now().millisecondsSinceEpoch}$ext';
      await File(path).copy(p.join(dir.path, name));
      return;
    }
    final url = attachment.url;
    if (url != null && url.isNotEmpty) {
      final bytes = await _downloadBytes(url);
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, 'SavedPhotos'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final name = 'image_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(p.join(dir.path, name)).writeAsBytes(bytes);
      return;
    }
    throw Exception('No image source');
  }

  Future<File> _materializeFile(Attachment attachment) async {
    final path = attachment.filePath;
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      final temp = await getTemporaryDirectory();
      final name = _uniqueName(temp.path, p.basename(path));
      return File(path).copy(p.join(temp.path, name));
    }
    final url = attachment.url;
    if (url != null && url.isNotEmpty) {
      final bytes = await _downloadBytes(url);
      final temp = await getTemporaryDirectory();
      final name = _fileNameFromUrl(url) ??
          'file_${DateTime.now().millisecondsSinceEpoch}';
      final safe = _uniqueName(temp.path, _sanitizeFileName(name));
      final f = File(p.join(temp.path, safe));
      await f.writeAsBytes(bytes);
      return f;
    }
    throw Exception('No file source');
  }

  /// Picks a display name unlikely to collide in Downloads / Documents.
  String _exportDisplayName(String materializedPath) {
    final base = p.basename(materializedPath);
    final stem = p.basenameWithoutExtension(base);
    final ext = p.extension(base);
    return '${stem}_${DateTime.now().millisecondsSinceEpoch}$ext';
  }

  Future<void> _saveFileToUserStorage(Attachment attachment) async {
    final file = await _materializeFile(attachment);
    final displayName = _exportDisplayName(file.path);
    final mime = _mimeForPath(file.path);
    if (Platform.isAndroid) {
      await _androidSaveChannel.invokeMethod<void>('saveFile', <String, String>{
        'path': file.path,
        'displayName': displayName,
        'mimeType': mime,
      });
      return;
    }
    if (Platform.isIOS) {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, 'Downloads'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final name = _uniqueName(dir.path, displayName);
      await file.copy(p.join(dir.path, name));
      return;
    }
    final baseDir = await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final name = _uniqueName(baseDir.path, displayName);
    await file.copy(p.join(baseDir.path, name));
  }

  Future<void> _saveLink(Attachment attachment) async {
    final url = attachment.url;
    if (url == null || url.isEmpty) {
      throw Exception('No URL');
    }
    final lower = url.toLowerCase();
    final looksImage = lower.contains('.jpg') ||
        lower.contains('.jpeg') ||
        lower.contains('.png') ||
        lower.contains('.webp') ||
        lower.contains('.gif') ||
        lower.contains('.heic');
    if (looksImage || _pathLooksLikeImage(url)) {
      await _savePhotoToLocal(attachment);
      await HelperFunctions.showAppToast(
        message: 'Saved to Photos',
      );
      return;
    }
    await _saveFileToUserStorage(attachment);
    await HelperFunctions.showAppToast(
      message: 'Saved to your device',
    );
  }

  bool _pathLooksLikeImage(String url) {
    try {
      final path = Uri.parse(url).path.toLowerCase();
      return path.endsWith('.jpg') ||
          path.endsWith('.jpeg') ||
          path.endsWith('.png') ||
          path.endsWith('.webp') ||
          path.endsWith('.gif') ||
          path.endsWith('.heic');
    } catch (_) {
      return false;
    }
  }

  Future<Uint8List> _downloadBytes(String url) async {
    final uri = Uri.parse(url);
    final response = await http.get(uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}');
    }
    return response.bodyBytes;
  }

  String? _fileNameFromUrl(String url) {
    try {
      final path = Uri.parse(url).path;
      if (path.isEmpty) return null;
      final base = p.basename(path);
      if (base.isEmpty) return null;
      return _sanitizeFileName(base);
    } catch (_) {
      return null;
    }
  }

  String _sanitizeFileName(String name) {
    return name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
  }

  String _mimeForPath(String path) {
    switch (p.extension(path).toLowerCase()) {
      case '.pdf':
        return 'application/pdf';
      case '.png':
        return 'image/png';
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.webp':
        return 'image/webp';
      case '.gif':
        return 'image/gif';
      case '.mp3':
        return 'audio/mpeg';
      case '.m4a':
        return 'audio/mp4';
      case '.wav':
        return 'audio/wav';
      case '.txt':
        return 'text/plain';
      default:
        return 'application/octet-stream';
    }
  }

  String _uniqueName(String dirPath, String desiredName) {
    var name = desiredName;
    var dest = File(p.join(dirPath, name));
    var i = 1;
    while (dest.existsSync()) {
      final stem = p.basenameWithoutExtension(desiredName);
      final ext = p.extension(desiredName);
      name = '${stem}_$i$ext';
      dest = File(p.join(dirPath, name));
      i++;
    }
    return name;
  }
}
