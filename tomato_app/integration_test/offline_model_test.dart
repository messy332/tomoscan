import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:tomato_app/classifier/feature_extractor.dart';
import 'package:tomato_app/classifier/random_forest.dart';

const _labels = ['unripe', 'ripe', 'overripe'];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('bundled model classifies tomato images without networking', (
    tester,
  ) async {
    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'tomoscan_offline_test_',
    );
    addTearDown(() => temporaryDirectory.delete(recursive: true));

    final interpreter = await Interpreter.fromAsset(
      'assets/tomato_classifier.tflite',
      options: InterpreterOptions()..threads = 2,
    );
    addTearDown(interpreter.close);

    Future<File> copyAsset(String assetPath, String fileName) async {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final file = File('${temporaryDirectory.path}/$fileName');
      await file.writeAsBytes(bytes, flush: true);
      return file;
    }

    Future<String> predict(
      File file, {
      bool centerCrop = false,
      double exposureGamma = 1.0,
    }) async {
      final input = await prepareTfliteInput(
        file,
        centerCrop: centerCrop,
        exposureGamma: exposureGamma,
      );
      final output = List.generate(1, (_) => List<double>.filled(3, 0));
      interpreter.run(input, output);
      var best = 0;
      for (var index = 1; index < output.single.length; index++) {
        if (output.single[index] > output.single[best]) best = index;
      }
      debugPrint('[Offline test] ${file.path}: ${output.single}');
      return _labels[best];
    }

    final ripe = await copyAsset('assets/images/ripe.jpg', 'ripe.jpg');
    final unripe = await copyAsset('assets/images/unripe.jpg', 'unripe.jpg');
    final ripeFeatures = await extractFeatures(ripe);
    debugPrint(
      '[Offline test] ripe RF=${TomatoEnsemble.predict(ripeFeatures)} '
      'DT=${TomatoEnsemble.predictDT(ripeFeatures)}',
    );
    expect(await predict(ripe), anyOf('ripe', 'overripe'));
    await predict(ripe, centerCrop: true);
    expect(await predict(unripe), 'unripe');
    await predict(
      await copyAsset('assets/images/overripe.jpg', 'overripe.jpg'),
    );

    final decoded = img.decodeImage(await ripe.readAsBytes());
    expect(decoded, isNotNull);
    final dark = img.Image(width: decoded!.width, height: decoded.height);
    for (var y = 0; y < decoded.height; y++) {
      for (var x = 0; x < decoded.width; x++) {
        final pixel = decoded.getPixel(x, y);
        dark.setPixelRgb(
          x,
          y,
          (pixel.r * 0.25).round(),
          (pixel.g * 0.25).round(),
          (pixel.b * 0.25).round(),
        );
      }
    }
    final darkFile = File('${temporaryDirectory.path}/dim_ripe.png');
    await darkFile.writeAsBytes(img.encodePng(dark), flush: true);
    expect(await predict(darkFile, exposureGamma: 0.70), 'ripe');
  });
}
