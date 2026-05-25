import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

class PdfTextService {
  PdfTextService._();
  static final PdfTextService instance = PdfTextService._();

  /// Extracts plain text from a PDF, truncated to [maxCharacters] so we don't
  /// blow past the LLM context window. Returns an empty string if extraction
  /// fails for any reason — callers should handle the empty-string case.
  Future<String> extractText(String filePath, {int maxCharacters = 4000}) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      final document = PdfDocument(inputBytes: bytes);
      final extractor = PdfTextExtractor(document);
      final raw = extractor.extractText();
      document.dispose();

      final cleaned = raw.trim();
      if (cleaned.length <= maxCharacters) return cleaned;
      return '${cleaned.substring(0, maxCharacters)}…';
    } catch (e, st) {
      debugPrint('PdfTextService.extractText: failed — $e\n$st');
      return '';
    }
  }
}
