import 'dart:io';
import 'dart:math' as dart_math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:onnxruntime_v2/onnxruntime_v2.dart';
import 'package:dart_bert_tokenizer/dart_bert_tokenizer.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class EmbeddingService {
  late OrtSession _session;
  late WordPieceTokenizer _tokenizer;
  static const int _maxLength = 128;

  String? embedderDirectory;
  Future<void> initialize() async {
    await _initTokenizer();
    await _initModel();
  }

  Future<void> _initTokenizer() async {
    embedderDirectory ??= await ensureEmbedderAssets();
    final vocabFile = File('$embedderDirectory/vocab.txt');

    _tokenizer = await WordPieceTokenizer.fromVocabFile(vocabFile.path)
      ..enableTruncation(maxLength: _maxLength)
      ..enablePadding(length: _maxLength);
  }

  Future<void> _initModel() async {
    embedderDirectory ??= await ensureEmbedderAssets();

    final modelFile = File('$embedderDirectory/model.onnx');
    final dataFile = File('$embedderDirectory/model.onnx_data');
    print("This is the datafile: $dataFile");
    print("This is the modelFile: $modelFile");

    OrtEnv.instance.init();
    final opts = OrtSessionOptions()
      ..setInterOpNumThreads(2)
      ..setIntraOpNumThreads(2)
      ..setSessionGraphOptimizationLevel(GraphOptimizationLevel.ortEnableAll);

    _session = OrtSession.fromFile(modelFile, opts);
  }

  // Future<List<double>> embed(String text) async {
  //   final encoding = _tokenizer.encode(text);

  //   // dart_bert_tokenizer returns Int32List; ONNX needs Int64List
  //   final inputIds = Int64List.fromList(encoding.ids);
  //   final attentionMask = Int64List.fromList(encoding.attentionMask);
  //   final tokenTypeIds =
  //       Int64List.fromList(List.filled(encoding.ids.length, 0));

  //   final shape = [1, _maxLength];
  //   final inputs = {
  //     'input_ids': OrtValueTensor.createTensorWithDataList(inputIds, shape),
  //     'attention_mask':
  //         OrtValueTensor.createTensorWithDataList(attentionMask, shape),
  //     'token_type_ids':
  //         OrtValueTensor.createTensorWithDataList(tokenTypeIds, shape),
  //   };

  //   final outputs = await _session.runAsync(OrtRunOptions(), inputs);

  //   // Shape: [1, seqLen, 384]
  //   final hiddenState = outputs![0]!.value as List<List<List<double>>>;
  //   return _meanPoolAndNormalize(hiddenState[0], encoding.attentionMask);
  // }

  Future<List<double>> embed(String text) async {
    final encoding = _tokenizer.encode(text);

    // Pad or truncate to exactly _maxLength
    final ids = _padOrTruncate(List<int>.from(encoding.ids), 0);
    final mask = _padOrTruncate(List<int>.from(encoding.attentionMask), 0);
    final tokenTypes = _padOrTruncate(List.filled(encoding.ids.length, 0), 0);

    final inputIds = Int64List.fromList(ids);
    final attentionMask = Int64List.fromList(mask);
    final tokenTypeIds = Int64List.fromList(tokenTypes);

    final shape = [1, _maxLength]; // now guaranteed to match data length

    final inputs = {
      'input_ids': OrtValueTensor.createTensorWithDataList(inputIds, shape),
      'attention_mask':
          OrtValueTensor.createTensorWithDataList(attentionMask, shape),
      'token_type_ids':
          OrtValueTensor.createTensorWithDataList(tokenTypeIds, shape),
    };

    final runOptions = OrtRunOptions();
    final outputs = await _session.runAsync(runOptions, inputs);

    // Release inputs to avoid memory leaks
    for (final tensor in inputs.values) {
      tensor.release();
    }
    runOptions.release();

    final hiddenState = outputs![0]!.value as List<List<List<double>>>;
    return _meanPoolAndNormalize(hiddenState[0], mask);
  }

  List<int> _padOrTruncate(List<int> input, int padValue) {
    if (input.length >= _maxLength) {
      return input.sublist(0, _maxLength);
    }
    return [
      ...input,
      ...List.filled(_maxLength - input.length, padValue),
    ];
  }

  List<double> _meanPoolAndNormalize(
    List<List<double>> tokenEmbeds,
    List<int> mask,
  ) {
    final dim = tokenEmbeds[0].length;
    final pooled = List<double>.filled(dim, 0.0);
    int count = 0;

    for (int i = 0; i < tokenEmbeds.length; i++) {
      if (mask[i] == 1) {
        for (int j = 0; j < dim; j++) {
          pooled[j] += tokenEmbeds[i][j];
        }
        count++;
      }
    }

    final averaged = pooled.map((v) => v / count).toList();

    // L2 normalize so dot product == cosine similarity
    double norm = averaged.fold(0.0, (s, v) => s + v * v);
    norm = dart_math.sqrt(norm == 0 ? 1.0 : norm);
    return averaged.map((v) => v / norm).toList();
  }

  double cosineSimilarity(List<double> a, List<double> b) {
    double dot = 0;
    for (int i = 0; i < a.length; i++) dot += a[i] * b[i];
    return dot;
  }

  void dispose() {
    _session.release();
    OrtEnv.instance.release();
  }

  Future<String> ensureEmbedderAssets({bool forceRefresh = false}) async {
    const assetFiles = [
      'model.onnx',
      'model.onnx_data',
      'vocab.txt',
    ];

    final docsDir = await getApplicationDocumentsDirectory();
    final embedderDir = Directory(p.join(docsDir.path, 'embedder'));

    if (forceRefresh && embedderDir.existsSync()) {
      debugPrint('ensureEmbedderAssets: forceRefresh — deleting old files');
      await embedderDir.delete(recursive: true);
    }

    if (!embedderDir.existsSync()) {
      await embedderDir.create(recursive: true);
    }

    for (final fileName in assetFiles) {
      final destFile = File(p.join(embedderDir.path, fileName));

      if (destFile.existsSync()) {
        debugPrint('ensureEmbedderAssets: already exists — $fileName');
        continue;
      }

      debugPrint('ensureEmbedderAssets: copying $fileName …');
      final bytes = await rootBundle.load('assets/embedder/$fileName');
      await destFile.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      debugPrint('ensureEmbedderAssets: done → ${destFile.path}');
    }

    return embedderDir.path;
  }
}
