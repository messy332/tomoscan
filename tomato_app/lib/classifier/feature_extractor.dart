import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Extracts the same 28 features used during Python training:
/// R/G/B mean+std (6), H/S/V mean+std (6), 16-bin Hue histogram (16)
Future<List<double>> extractFeatures(
  File imageFile, {
  bool centerCrop = false,
  double exposureGamma = 1.0,
}) {
  return compute(_extractFeaturesInBackground, (
    imageFile.path,
    centerCrop,
    exposureGamma,
  ));
}

Future<List<List<List<List<double>>>>> prepareTfliteInput(
  File imageFile, {
  bool centerCrop = false,
  double exposureGamma = 1.0,
}) {
  return compute(_prepareTfliteInputInBackground, (
    imageFile.path,
    centerCrop,
    exposureGamma,
  ));
}

List<double> _extractFeaturesInBackground((String, bool, double) request) {
  final (path, centerCrop, exposureGamma) = request;
  final resized = img.copyResize(
    _decodeImage(path, centerCrop: centerCrop),
    width: 100,
    height: 100,
    interpolation: img.Interpolation.cubic,
  );
  final int total = 100 * 100;
  final List<double> r = [], g = [], b = [];
  final List<double> h = [], s = [], v = [];

  for (int y = 0; y < 100; y++) {
    for (int x = 0; x < 100; x++) {
      final pixel = resized.getPixel(x, y);
      final rVal = _adjustExposure(pixel.r, exposureGamma) / 255.0;
      final gVal = _adjustExposure(pixel.g, exposureGamma) / 255.0;
      final bVal = _adjustExposure(pixel.b, exposureGamma) / 255.0;

      r.add(rVal);
      g.add(gVal);
      b.add(bVal);

      final hsv = _rgbToHsv(rVal, gVal, bVal);
      h.add(hsv[0]);
      s.add(hsv[1]);
      v.add(hsv[2]);
    }
  }

  final features = <double>[];

  // RGB mean + std
  for (final ch in [r, g, b]) {
    features.add(_mean(ch));
    features.add(_std(ch));
  }

  // HSV mean + std
  for (final ch in [h, s, v]) {
    features.add(_mean(ch));
    features.add(_std(ch));
  }

  // 16-bin Hue histogram (normalized)
  final hueHist = List<double>.filled(16, 0.0);
  for (final hVal in h) {
    final bin = min((hVal * 16).floor(), 15);
    hueHist[bin]++;
  }
  for (int i = 0; i < 16; i++) {
    hueHist[i] /= total;
  }
  features.addAll(hueHist);

  return features; // 28 values
}

List<List<List<List<double>>>> _prepareTfliteInputInBackground(
  (String, bool, double) request,
) {
  final (path, centerCrop, exposureGamma) = request;
  final resized = img.copyResize(
    _decodeImage(path, centerCrop: centerCrop),
    width: 224,
    height: 224,
    interpolation: img.Interpolation.linear,
  );

  return [
    List.generate(
      224,
      (y) => List.generate(224, (x) {
        final pixel = resized.getPixel(x, y);
        return [
          _adjustExposure(pixel.r, exposureGamma),
          _adjustExposure(pixel.g, exposureGamma),
          _adjustExposure(pixel.b, exposureGamma),
        ];
      }),
    ),
  ];
}

img.Image _decodeImage(String path, {required bool centerCrop}) {
  final bytes = File(path).readAsBytesSync();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('Could not decode image');
  final oriented = img.bakeOrientation(decoded);
  if (!centerCrop) return oriented;

  final side = min(oriented.width, oriented.height);
  return img.copyCrop(
    oriented,
    x: (oriented.width - side) ~/ 2,
    y: (oriented.height - side) ~/ 2,
    width: side,
    height: side,
  );
}

double _adjustExposure(num value, double gamma) {
  final normalized = (value.toDouble() / 255.0).clamp(0.0, 1.0);
  return (pow(normalized, gamma) * 255.0).round().clamp(0, 255).toDouble();
}

double _mean(List<double> vals) {
  if (vals.isEmpty) return 0.0;
  return vals.reduce((a, b) => a + b) / vals.length;
}

double _std(List<double> vals) {
  if (vals.isEmpty) return 0.0;
  final m = _mean(vals);
  final variance =
      vals.map((v) => (v - m) * (v - m)).reduce((a, b) => a + b) / vals.length;
  return sqrt(variance);
}

/// Converts RGB (0-1) to HSV (0-1)
List<double> _rgbToHsv(double r, double g, double b) {
  final maxC = max(r, max(g, b));
  final minC = min(r, min(g, b));
  final delta = maxC - minC;

  double hVal = 0.0;
  if (delta != 0) {
    if (maxC == r) {
      hVal = ((g - b) / delta) % 6;
    } else if (maxC == g) {
      hVal = (b - r) / delta + 2;
    } else {
      hVal = (r - g) / delta + 4;
    }
    hVal /= 6.0;
    if (hVal < 0) hVal += 1.0;
  }

  final sVal = maxC == 0 ? 0.0 : delta / maxC;
  final vVal = maxC;

  return [hVal, sVal, vVal];
}
