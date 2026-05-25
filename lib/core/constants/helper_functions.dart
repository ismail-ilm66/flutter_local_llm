import 'dart:io';

import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:flutter_local_llm/core/enums/input_type.dart';
import 'package:flutter_local_llm/core/models/attachment_model.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

// Colour constants previously imported from app_colors.dart.
const Color kcPrimaryColor = Color(0xFFFFD54F);
const Color kcBlack = Color(0xFF000000);

class HelperFunctions {
  static InputType getInputTypeFromFilename(String filename) {
    final extension = filename.split('.').last.toLowerCase();

    // Audio files
    const audioExtensions = {
      'mp3',
      'wav',
      'aac',
      'm4a',
      'ogg',
      'flac',
    };

    // Image files
    const imageExtensions = {
      'png',
      'jpg',
      'jpeg',
      'gif',
      'webp',
      'bmp',
      'heic',
    };

    // Document / generic files
    const documentExtensions = {
      'pdf',
      'doc',
      'docx',
      'xls',
      'xlsx',
      'ppt',
      'pptx',
      'txt',
      'csv',
    };

    if (audioExtensions.contains(extension)) {
      return InputType.voice;
    }

    if (imageExtensions.contains(extension)) {
      return InputType.photo;
    }

    if (documentExtensions.contains(extension)) {
      return InputType.file;
    }

    return InputType.file;
  }

  static Future<void> showAppToast({
    required String message,
    Toast toastLength = Toast.LENGTH_SHORT,
    ToastGravity gravity = ToastGravity.BOTTOM,
    int timeInSecForIosWeb = 1,
    Color? backgroundColor = kcPrimaryColor,
    Color? textColor = kcBlack,
    double fontSize = 16.0,
  }) {
    return Fluttertoast.showToast(
      msg: message,
      toastLength: toastLength,
      gravity: gravity,
      timeInSecForIosWeb: timeInSecForIosWeb,
      backgroundColor: backgroundColor?.withValues(alpha: 0.3),
      textColor: textColor,
      fontSize: fontSize.sp,
    );
  }

  /// Shows a snackbar confirming that a PDF was saved, with an "Open" action
  /// that opens the file in the device's default PDF viewer.
  ///
  /// Pass a [BuildContext] to show the snackbar; if null, the call is a no-op.
  static void showPdfSavedSnackBar(
    String filePath, {
    BuildContext? context,
    String message = 'Saved as PDF',
    String actionLabel = 'Open',
  }) {
    if (context == null) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
        action: SnackBarAction(
          label: actionLabel,
          onPressed: () => OpenFilex.open(filePath),
        ),
      ),
    );
  }

  static Future<String> getBaseDirectory() async {
    if (Platform.isIOS) {
      final dir = await getApplicationDocumentsDirectory();
      return dir.path;
    } else {
      final dir = await getExternalStorageDirectory();
      return dir!.path;
    }
  }

  static List<String> getImagePaths(List<Attachment> attachments) {
    return attachments
        .where((a) => a.type == InputType.photo)
        .map((a) => a.filePath)
        .whereType<String>()
        .toList();
  }

  /// Extracts text from a PDF file. Returns empty string on failure or if not a PDF.
  ///
  /// Uses syncfusion_flutter_pdf (pure-Dart PDF engine) so text extraction
  /// is consistent on both iOS and Android. The previous qnox_pdf_text package
  /// used Apple PDFKit on iOS which silently returned empty strings for many
  /// real-world PDFs (complex encodings, Word exports, multi-column layouts).
  static Future<String> extractTextFromPdf(String path) async {
    try {
      if (!path.toLowerCase().endsWith('.pdf')) return '';
      final bytes = await File(path).readAsBytes();
      final document = PdfDocument(inputBytes: bytes);
      final extractor = PdfTextExtractor(document);

      // extractText() drops word spaces on iOS; reconstruct from word-level
      // data so every word is separated by a space on all platforms.
      final lines = extractor.extractTextLines();
      final buffer = StringBuffer();
      for (final line in lines) {
        final lineText = line.wordCollection.map((w) => w.text).join(' ');
        if (lineText.trim().isNotEmpty) buffer.writeln(lineText);
      }
      document.dispose();

      final text = buffer
          .toString()
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n')
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          .trim();
      debugPrint('Extracted ${text.length} chars from PDF at $path');
      return text;
    } catch (_) {
      return '';
    }
  }

  /// Builds the effective prompt string (user text + extracted PDF text) for input length checks.
  ///
  /// When the user attaches one or more PDF documents, this method extracts
  /// the text and wraps it with clear framing so the LLM understands the user
  /// has attached a document and can distinguish the user's instruction from
  /// the document content.
  static Future<String> buildEffectivePrompt(
    String userText,
    List<Attachment> attachments,
  ) async {
    final pdfAttachments = attachments
        .where((a) =>
            a.type == InputType.file &&
            a.filePath?.toLowerCase().endsWith('.pdf') == true)
        .toList();
    final pdfTexts = <String>[];
    for (final a in pdfAttachments) {
      if (a.filePath != null) {
        final text = await extractTextFromPdf(a.filePath!);
        if (text.isNotEmpty) pdfTexts.add(text);
      }
    }
    if (pdfTexts.isEmpty) return userText;

    // Use natural first-person framing so the LLM treats this as a normal
    // user message with document content, not a meta-instruction about
    // attachments.  The user's actual instruction comes LAST so it sits
    // closest to the generation cursor — important for small-context models.
    final buffer = StringBuffer();

    for (var i = 0; i < pdfTexts.length; i++) {
      final label = pdfTexts.length == 1 ? 'my document' : 'document ${i + 1}';
      buffer.writeln('Here is the content of $label:');
      buffer.writeln('"""');
      buffer.writeln(pdfTexts[i]);
      buffer.writeln('"""');
      buffer.writeln();
    }

    if (userText.isNotEmpty) {
      buffer.writeln(userText);
    } else {
      buffer.writeln(
          'Please read the document above and provide a helpful summary.');
    }

    return buffer.toString().trim();
  }

  Future<String> persistAttachment(File cachedFile) async {
    final appDir = await getApplicationDocumentsDirectory();
    // Create an 'attachments' subdirectory
    final attachmentsDir = Directory('${appDir.path}/attachments');
    if (!await attachmentsDir.exists()) {
      await attachmentsDir.create(recursive: true);
    }

    // Generate a unique file name to prevent overwrites
    final fileName =
        '${DateTime.now().millisecondsSinceEpoch}_${p.basename(cachedFile.path)}';
    final savedPath = p.join(attachmentsDir.path, fileName);

    // Copy the file to the new persistent location
    await cachedFile.copy(savedPath);
    return savedPath;
  }
}
