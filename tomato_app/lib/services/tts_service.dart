import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';

/// Singleton TTS wrapper.
/// Every public method awaits until speech is fully FINISHED, not just started.
/// This matters most for voice-command flow: the mic must not open while
/// the speaker is still talking or Android captures the TTS audio.
class TtsService {
  TtsService._();
  static final TtsService instance = TtsService._();

  final FlutterTts _tts = FlutterTts();
  bool _ready = false;

  /// Completes when the current utterance finishes.
  Completer<void>? _doneCompleter;

  Future<void> init() async {
    if (_ready) return;
    await _tts.setLanguage('en-US');
    await _tts.setSpeechRate(0.48);
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.0);

    // Called by flutter_tts when an utterance finishes naturally.
    _tts.setCompletionHandler(() {
      _doneCompleter?.complete();
      _doneCompleter = null;
    });

    // Called when speech is cancelled via stop().
    _tts.setCancelHandler(() {
      _doneCompleter?.complete();
      _doneCompleter = null;
    });

    // Called on TTS error.
    _tts.setErrorHandler((msg) {
      _doneCompleter?.completeError(msg.toString());
      _doneCompleter = null;
    });

    _ready = true;
  }

  /// Speak [text] and wait until the device has FINISHED speaking.
  Future<void> speak(String text) async {
    await init();
    await _stopAndWait();

    _doneCompleter = Completer<void>();
    await _tts.speak(text);

    // Wait until completion/cancel handler fires (or 15 s safety timeout).
    await _doneCompleter!.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {},
    );
  }

  /// Speak the scan result and wait until fully finished.
  Future<void> speakResult({
    required String prediction,
    required double confidence,
  }) async {
    final label = _label(prediction);
    final pct   = (confidence * 100).round();

    final core = 'Tomato detected. Result: $label. Confidence: $pct percent.';
    final hint = switch (prediction.toLowerCase()) {
      'ripe'     => 'The tomato is ready to harvest. Pick gently and enjoy fresh or store at room temperature.',
      'unripe'   => 'The tomato is still developing. Leave it on the vine and check again as its color changes.',
      'overripe' => 'The tomato is past peak maturity. Use it promptly if it is free from spoilage.',
      _          => '',
    };
    final lowConf = confidence < 0.80
        ? ' Low confidence. Try a clearer photo in good lighting.'
        : '';
    final next = ' Say "scan tomato" to scan again, or "repeat" to hear this result again.';
    final fullText = '$core $hint$lowConf$next'.trim();

    await speak(fullText);
  }

  /// Speak the "not a tomato" rejection and wait until finished.
  Future<void> speakNotATomato() async {
    await speak('No tomato detected. Please try a clearer photo.');
  }

  /// Stop any ongoing speech immediately.
  Future<void> stop() async {
    await _stopAndWait();
  }

  // ── Internal ─────────────────────────────────────────────────────────────

  Future<void> _stopAndWait() async {
    if (_doneCompleter != null && !_doneCompleter!.isCompleted) {
      // Stopping will trigger the cancel handler which completes the future.
      await _tts.stop();
      await _doneCompleter!.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () {},
      );
    } else {
      await _tts.stop();
    }
    _doneCompleter = null;
  }

  String _label(String prediction) {
    if (prediction.isEmpty) return 'Unknown';
    return prediction[0].toUpperCase() + prediction.substring(1);
  }
}
