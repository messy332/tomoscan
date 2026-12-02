import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import '../models/scan_result.dart';
import '../services/scan_service.dart';
import 'feature_extractor.dart';
import 'random_forest.dart';

/// Thrown when the scanned image does not look like a tomato.
class NotATomatoException implements Exception {
  const NotATomatoException();
}

class _AnalysisPass {
  const _AnalysisPass({
    required this.name,
    required this.features,
    required this.scores,
    required this.latencyMs,
  });

  final String name;
  final List<double> features;
  final List<double> scores;
  final double latencyMs;
}

class ClassifierService {
  ClassifierService._();
  static final ClassifierService instance = ClassifierService._();

  /// Confidence threshold for the TFLite (EfficientNetB0) model.
  /// Results below this show the low-confidence warning in the UI.
  static const confidenceThreshold = 0.8;

  static const _labels = ['unripe', 'ripe', 'overripe'];
  static const _dimLightThreshold = 0.30;
  static const _dimLightGamma = 0.70;
  static const _cropRetryConfidence = 0.75;

  Interpreter? _interpreter;
  IsolateInterpreter? _isolateInterpreter;
  Future<IsolateInterpreter>? _interpreterLoading;

  /// Load the bundled TFLite model once and reuse its inference isolate.
  Future<IsolateInterpreter> _getInterpreter() async {
    final loaded = _isolateInterpreter;
    if (loaded != null) return loaded;
    final pending = _interpreterLoading;
    if (pending != null) return pending;

    final loading = _loadInterpreter();
    _interpreterLoading = loading;
    try {
      return await loading;
    } finally {
      if (identical(_interpreterLoading, loading)) {
        _interpreterLoading = null;
      }
    }
  }

  Future<IsolateInterpreter> _loadInterpreter() async {
    final interpreter = await Interpreter.fromAsset(
      'assets/tomato_classifier.tflite',
      options: InterpreterOptions()..threads = 2,
    );
    try {
      final isolateInterpreter = await IsolateInterpreter.create(
        address: interpreter.address,
        debugName: 'TomatoClassifier',
      );
      _interpreter = interpreter;
      _isolateInterpreter = isolateInterpreter;
      return isolateInterpreter;
    } catch (_) {
      interpreter.close();
      rethrow;
    }
  }

  Future<void> warmUp() async {
    await _getInterpreter();
  }

  Future<ScanResult> classify(File imageFile) async {
    final fileCopy = await _storeImageForHistory(imageFile);
    final sourceStat = await fileCopy.stat();
    final modifiedAt = await fileCopy.lastModified();
    debugPrint(
      '[Classifier] local analysis path=${fileCopy.path} '
      'bytes=${sourceStat.size} modifiedAt=${modifiedAt.toIso8601String()}',
    );

    final passes = <_AnalysisPass>[];
    final fullFeatures = await extractFeatures(fileCopy);
    final fullResult = await _runTfliteInference(fileCopy);
    final fullPass = _AnalysisPass(
      name: 'full',
      features: fullFeatures,
      scores: fullResult.$1,
      latencyMs: fullResult.$2,
    );
    passes.add(fullPass);
    _logPass(fullPass);

    final dimLight = fullFeatures[10] < _dimLightThreshold;
    if (dimLight) {
      final gammaFeatures = await extractFeatures(
        fileCopy,
        exposureGamma: _dimLightGamma,
      );
      final gammaResult = await _runTfliteInference(
        fileCopy,
        exposureGamma: _dimLightGamma,
      );
      final gammaPass = _AnalysisPass(
        name: 'dim-light',
        features: gammaFeatures,
        scores: gammaResult.$1,
        latencyMs: gammaResult.$2,
      );
      passes.add(gammaPass);
      _logPass(gammaPass);
    }

    final candidatesBeforeCrop = passes
        .where((pass) => _isTomato(pass.features))
        .toList();
    final bestConfidenceBeforeCrop = candidatesBeforeCrop.isEmpty
        ? 0.0
        : candidatesBeforeCrop
              .map((pass) => _topScore(pass.scores))
              .reduce((a, b) => a > b ? a : b);
    if (bestConfidenceBeforeCrop < _cropRetryConfidence) {
      final retryFeatures = await extractFeatures(
        fileCopy,
        centerCrop: true,
        exposureGamma: dimLight ? _dimLightGamma : 1.0,
      );
      final cropResult = await _runTfliteInference(
        fileCopy,
        centerCrop: true,
        exposureGamma: dimLight ? _dimLightGamma : 1.0,
      );
      final cropPass = _AnalysisPass(
        name: 'center-crop',
        features: retryFeatures,
        scores: cropResult.$1,
        latencyMs: cropResult.$2,
      );
      passes.add(cropPass);
      _logPass(cropPass);
    }

    final tomatoPasses = passes.where((pass) => _isTomato(pass.features));
    if (tomatoPasses.isEmpty) throw const NotATomatoException();
    final rankedPasses = tomatoPasses.toList()
      ..sort((a, b) {
        final aScore = _topScore(a.scores) + (a.name == 'full' ? 0.02 : 0.0);
        final bScore = _topScore(b.scores) + (b.name == 'full' ? 0.02 : 0.0);
        return bScore.compareTo(aScore);
      });
    final selectedPass = rankedPasses.first;
    final features = selectedPass.features;
    final tfliteScores = selectedPass.scores;
    final tfliteBest = _argmax(tfliteScores);
    debugPrint(
      '[Classifier] selected=${selectedPass.name} '
      'prediction=${_labels[tfliteBest]} '
      'confidence=${tfliteScores[tfliteBest]}',
    );

    // The maturity classifier has no "not a tomato" class. Color checks
    // reject clearly unrelated images; model disagreement lowers confidence
    // rather than discarding a plausible low-light tomato result.
    final rfScores = TomatoEnsemble.predict(features);
    final dtScores = TomatoEnsemble.predictDT(features);
    final rfBest = _argmax(rfScores);
    final dtBest = _argmax(dtScores);
    final rfAgreesTflite = rfBest == tfliteBest;
    final dtAgreesTflite = dtBest == tfliteBest;

    // ── 1. TFLite result ───────────────────────────────────────────────────
    final tfliteProbs = ProbabilityMap.fromScores(tfliteScores);
    final tfliteResult = ModelResult(
      prediction: _labels[tfliteBest],
      confidence: tfliteScores[tfliteBest],
      probabilities: tfliteProbs,
      latencyMs: selectedPass.latencyMs,
    );

    // ── 2. Random Forest ───────────────────────────────────────────────────
    final t1 = DateTime.now();
    final rfProbs = ProbabilityMap.fromScores(rfScores);
    final rfLatency = DateTime.now().difference(t1).inMicroseconds / 1000.0;
    final rfResult = ModelResult(
      prediction: _labels[rfBest],
      confidence: rfScores[rfBest],
      probabilities: rfProbs,
      latencyMs: rfLatency,
    );

    // ── 3. Decision Tree ───────────────────────────────────────────────────
    final t2 = DateTime.now();
    final dtProbs = ProbabilityMap.fromScores(dtScores);
    final dtLatency = DateTime.now().difference(t2).inMicroseconds / 1000.0;
    final dtResult = ModelResult(
      prediction: _labels[dtBest],
      confidence: dtScores[dtBest],
      probabilities: dtProbs,
      latencyMs: dtLatency,
    );

    // ── 4. Ensemble confidence adjustment ────────────────────────────────
    // TFLite is always the final prediction.
    // Only cap displayed confidence when TFLite is already uncertain AND
    // neither colour model agrees — signals a genuinely ambiguous image.
    final bool capConfidence =
        tfliteResult.confidence < 0.65 || (!rfAgreesTflite && !dtAgreesTflite);

    final effectiveTfliteResult = capConfidence
        ? ModelResult(
            prediction: tfliteResult.prediction,
            confidence: min(tfliteResult.confidence, 0.59),
            probabilities: tfliteResult.probabilities,
            latencyMs: tfliteResult.latencyMs,
          )
        : tfliteResult;

    final scanResult = ScanResult(
      tflite: effectiveTfliteResult,
      rf: rfResult,
      dt: dtResult,
      createdAt: DateTime.now(),
      isOffline: true,
      imagePath: fileCopy.path,
    );

    try {
      return await ScanService.instance.saveClassification(scanResult);
    } catch (_) {
      return scanResult;
    }
  }

  Future<(List<double>, double)> _runTfliteInference(
    File imageFile, {
    bool centerCrop = false,
    double exposureGamma = 1.0,
  }) async {
    final interpreter = await _getInterpreter();
    final input = await prepareTfliteInput(
      imageFile,
      centerCrop: centerCrop,
      exposureGamma: exposureGamma,
    );
    final output = List.generate(1, (_) => List<double>.filled(3, 0.0));
    final stopwatch = Stopwatch()..start();
    await interpreter.run(input, output);
    stopwatch.stop();
    if (output.single.any((score) => !score.isFinite)) {
      throw StateError('The on-device model returned invalid scores');
    }
    return (output.single, stopwatch.elapsedMicroseconds / 1000.0);
  }

  double _topScore(List<double> scores) => scores.reduce(max);

  void _logPass(_AnalysisPass pass) {
    final best = _argmax(pass.scores);
    debugPrint(
      '[Classifier] pass=${pass.name} rawScores=${pass.scores} '
      'best=${_labels[best]} confidence=${pass.scores[best]}',
    );
  }

  Future<File> _storeImageForHistory(File sourceFile) async {
    if (!await sourceFile.exists()) {
      throw FileSystemException(
        'The selected photo no longer exists',
        sourceFile.path,
      );
    }
    if (await sourceFile.length() == 0) {
      throw FileSystemException('The selected photo is empty', sourceFile.path);
    }
    final appDir = await getApplicationDocumentsDirectory();
    final directory = Directory('${appDir.path}/scans');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final fileName =
        '${DateTime.now().microsecondsSinceEpoch}_'
        '${sourceFile.uri.pathSegments.isNotEmpty ? sourceFile.uri.pathSegments.last : 'tomato_scan.jpg'}';
    final target = File('${directory.path}/$fileName');
    await sourceFile.copy(target.path);
    if (await target.length() == 0) {
      throw FileSystemException(
        'Could not save the selected photo',
        target.path,
      );
    }
    return target;
  }

  int _argmax(List<double> scores) {
    int best = 0;
    for (int i = 1; i < scores.length; i++) {
      if (scores[i] > scores[best]) best = i;
    }
    return best;
  }

  /// Returns false when the image is clearly not a tomato.
  ///
  /// Uses colour/brightness signals AND the hue histogram to catch
  /// obvious non-tomatoes before the TFLite model runs.
  ///
  /// Features layout (from feature_extractor.dart):
  ///   [0]  R mean      [1]  R std
  ///   [2]  G mean      [3]  G std
  ///   [4]  B mean      [5]  B std
  ///   [6]  H mean      [7]  H std
  ///   [8]  S mean      [9]  S std
  ///   [10] V mean      [11] V std
  ///   [12..27] 16-bin hue histogram (each bin = hue range of 1/16 = 0.0625)
  ///
  /// Hue bin mapping (bin index → hue range → colour):
  ///   0        0.00–0.06  red/orange-red     ← ripe/overripe tomato
  ///   1        0.06–0.13  orange
  ///   2        0.13–0.19  yellow-orange
  ///   3        0.19–0.25  yellow-green       ← unripe tomato starts
  ///   4        0.25–0.31  green-yellow
  ///   5        0.31–0.38  green              ← unripe tomato ends
  ///   6        0.38–0.44  green (saturated)
  ///   7        0.44–0.50  cyan-green
  ///   8        0.50–0.56  cyan               ← NOT tomato
  ///   9        0.56–0.63  cyan-blue          ← NOT tomato
  ///   10       0.63–0.69  blue               ← NOT tomato  (navy bag here)
  ///   11       0.69–0.75  blue-indigo        ← NOT tomato
  ///   12       0.75–0.81  indigo-violet      ← NOT tomato
  ///   13       0.81–0.88  violet-magenta
  ///   14       0.88–0.94  magenta-red        ← NOT tomato
  ///   15       0.94–1.00  red (wraps)        ← ripe/overripe tomato
  bool _isTomato(List<double> f) {
    final hMean = f[6];
    final sMean = f[8];
    final vMean = f[10];

    // ── Rule 1: brightness guard ──────────────────────────────────────────
    if (vMean < 0.05) return false;
    if (vMean > 0.98 && sMean < 0.05) return false;

    // ── Rule 2: saturation guard ──────────────────────────────────────────
    if (sMean < 0.05) return false;

    // ── Rule 3: hue histogram — reject images dominated by non-tomato hues ─
    // Sum the histogram mass in bins 7–12 (cyan → violet, hue 0.44–0.81).
    // These hues NEVER appear in tomatoes. If more than 35% of the
    // saturated pixels sit in this zone, the image is not a tomato.
    // Using the histogram instead of mean hue catches objects like the navy
    // bag whose mean hue was pulled toward green by the yellow background.
    final nonTomatoBinMass =
        f[12 + 7] +
        f[12 + 8] +
        f[12 + 9] +
        f[12 + 10] +
        f[12 + 11] +
        f[12 + 12];
    if (nonTomatoBinMass > 0.35 && sMean > 0.15) return false;

    // ── Rule 4: reject images dominated by blue/cyan (mean hue gate) ─────
    if (hMean > 0.44 && hMean < 0.75 && sMean > 0.12) return false;

    // ── Rule 5: reject skin tone ──────────────────────────────────────────
    // Hue 0.0–0.10, low-mid saturation, mid-high brightness.
    if (hMean < 0.10 &&
        sMean < 0.40 &&
        sMean > 0.08 &&
        vMean > 0.40 &&
        vMean < 0.92) {
      return false;
    }

    // ── Rule 6: reject pure yellow objects (banana, lemon) ───────────────
    if (hMean > 0.13 && hMean < 0.20 && sMean > 0.45 && vMean > 0.55) {
      return false;
    }

    return true;
  }

  Future<void> dispose() async {
    final isolateInterpreter = _isolateInterpreter;
    _isolateInterpreter = null;
    if (isolateInterpreter != null) await isolateInterpreter.close();
    _interpreter?.close();
    _interpreter = null;
  }
}
