import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:tomato_app/classifier/feature_extractor.dart';

void main() {
  late Directory tempDirectory;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('tomoscan_test_');
  });

  tearDown(() async {
    await tempDirectory.delete(recursive: true);
  });

  test('uses the training RGB scale for local model inputs', () async {
    final image = img.Image(width: 8, height: 8);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        image.setPixelRgb(x, y, 20, 40, 60);
      }
    }
    final file = File('${tempDirectory.path}/known_rgb.png');
    await file.writeAsBytes(img.encodePng(image));

    final features = await extractFeatures(file);
    final input = await prepareTfliteInput(file);

    expect(features, hasLength(28));
    expect(features[0], closeTo(20 / 255, 0.01));
    expect(features[2], closeTo(40 / 255, 0.01));
    expect(features[4], closeTo(60 / 255, 0.01));
    expect(input, hasLength(1));
    expect(input[0], hasLength(224));
    expect(input[0][0], hasLength(224));
    expect(input[0][0][0][0], closeTo(20, 1));
    expect(input[0][0][0][1], closeTo(40, 1));
    expect(input[0][0][0][2], closeTo(60, 1));
  });

  test(
    'dim-light exposure retry brightens values without network access',
    () async {
      final image = img.Image(width: 8, height: 8);
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          image.setPixelRgb(x, y, 24, 36, 48);
        }
      }
      final file = File('${tempDirectory.path}/dim_rgb.png');
      await file.writeAsBytes(img.encodePng(image));

      final original = await extractFeatures(file);
      final brightened = await extractFeatures(file, exposureGamma: 0.70);

      expect(brightened[10], greaterThan(original[10]));
    },
  );
}
