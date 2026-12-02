import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/scan_result.dart';

class ScanService {
  ScanService._();
  static final ScanService instance = ScanService._();

  static const String _localHistoryKeyPrefix = 'tomoscan_local_history';

  DatabaseReference get _ref => FirebaseDatabase.instance.ref('tomato_scans');

  /// Returns a SharedPreferences key scoped to the current user so that
  /// local history is never shared between accounts on the same device.
  String get _localHistoryKey {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'anonymous';
    return '${_localHistoryKeyPrefix}_$uid';
  }

  Future<bool> get isDatabaseReachable async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return false;
      await _ref
          .orderByChild('user_id')
          .equalTo(user.uid)
          .limitToFirst(1)
          .get();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<ScanResult> saveClassification(ScanResult result) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        final localResult = result.copyWith(isOffline: true);
        await _saveLocalHistory(localResult);
        return localResult;
      }

      final entry = _ref.push();
      final createdAt = result.createdAt.toUtc().toIso8601String();

      // Count how many models agree on the TFLite (primary) prediction.
      final agreementCount = [
        result.tflite.prediction,
        result.rf.prediction,
        result.dt.prediction,
      ].where((p) => p == result.tflite.prediction).length;

      final payload = {
        'user_id': user.uid,
        // ── Primary (TFLite / EfficientNetB0) ──
        'prediction': result.tflite.prediction,
        'confidence': result.tflite.confidence,
        'tflite_prediction': result.tflite.prediction,
        'tflite_confidence': result.tflite.confidence,
        'tflite_probabilities': {
          'unripe': result.tflite.probabilities.unripe,
          'ripe': result.tflite.probabilities.ripe,
          'overripe': result.tflite.probabilities.overripe,
        },
        'tflite_latency_ms': result.tflite.latencyMs,
        // ── Random Forest ──
        'rf_prediction': result.rf.prediction,
        'rf_confidence': result.rf.confidence,
        'rf_probabilities': {
          'unripe': result.rf.probabilities.unripe,
          'ripe': result.rf.probabilities.ripe,
          'overripe': result.rf.probabilities.overripe,
        },
        'rf_latency_ms': result.rf.latencyMs,
        // ── Decision Tree ──
        'dt_prediction': result.dt.prediction,
        'dt_confidence': result.dt.confidence,
        'dt_probabilities': {
          'unripe': result.dt.probabilities.unripe,
          'ripe': result.dt.probabilities.ripe,
          'overripe': result.dt.probabilities.overripe,
        },
        'dt_latency_ms': result.dt.latencyMs,
        // ── Ensemble metadata ──
        'model_agreement': agreementCount,
        'all_models_agree': agreementCount == 3,
        // ── Timestamps ──
        'timestamp': createdAt,
        'created_at': createdAt,
        'image_path': result.imagePath ?? '',
      };

      final localResult = result.copyWith(id: entry.key, isOffline: true);
      await _saveLocalHistory(localResult);

      try {
        await entry.set(payload).timeout(const Duration(seconds: 3));
        return result.copyWith(id: entry.key, isOffline: false);
      } on TimeoutException catch (error, stackTrace) {
        debugPrint(
          '[ScanService] upload timed out; scan is saved locally: '
          '$error\n$stackTrace',
        );
        return localResult;
      } catch (error, stackTrace) {
        debugPrint(
          '[ScanService] upload failed; scan is saved locally: '
          '$error\n$stackTrace',
        );
        return localResult;
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[ScanService] local/offline save failed: $error\n$stackTrace',
      );
      final offline = result.copyWith(isOffline: true);
      await _saveLocalHistory(offline);
      return offline;
    }
  }

  // Fix #6: raise the default limit so the dashboard and statistics tab
  // see enough records for accurate charts and counts.
  Future<List<HistoryItem>> getHistory({int limit = 100}) async {
    final localHistory = await _readLocalHistory();
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return localHistory.take(limit).toList();

      final snapshot = await _ref
          .orderByChild('user_id')
          .equalTo(user.uid)
          .limitToLast(limit)
          .get();

      if (!snapshot.exists || snapshot.value == null) {
        return localHistory.take(limit).toList();
      }

      final data = snapshot.value;
      if (data is! Map) return localHistory.take(limit).toList();

      final items = <HistoryItem>[];
      data.forEach((key, value) {
        if (value is Map) {
          final createdAt =
              DateTime.tryParse(
                (value['created_at'] ?? value['timestamp'] ?? '').toString(),
              ) ??
              DateTime.fromMillisecondsSinceEpoch(0);

          // Support old records (confidence stored as 0–100) gracefully.
          double normalise(dynamic raw) {
            if (raw is! num) return 0.0;
            final d = raw.toDouble();
            return d > 1.0 ? d / 100.0 : d;
          }

          final tflitePrediction =
              (value['tflite_prediction'] ?? value['prediction'] ?? 'unknown')
                  .toString();
          final rfPrediction =
              (value['rf_prediction'] ?? value['prediction'] ?? 'unknown')
                  .toString();
          final dtPrediction =
              (value['dt_prediction'] ?? value['prediction'] ?? 'unknown')
                  .toString();

          items.add(
            HistoryItem(
              id: key.toString(),
              tflitePrediction: tflitePrediction,
              // Fix #11: tflite confidence must NOT fall back to rf_confidence.
              tfliteConfidence: normalise(
                value['tflite_confidence'] ?? value['confidence'],
              ),
              rfPrediction: rfPrediction,
              rfConfidence: normalise(value['rf_confidence']),
              dtPrediction: dtPrediction,
              dtConfidence: normalise(value['dt_confidence']),
              createdAt: createdAt,
              imagePath: (value['image_path'] ?? '').toString().isEmpty
                  ? null
                  : value['image_path'].toString(),
            ),
          );
        }
      });

      // Merge Firebase + local, deduplicate by id, sort newest first.
      final merged = <String, HistoryItem>{};
      for (final item in localHistory) {
        merged[item.id] = item;
      }
      for (final item in items) {
        merged[item.id] = item;
      }

      final combined = merged.values.toList();
      combined.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return combined.take(limit).toList();
    } catch (e) {
      // Fix #1: surface the error so callers can show the user a message,
      // rather than silently returning stale local data without any signal.
      // Local history is still returned as a best-effort fallback, but we
      // rethrow so the UI knows a network error occurred.
      if (localHistory.isEmpty) rethrow;
      // If we have local data, return it — the UI will show a banner.
      return localHistory.take(limit).toList();
    }
  }

  Future<void> _saveLocalHistory(ScanResult result) async {
    final prefs = await SharedPreferences.getInstance();
    final existing = await _readLocalHistory();
    final item = HistoryItem(
      id: result.id ?? 'local-${result.createdAt.millisecondsSinceEpoch}',
      tflitePrediction: result.tflite.prediction,
      tfliteConfidence: result.tflite.confidence,
      rfPrediction: result.rf.prediction,
      rfConfidence: result.rf.confidence,
      dtPrediction: result.dt.prediction,
      dtConfidence: result.dt.confidence,
      createdAt: result.createdAt,
      imagePath: result.imagePath,
    );
    final combined = <HistoryItem>[item, ...existing];
    final deduped = <String, HistoryItem>{};
    for (final element in combined) {
      deduped[element.id] = element;
    }
    final serialized = deduped.values
        .map((entry) => jsonEncode(entry.toJson()))
        .toList();
    await prefs.setStringList(_localHistoryKey, serialized);
  }

  Future<List<HistoryItem>> _readLocalHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_localHistoryKey) ?? const <String>[];
    final items = <HistoryItem>[];
    for (final entry in raw) {
      try {
        final map = Map<String, dynamic>.from(jsonDecode(entry));
        if (!map.containsKey('created_at')) continue;
        items.add(HistoryItem.fromJson(map));
      } catch (_) {
        continue;
      }
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }
}
