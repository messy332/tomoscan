class ProbabilityMap {
  final double unripe;
  final double ripe;
  final double overripe;

  const ProbabilityMap({
    required this.unripe,
    required this.ripe,
    required this.overripe,
  });

  factory ProbabilityMap.fromJson(Map<String, dynamic> j) => ProbabilityMap(
    // Fix #10: guard against missing keys instead of throwing on null cast.
    unripe: (j['unripe'] as num?)?.toDouble() ?? 0.0,
    ripe: (j['ripe'] as num?)?.toDouble() ?? 0.0,
    overripe: (j['overripe'] as num?)?.toDouble() ?? 0.0,
  );

  /// Build from raw score list [unripe, ripe, overripe]
  factory ProbabilityMap.fromScores(List<double> scores) {
    final total = scores.reduce((a, b) => a + b);
    return ProbabilityMap(
      unripe: total > 0 ? scores[0] / total : 0,
      ripe: total > 0 ? scores[1] / total : 0,
      overripe: total > 0 ? scores[2] / total : 0,
    );
  }
}

class ModelResult {
  final String prediction;
  final double confidence;
  final ProbabilityMap probabilities;
  final double latencyMs;

  const ModelResult({
    required this.prediction,
    required this.confidence,
    required this.probabilities,
    required this.latencyMs,
  });

  factory ModelResult.fromJson(Map<String, dynamic> j) => ModelResult(
    // Fix #10: guard against missing keys.
    prediction: (j['prediction'] as String?) ?? 'unknown',
    confidence: (j['confidence'] as num?)?.toDouble() ?? 0.0,
    probabilities: ProbabilityMap.fromJson(
      (j['probabilities'] as Map?)?.cast<String, dynamic>() ?? {},
    ),
    latencyMs: (j['latency_ms'] as num?)?.toDouble() ?? 0.0,
  );
}

class ScanResult {
  final String? id;

  /// EfficientNetB0 (deep learning) — primary model, drives the UI.
  final ModelResult tflite;

  /// Random Forest (color features, all trees averaged).
  final ModelResult rf;

  /// Decision Tree (color features, first tree only).
  final ModelResult dt;

  final DateTime createdAt;
  final bool isOffline;
  final String? imagePath;

  const ScanResult({
    this.id,
    required this.tflite,
    required this.rf,
    required this.dt,
    required this.createdAt,
    this.isOffline = false,
    this.imagePath,
  });

  ScanResult copyWith({
    String? id,
    ModelResult? tflite,
    ModelResult? rf,
    ModelResult? dt,
    DateTime? createdAt,
    bool? isOffline,
    String? imagePath,
  }) {
    return ScanResult(
      id: id ?? this.id,
      tflite: tflite ?? this.tflite,
      rf: rf ?? this.rf,
      dt: dt ?? this.dt,
      createdAt: createdAt ?? this.createdAt,
      isOffline: isOffline ?? this.isOffline,
      imagePath: imagePath ?? this.imagePath,
    );
  }

  factory ScanResult.fromJson(Map<String, dynamic> j) => ScanResult(
    id: j['id'] as String?,
    tflite: ModelResult.fromJson(j['tflite'] as Map<String, dynamic>),
    rf: ModelResult.fromJson(j['rf'] as Map<String, dynamic>),
    dt: ModelResult.fromJson(j['dt'] as Map<String, dynamic>),
    createdAt: DateTime.parse(j['created_at'] as String),
    imagePath: j['image_path'] as String?,
  );
}

class HistoryItem {
  final String id;

  /// TFLite (primary) result
  final String tflitePrediction;
  final double tfliteConfidence;

  /// Random Forest result
  final String rfPrediction;
  final double rfConfidence;

  /// Decision Tree result
  final String dtPrediction;
  final double dtConfidence;

  final DateTime createdAt;
  final String? imagePath;

  const HistoryItem({
    required this.id,
    required this.tflitePrediction,
    required this.tfliteConfidence,
    required this.rfPrediction,
    required this.rfConfidence,
    required this.dtPrediction,
    required this.dtConfidence,
    required this.createdAt,
    this.imagePath,
  });

  factory HistoryItem.fromJson(Map<String, dynamic> j) => HistoryItem(
    id: j['id'] as String,
    tflitePrediction:
        (j['tflite_prediction'] ?? j['prediction'] ?? 'unknown').toString(),
    // Fix #11: tfliteConfidence must only fall back to 0.0, never to
    // rf_confidence, to avoid showing RF values in the TFLite column.
    tfliteConfidence:
        ((j['tflite_confidence'] ?? j['confidence'] ?? 0.0) as num)
            .toDouble(),
    rfPrediction:
        (j['rf_prediction'] ?? j['prediction'] ?? 'unknown').toString(),
    rfConfidence:
        ((j['rf_confidence'] ?? 0.0) as num).toDouble(),
    dtPrediction:
        (j['dt_prediction'] ?? j['prediction'] ?? 'unknown').toString(),
    dtConfidence:
        ((j['dt_confidence'] ?? 0.0) as num).toDouble(),
    createdAt: DateTime.parse(j['created_at'] as String),
    imagePath: j['image_path'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'tflite_prediction': tflitePrediction,
    'tflite_confidence': tfliteConfidence,
    'rf_prediction': rfPrediction,
    'rf_confidence': rfConfidence,
    'dt_prediction': dtPrediction,
    'dt_confidence': dtConfidence,
    'created_at': createdAt.toUtc().toIso8601String(),
    'image_path': imagePath,
  };
}
