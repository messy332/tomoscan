import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// The action the app should take after a recognised voice command.
enum VoiceAction {
  openCamera,
  capture,       // trigger the shutter while the camera screen is open
  openGallery,
  goHome,
  goHistory,
  goStats,
  repeat,
  unknown,
}

typedef VoiceCommandCallback = void Function(VoiceAction action);

/// Robust voice-command recogniser for real-world conditions:
///
///  • Mic held far from the mouth  → longer listen window, tolerant pause
///  • Accents / misspellings       → fuzzy matching (edit distance ≤ 2)
///  • First word cut off           → partial phrases still match
///  • Background noise             → keyword pairing, not whole-sentence match
///  • Failed first attempt         → auto-restart listening (no tap needed)
class VoiceCommandService {
  VoiceCommandService._();
  static final VoiceCommandService instance = VoiceCommandService._();

  final SpeechToText _stt = SpeechToText();
  bool _available = false;
  bool _listening = false;
  bool _homeSessionActive = false;
  bool _cameraSessionActive = false;
  bool _starting = false;
  bool _restartScheduled = false;
  Future<bool>? _initialization;
  String? _localeId;

  /// How many consecutive failed attempts before giving up and telling the
  /// user to tap the mic again. Each failed attempt auto-restarts the mic.
  static const maxAutoRetries = 3;

  int _retryCount = 0;
  bool _commandHandled = false;
  DateTime? _lastCameraCommandAt;
  String? _lastCameraCommandWords;

  VoiceCommandCallback? onCommand;

  bool get isListening => _listening;
  bool get isAvailable => _available;

  // ── Init ─────────────────────────────────────────────────────────────────

  Future<bool> init() async {
    if (_available) return true;
    final pending = _initialization;
    if (pending != null) return pending;

    final initialization = _initialize();
    _initialization = initialization;
    try {
      return await initialization;
    } finally {
      _initialization = null;
    }
  }

  Future<bool> _initialize() async {
    final microphone = await Permission.microphone.request();
    debugPrint('[STT] microphone permission: $microphone');
    if (!microphone.isGranted) {
      _available = false;
      debugPrint('[STT] initialize result: false (microphone not granted)');
      return false;
    }

    _available = await _stt.initialize(
      onError: (e) {
        debugPrint('[STT] error: ${e.errorMsg} permanent=${e.permanent}');
        _listening = false;
        _scheduleListenerRestart('error:${e.errorMsg}');
      },
      onStatus: (status) {
        debugPrint(
          '[STT] status: $status homeActive=$_homeSessionActive '
          'cameraActive=$_cameraSessionActive '
          'guard=$_commandHandled',
        );
        if (status == 'done' || status == 'notListening') {
          _listening = false;
          _scheduleListenerRestart('status:$status');
        }
      },
      finalTimeout: const Duration(seconds: 5),
    );
    debugPrint('[STT] initialize result: $_available');
    if (_available) {
      await _selectLocale();
    }
    return _available;
  }

  Future<void> _selectLocale() async {
    final locales = await _stt.locales();
    LocaleName? selected;
    for (final preferred in const ['en_PH', 'en_US']) {
      for (final locale in locales) {
        if (locale.localeId.toLowerCase() == preferred.toLowerCase()) {
          selected = locale;
          break;
        }
      }
      if (selected != null) break;
    }
    selected ??= await _stt.systemLocale();
    _localeId = selected?.localeId;
    debugPrint('[STT] selected locale: ${_localeId ?? 'system default'}');
  }

  // ── Listen ───────────────────────────────────────────────────────────────

  /// Start listening. Call AFTER TTS has finished speaking.
  /// Handles noisy rooms and distant mics via a long window and retries.
  Future<void> startListening() async {
    _homeSessionActive = true;
    _cameraSessionActive = false;
    await _startListening();
  }

  Future<void> _startListening({String reason = 'session'}) async {
    if (!_available && !await init()) return;
    if (_starting || _listening) return;

    _starting = true;
    _listening = true;
    _commandHandled = false;
    debugPrint(
      '[STT] listener restart/start reason=$reason locale=${_localeId ?? 'system default'} '
      'guard=$_commandHandled',
    );

    try {
      await _stt.listen(
        onResult: (result) {
          final words = result.recognizedWords;
          final transcripts = result.alternates
              .map((alternate) => alternate.recognizedWords)
              .where((transcript) => transcript.trim().isNotEmpty)
              .toList();
          if (transcripts.isEmpty && words.trim().isNotEmpty) {
            transcripts.add(words);
          }
          debugPrint(
            '[STT] ${result.finalResult ? 'final' : 'partial'} transcript: "$words"',
          );
          debugPrint('[STT] alternates: $transcripts');
          for (final transcript in transcripts) {
            debugPrint(
              '[STT] ${result.finalResult ? 'final' : 'partial'} alternate: '
              '"$transcript"',
            );
          }
          debugPrint('[STT] guard state: handled=$_commandHandled');
          if (_commandHandled) return;

          if (!_cameraSessionActive) {
            for (final transcript in transcripts) {
              final normalizedTranscript = _normalise(transcript);
              final matchedAlias = _matchOpenCameraAlias(
                normalizedTranscript,
                finalResult: result.finalResult,
              );
              if (matchedAlias == null) continue;

              debugPrint(
                '[STT] matched camera alias="$matchedAlias" '
                'transcript="$normalizedTranscript" '
                'final=${result.finalResult}',
              );
              _dispatch(VoiceAction.openCamera, normalizedTranscript);
              return;
            }
          }

          final normalized = _normalise(words);
          final action = normalized.contains('capture')
              ? VoiceAction.capture
              : _parse(normalized);

          if (action == VoiceAction.openCamera && _cameraSessionActive) {
            debugPrint(
              '[STT] ignored camera navigation in camera session '
              'final=${result.finalResult} guard=$_commandHandled',
            );
            return;
          }

          if (action != VoiceAction.unknown) {
            _dispatch(action, normalized);
            return;
          }

          if (result.finalResult) {
            _listening = false;
            _handleFailure(words);
          }
        },
        listenOptions: SpeechListenOptions(
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 5),
          listenMode: ListenMode.search,
          cancelOnError: false,
          partialResults: true,
          localeId: _localeId,
        ),
        onSoundLevelChange: (level) {
          debugPrint('[STT] sound level: $level');
        },
      );
    } finally {
      _starting = false;
      if (!_listening) {
        debugPrint('[STT] listening stop guard=$_commandHandled');
      }
    }
  }

  Future<void> startCameraListening() async {
    if (_cameraSessionActive && (_starting || _listening)) return;
    _homeSessionActive = false;
    _cameraSessionActive = true;
    _commandHandled = false;
    _retryCount = 0;
    debugPrint('[STT] camera opened; guard reset=$_commandHandled');
    await _startListening(reason: 'camera-open');
  }

  Future<void> stopCameraListening() async {
    _cameraSessionActive = false;
    debugPrint('[STT] camera session stopped');
    await stopListening();
  }

  void finishScan() {
    _commandHandled = false;
    debugPrint('[STT] scan finished; guard reset=$_commandHandled');
  }

  void _scheduleListenerRestart(String reason) {
    if ((!_cameraSessionActive && !_homeSessionActive) || _restartScheduled) {
      return;
    }
    _restartScheduled = true;
    debugPrint(
      '[STT] listener restart scheduled reason=$reason '
      'home=$_homeSessionActive camera=$_cameraSessionActive',
    );
    unawaited(
      Future<void>.delayed(Duration.zero, () async {
        _restartScheduled = false;
        if ((!_cameraSessionActive && !_homeSessionActive) ||
            _listening ||
            _starting) {
          return;
        }
        await _startListening(reason: reason);
      }),
    );
  }

  /// Called when a final result contained no recognisable command.
  Future<void> _handleFailure(String heard) async {
    _retryCount++;
    debugPrint('[STT] no match (attempt $_retryCount): "$heard"');

    if (_cameraSessionActive || _homeSessionActive) {
      _scheduleListenerRestart('no-match');
      return;
    }

    if (_retryCount < maxAutoRetries) {
      // Reopen the mic — user just says the command again, no tapping.
      // Small delay so the room noise floor settles.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (_listening) return; // already restarted by another path
      await startListening();
    } else {
      _retryCount = 0;
      onCommand?.call(VoiceAction.unknown);
    }
  }

  /// Cancel the current listen session.
  Future<void> stopListening() async {
    _homeSessionActive = false;
    _retryCount = 0;
    _listening = false;
    debugPrint('[STT] listening stop requested guard=$_commandHandled');
    if (_available) await _stt.stop();
  }

  bool _isDuplicateCameraCommand(String words) {
    final previousAt = _lastCameraCommandAt;
    if (previousAt == null) return false;
    final elapsed = DateTime.now().difference(previousAt);
    return elapsed < const Duration(seconds: 2) ||
        (words == _lastCameraCommandWords &&
            elapsed < const Duration(seconds: 3));
  }

  void _dispatch(VoiceAction action, String words) {
    if (action == VoiceAction.openCamera && _isDuplicateCameraCommand(words)) {
      _commandHandled = true;
      _listening = false;
      debugPrint(
        '[STT] duplicate camera command ignored '
        'words="$words" guard=$_commandHandled',
      );
      unawaited(_stt.stop());
      return;
    }

    _commandHandled = true;
    _listening = false;
    if (action == VoiceAction.capture) {
      _cameraSessionActive = false;
    } else if (action == VoiceAction.openCamera) {
      _homeSessionActive = false;
    }
    debugPrint('[STT] command dispatched: $action guard=$_commandHandled');
    if (action == VoiceAction.openCamera) {
      _lastCameraCommandAt = DateTime.now();
      _lastCameraCommandWords = words;
      unawaited(HapticFeedback.mediumImpact());
    }
    unawaited(_stt.stop());
    _retryCount = 0;
    onCommand?.call(action);
  }

  // ── Parsing with accent/noise tolerance ───────────────────────────────────

  String? _matchOpenCameraAlias(
    String normalized, {
    required bool finalResult,
  }) {
    if (normalized.isEmpty) return null;
    final tokens = normalized.split(RegExp(r'\s+'));
    const keywords = [
      'camera',
      'camra',
      'kamera',
      'scan',
      'scanning',
      'tomato',
    ];

    for (final token in tokens) {
      for (final keyword in keywords) {
        if (token.contains(keyword)) return keyword;
      }
    }

    for (final token in tokens) {
      for (final expected in const ['camera', 'scan']) {
        if (_editDistance(token, expected) <= 2) {
          return '$token~$expected';
        }
      }
    }

    // A standalone "open" is ambiguous on a partial such as "open gallery".
    // Treat it as the camera command only if recognition finalizes there.
    if (finalResult && tokens.length == 1 && tokens.single == 'open') {
      return 'open';
    }
    return null;
  }

  VoiceAction _parse(String words) {
    final w = _normalise(words);
    if (w.isEmpty) return VoiceAction.unknown;
    if (w.contains('capture')) return VoiceAction.capture;
    if (w.contains('camera') ||
        w.contains('scan tomato') ||
        w == 'scan') {
      return VoiceAction.openCamera;
    }

    debugPrint('[STT] parsing: "$w"');
    final tokens = w.split(RegExp(r'\s+'));

    // ── Camera: "scan" + "tomato-ish" word, or any camera phrase ──────────
    // The keyword-pair approach survives accents and partial audio:
    // even if only "scan ... mahto" survives the mic, the pair matches.
    if (_hasFuzzy(tokens, ['scan', 'start', 'begin']) &&
        _hasFuzzy(tokens, ['tomato', 'tomatoe', 'tomoto', 'tamato', 'toma'])) {
      return VoiceAction.openCamera;
    }
    if (_hasFuzzy(tokens, ['scan'])) return VoiceAction.openCamera;
    if (_hasFuzzyPhrase(w, [
      'open camera', 'use camera', 'take photo', 'take picture',
      'take a photo', 'take a picture', 'open cam', 'camera',
    ])) { return VoiceAction.openCamera; }

    // ── Capture shutter (while camera screen is already open) ───────────
    if (_hasFuzzyPhrase(w, [
      'capture', 'take it', 'shoot', 'snap', 'photo now', 'take now',
    ])) { return VoiceAction.capture; }

    // ── Gallery ────────────────────────────────────────────────────────────
    if (_hasFuzzyPhrase(w, [
      'open gallery', 'choose photo', 'from gallery', 'pick photo',
      'gallery', 'photo', 'photos', 'picture',
    ])) { return VoiceAction.openGallery; }

    // ── Navigation ────────────────────────────────────────────────────────
    if (_hasFuzzyPhrase(w, ['go home', 'home screen', 'go to home', 'home'])) {
      return VoiceAction.goHome;
    }
    if (_hasFuzzyPhrase(w, [
      'history', 'scan history', 'past scans', 'my scans', 'record',
    ])) { return VoiceAction.goHistory; }
    if (_hasFuzzyPhrase(w, [
      'statistics', 'statistic', 'stats', 'stat', 'chart', 'charts',
    ])) { return VoiceAction.goStats; }

    // ── Repeat ─────────────────────────────────────────────────────────────
    if (_hasFuzzyPhrase(w, [
      'repeat', 'say again', 'read again', 'read result', 'again',
    ])) { return VoiceAction.repeat; }

    return VoiceAction.unknown;
  }

  // ── Fuzzy helpers ────────────────────────────────────────────────────────

  /// Lowercase, strip punctuation, collapse spaces.
  String _normalise(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim();

  /// True if any token is within [maxDistance] edits of any candidate word.
  /// Tolerates:  tomato → tomatoe / tomoto / tamato / tomatos
  ///             scan   → scan / scam (1 edit)
  bool _hasFuzzy(List<String> tokens, List<String> candidates,
      {int maxDistance = 2}) {
    for (final token in tokens) {
      for (final cand in candidates) {
        if (token == cand) return true;
        // A word starting with the first 3 letters of the candidate counts
        // (catches "toma" when "tomato" was only half-heard).
        if (cand.length >= 3 &&
            token.length >= 3 &&
            token.startsWith(cand.substring(0, 3)) &&
            (token.length - cand.length).abs() <= 3) {
          return true;
        }
        if (_editDistance(token, cand) <= maxDistance) return true;
      }
    }
    return false;
  }

  /// True if the whole phrase contains any candidate within fuzzy tolerance.
  bool _hasFuzzyPhrase(String phrase, List<String> candidates) {
    for (final cand in candidates) {
      if (phrase.contains(cand)) return true;
      // Fuzzy: compare word-by-word against the candidate's words.
      final candWords = cand.split(' ');
      final tokens = phrase.split(RegExp(r'\s+'));
      if (candWords.length == 1) {
        if (_hasFuzzy(tokens, [cand])) return true;
      } else {
        // Multi-word candidate: every word must appear (fuzzily) somewhere.
        var allFound = true;
        for (final cw in candWords) {
          if (!_hasFuzzy(tokens, [cw])) {
            allFound = false;
            break;
          }
        }
        if (allFound) return true;
      }
    }
    return false;
  }

  /// Classic Levenshtein edit distance, capped for speed.
  int _editDistance(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    // Cheap early reject: length gap larger than the cap.
    if ((a.length - b.length).abs() > 3) return 4;

    var prev = List<int>.generate(b.length + 1, (i) => i);
    var curr = List<int>.filled(b.length + 1, 0);

    for (int i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        curr[j] = _min3(
          prev[j] + 1,        // deletion
          curr[j - 1] + 1,    // insertion
          prev[j - 1] + cost, // substitution
        );
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[b.length];
  }

  int _min3(int a, int b, int c) {
    var m = a < b ? a : b;
    return m < c ? m : c;
  }
}
