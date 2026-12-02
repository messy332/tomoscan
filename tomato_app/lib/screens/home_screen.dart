import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../classifier/classifier_service.dart';
import '../models/scan_result.dart';
import '../navigation/app_route_observer.dart';
import '../services/auth_service.dart';
import '../services/scan_service.dart';
import '../services/tts_service.dart';
import '../services/voice_command_service.dart';
import 'auth/landing_screen.dart';
import 'dashboard_tabs.dart';
import 'history_screen.dart';
import 'tap_camera_screen.dart';
import 'tomato_guide_screen.dart';

const _tomato = Color(0xFFFF4F1F);
const _tomatoDark = Color(0xFFE83C16);
const _ink = Color(0xFF252525);
const _muted = Color(0xFF858585);
const _line = Color(0xFFECEAE7);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.isGuest = false, this.initialTab = 0});

  final bool isGuest;
  final int initialTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late int _selectedTab;
  File? _image;
  ScanResult? _result;
  bool _loading = false;
  late Future<List<HistoryItem>> _historyFuture;

  // Fix #4 & #5: notifier that tells HistoryScreen to reload its own data.
  final _historyRefreshNotifier = ValueNotifier<int>(0);

  // ── Voice command state ──────────────────────────────────────────────────
  bool _voiceAvailable = false;
  bool _voiceListening = false;
  bool _isCameraOpen = false;
  bool _isNavigatingToCamera = false;
  Timer? _voiceHintTimer;
  // Keeps the last spoken result text so "repeat" can replay it.
  String? _lastSpokenPrediction;
  double? _lastSpokenConfidence;
  // Set by _pick() while the camera screen is open; cleared when it closes.
  // The voice 'capture' command calls this — same function as the tap button.
  Future<void> Function()? _voiceCaptureCallback;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
    _historyFuture = ScanService.instance.getHistory();
    _recoverLostPickerData();
    _initVoice();
  }

  Future<void> _initVoice() async {
    final vc = VoiceCommandService.instance;
    final available = await vc.init();
    if (!mounted) return;
    setState(() => _voiceAvailable = available);

    // Keep a reference to the live _pick method via forwarding lambdas.
    // The lambdas are evaluated at call time, so they always reach the
    // current instance method — not a tear-off captured once at initState
    // that becomes stale if the state is replaced (hot reload, re-insertion
    // into the tree). This is the fix for the stale-image bug.
    Future<void> pickGallery() => _pick(ImageSource.gallery);

    vc.onCommand = (action) async {
      if (!mounted) return;
      // Always reset the listening flag first.
      _voiceHintTimer?.cancel();
      if (mounted) setState(() => _voiceListening = false);

      switch (action) {
        case VoiceAction.openCamera:
          if (mounted) setState(() => _selectedTab = 1);
          await TtsService.instance.speak('Opening camera.');
          await openCameraOnce(caller: 'voice', resumeVoiceAfterPop: true);
        case VoiceAction.openGallery:
          unawaited(TtsService.instance.speak('Opening gallery.'));
          if (mounted) await pickGallery();
        case VoiceAction.capture:
          // Call the exact same _capture() the shutter button uses.
          // It already does: flash → takePicture → Navigator.pop(file).
          // The camera screen closes itself, then _pick() continues with
          // the new file — identical to a physical tap.
          final cb = _voiceCaptureCallback;
          debugPrint('[Voice] capture callback null=${cb == null}');
          if (cb != null) await cb();
        case VoiceAction.goHome:
          if (mounted) setState(() => _selectedTab = 0);
          await TtsService.instance.speak('Home.');
        case VoiceAction.goHistory:
          if (mounted) setState(() => _selectedTab = 3);
          await _refreshHistory();
          await TtsService.instance.speak('Scan history.');
        case VoiceAction.goStats:
          if (mounted) setState(() => _selectedTab = 2);
          await TtsService.instance.speak('Statistics.');
        case VoiceAction.repeat:
          final pred = _lastSpokenPrediction;
          final conf = _lastSpokenConfidence;
          if (pred != null && conf != null) {
            await TtsService.instance.speakResult(
              prediction: pred,
              confidence: conf,
            );
          } else {
            await TtsService.instance.speak('No result to repeat yet.');
          }
        case VoiceAction.unknown:
          // All retries exhausted — tell the user calmly and keep
          // the mic button ready for another tap.
          await TtsService.instance.speak(
            'Could not understand. Please tap the mic and say: scan tomato, open gallery, history, home, or repeat.',
          );
      }
    };

    if (_voiceCaptureCallback != null) {
      unawaited(_startCameraVoiceListening());
    }
  }

  Future<void> _startCameraVoiceListening() async {
    await TtsService.instance.speak('Listening. Say capture to take a photo.');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted || !_isCameraOpen) return;

    final voiceCommandService = VoiceCommandService.instance;
    await voiceCommandService.startCameraListening();
    if (mounted) {
      setState(() => _voiceListening = voiceCommandService.isListening);
    }
    _scheduleVoiceHint(cameraSession: true);
  }

  void _scheduleVoiceHint({required bool cameraSession}) {
    _voiceHintTimer?.cancel();
    _voiceHintTimer = Timer(const Duration(seconds: 15), () {
      unawaited(_playVoiceHint(cameraSession: cameraSession));
    });
  }

  Future<void> _playVoiceHint({required bool cameraSession}) async {
    if (!mounted || !_voiceListening) return;

    final voiceCommandService = VoiceCommandService.instance;
    if (cameraSession) {
      await voiceCommandService.stopCameraListening();
    } else {
      await voiceCommandService.stopListening();
    }

    await TtsService.instance.speak(
      cameraSession ? 'Say capture to take a photo.' : 'Say open camera.',
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted || !_voiceListening || (cameraSession && !_isCameraOpen)) {
      return;
    }

    if (cameraSession) {
      await voiceCommandService.startCameraListening();
    } else {
      await voiceCommandService.startListening();
    }
    _scheduleVoiceHint(cameraSession: cameraSession);
  }

  Future<void> _toggleVoice() async {
    final vc = VoiceCommandService.instance;
    if (_voiceListening) {
      _voiceHintTimer?.cancel();
      await vc.stopListening();
      if (mounted) setState(() => _voiceListening = false);
      return;
    }

    // ── IMPORTANT: speak the prompt first, THEN open the mic ──────────────
    // If the mic is open while TTS is speaking, Android captures the TTS
    // audio and the recognition session gets garbage input.
    // We wait for TTS to fully finish before calling startListening().
    await TtsService.instance.speak('Listening. Say open camera.');

    // Small extra gap so the TTS audio fully clears the mic buffer.
    await Future<void>.delayed(const Duration(milliseconds: 300));

    if (!mounted) return;
    setState(() => _voiceListening = true);

    await vc.startListening();
    _scheduleVoiceHint(cameraSession: false);

    // STT ended on its own (timeout/error) without firing onCommand — reset.
    if (mounted && !vc.isListening) {
      setState(() => _voiceListening = false);
    }
  }

  @override
  void dispose() {
    final voiceCommandService = VoiceCommandService.instance;
    _voiceHintTimer?.cancel();
    voiceCommandService.onCommand = null;
    _voiceCaptureCallback = null;
    unawaited(voiceCommandService.stopCameraListening());
    _historyRefreshNotifier.dispose();
    super.dispose();
  }

  Future<void> _recoverLostPickerData() async {
    try {
      final response = await ImagePicker().retrieveLostData();
      final files = response.files;
      if (files == null || files.isEmpty || !mounted) return;

      setState(() {
        _selectedTab = 1;
        _image = File(files.first.path);
        _result = null;
      });
    } catch (_) {
      // A missing picker result should not prevent the home screen from loading.
    }
  }

  Future<void> _refreshHistory() async {
    final history = ScanService.instance.getHistory();
    setState(() {
      _historyFuture = history;
    });
    // Fix #5: also tell HistoryScreen to reload its independent state.
    _historyRefreshNotifier.value++;
    await history;
  }

  Future<void> _pick(ImageSource source) async {
    if (source == ImageSource.camera) {
      await openCameraOnce(
        caller: 'button',
        resumeVoiceAfterPop: _voiceListening,
      );
      return;
    }

    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 88,
      );
      await _processPickedFile(picked == null ? null : File(picked.path));
    } catch (error) {
      if (!mounted) return;
      await TtsService.instance.speak(
        'Could not open the camera. Please try again.',
      );
    }
  }

  Future<void> openCameraOnce({
    required String caller,
    bool resumeVoiceAfterPop = false,
  }) async {
    final homeRoute = ModalRoute.of(context);
    debugPrint(
      '[CameraNav] attempt caller=$caller open=$_isCameraOpen '
      'navigating=$_isNavigatingToCamera route=${homeRoute?.settings.name} '
      'current=${homeRoute?.isCurrent} cameraTop=${appRouteObserver.isCameraRouteOnTop}\n'
      '${StackTrace.current}',
    );
    if (_isCameraOpen ||
        _isNavigatingToCamera ||
        appRouteObserver.isCameraRouteOnTop ||
        homeRoute?.settings.name == '/camera' ||
        homeRoute?.isCurrent != true) {
      debugPrint(
        '[CameraNav] ignored caller=$caller open=$_isCameraOpen '
        'navigating=$_isNavigatingToCamera',
      );
      return;
    }

    _isCameraOpen = true;
    _isNavigatingToCamera = true;
    _voiceHintTimer?.cancel();
    if (_voiceListening) setState(() => _voiceListening = false);
    setState(() => _selectedTab = 1);
    final navigator = Navigator.of(context, rootNavigator: true);
    final voiceCommandService = VoiceCommandService.instance;
    File? file;

    try {
      await voiceCommandService.stopListening();
      debugPrint('[CameraNav] pushing named route /camera');
      try {
        if (!mounted || !navigator.mounted) return;
        file = await navigator.push<File?>(
          MaterialPageRoute<File?>(
            settings: const RouteSettings(name: '/camera'),
            fullscreenDialog: true,
            builder: (_) => TapCameraScreen(
              onCaptureReady: (trigger) {
                _voiceCaptureCallback = trigger;
                debugPrint('[Voice] camera capture callback ready');
                unawaited(_startCameraVoiceListening());
              },
            ),
          ),
        );
      } finally {
        _isCameraOpen = false;
        _isNavigatingToCamera = false;
        debugPrint(
          '[CameraNav] route returned open=$_isCameraOpen '
          'navigating=$_isNavigatingToCamera',
        );
      }

      _voiceCaptureCallback = null;
      _voiceHintTimer?.cancel();
      if (mounted) setState(() => _voiceListening = false);
      debugPrint('[Voice] camera capture callback cleared');
      await voiceCommandService.stopCameraListening();
      voiceCommandService.finishScan();
      await _processPickedFile(file);
    } catch (error) {
      if (mounted) {
        await TtsService.instance.speak(
          'Could not open the camera. Please try again.',
        );
      }
    } finally {
      _isCameraOpen = false;
      _isNavigatingToCamera = false;
      _voiceCaptureCallback = null;
      if (resumeVoiceAfterPop && mounted) {
        await _resumeHomeVoiceListening();
      }
    }
  }

  Future<void> _processPickedFile(File? file) async {
    if (file == null || !mounted) return;

    setState(() {
      _selectedTab = 1;
      _image = file;
      _result = null;
    });

    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;

    unawaited(
      TtsService.instance.speak(
        'Photo taken. Analysing your tomato, please wait.',
      ),
    );
    await _classifyImage();
    VoiceCommandService.instance.finishScan();
  }

  Future<void> _resumeHomeVoiceListening() async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    await TtsService.instance.speak('Listening.');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    final voiceCommandService = VoiceCommandService.instance;
    setState(() => _voiceListening = true);
    await voiceCommandService.startListening();
    _scheduleVoiceHint(cameraSession: false);
  }

  Future<void> _classifyImage() async {
    final image = _image;
    if (image == null || _loading) return;

    var retakeRequested = false;
    setState(() {
      _result = null;
      _loading = true;
    });
    try {
      final result = await ClassifierService.instance.classify(image);
      if (!mounted) return;
      setState(() => _result = result);

      // ── Let the UI frame render the result card before speaking ──────────
      // This ensures sighted users see the card at the same moment the
      // blind user starts hearing the result.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;

      // ── Voice announcement ──────────────────────────────────────────────
      _lastSpokenPrediction = result.tflite.prediction;
      _lastSpokenConfidence = result.tflite.confidence;

      await TtsService.instance.speakResult(
        prediction: result.tflite.prediction,
        confidence: result.tflite.confidence,
      );
      // ───────────────────────────────────────────────────────────────────

      if (!result.isOffline) {
        setState(() {
          _historyFuture = ScanService.instance.getHistory();
        });
      }
    } on NotATomatoException {
      if (!mounted) return;

      // ── Speak the rejection first ───────────────────────────────────────
      // Run TTS and modal simultaneously so sighted users see the dialog
      // while the blind user hears the message.
      unawaited(TtsService.instance.speakNotATomato());

      // Show a modal dialog — sighted users get a visible dismiss button,
      // blind users hear the TTS and the dialog closes automatically.
      if (mounted) {
        final retake = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) {
            // Auto-dismiss after the TTS + a short pause (≈ 3.5 s)
            // so a blind user does not have to find any button.
            Future.delayed(const Duration(milliseconds: 3500), () {
              if (ctx.mounted) Navigator.of(ctx).pop(false);
            });
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Row(
                children: [
                  Text('🍅', style: TextStyle(fontSize: 28)),
                  SizedBox(width: 10),
                  Text(
                    'No tomato detected',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              content: const Text(
                'The photo does not appear to contain a tomato.\n\n'
                'Move closer, use good light, and keep the tomato centered.',
                style: TextStyle(fontSize: 14, height: 1.5),
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF4F1F),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Retake photo'),
                ),
              ],
            );
          },
        );
        retakeRequested = retake == true;
      }

      if (!mounted) return;

      setState(() => _image = null);
      if (!retakeRequested) {
        unawaited(
          TtsService.instance.speak(
            'Say open camera or tap Scan a tomato to try again.',
          ),
        );
      }
    } catch (error, stackTrace) {
      if (!mounted) return;
      debugPrint('[Scan] on-device analysis failed: $error\n$stackTrace');
      setState(() {
        _image = null;
        _result = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Could not analyze this photo. Please retake it.'),
          action: SnackBarAction(
            label: 'Retake photo',
            onPressed: () => unawaited(_pick(ImageSource.camera)),
          ),
        ),
      );
      await TtsService.instance.speak(
        'Something went wrong. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }

    if (retakeRequested && mounted) {
      await _pick(ImageSource.camera);
    }
  }

  void _clearScan() {
    setState(() {
      _image = null;
      _result = null;
    });
  }

  Future<void> _logout() async {
    if (widget.isGuest) {
      Navigator.of(context).pop();
      return;
    }
    await AuthService.instance.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LandingScreen()),
      (route) => false,
    );
  }

  void _openGuide() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const TomatoGuideScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.isGuest ? null : AuthService.instance;
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9F7),
      // ── Voice command FAB ────────────────────────────────────────────────
      floatingActionButton: _voiceAvailable
          ? Tooltip(
              message: _voiceListening
                  ? 'Listening… tap to stop'
                  : 'Voice command',
              child: FloatingActionButton(
                onPressed: _toggleVoice,
                backgroundColor: _voiceListening
                    ? _tomatoDark
                    : const Color(0xFFFF4F1F),
                elevation: 4,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: _voiceListening
                      ? const Icon(
                          Icons.mic_rounded,
                          key: ValueKey('on'),
                          color: Colors.white,
                          size: 26,
                        )
                      : const Icon(
                          Icons.mic_none_rounded,
                          key: ValueKey('off'),
                          color: Colors.white,
                          size: 26,
                        ),
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: Stack(
          children: [
            IndexedStack(
              index: _selectedTab,
              children: [
                HomeDashboard(
                  userName: auth?.currentDisplayName ?? 'Guest',
                  userEmail: auth?.currentEmail,
                  userRole: auth?.currentRole ?? 'user',
                  scans: _historyFuture,
                  onScan: () => setState(() => _selectedTab = 1),
                  onCamera: () => _pick(ImageSource.camera),
                  onGallery: () => _pick(ImageSource.gallery),
                  onHistory: () => setState(() => _selectedTab = 3),
                  onProfile: () => setState(() => _selectedTab = 4),
                  onRefresh: _refreshHistory,
                ),
                _buildScanTab(),
                StatisticsTab(
                  scans: _historyFuture,
                  onRefresh: _refreshHistory,
                ),
                HistoryScreen(refreshNotifier: _historyRefreshNotifier),
                ProfileTab(
                  userName: auth?.currentDisplayName ?? 'Guest',
                  userEmail: widget.isGuest
                      ? 'Guest mode · saved on this device'
                      : auth?.currentEmail,
                  userRole: auth?.currentRole ?? 'user',
                  onGuide: _openGuide,
                  onLogout: _logout,
                  isGuest: widget.isGuest,
                ),
              ],
            ),
            // ── Global voice-listening banner (all tabs) ─────────────────
            if (_voiceListening)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _tomatoDark,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.mic_rounded, color: Colors.white, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Listening… say "scan tomato", "open gallery", '
                            '"history", "home", or "repeat"',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        height: 68,
        selectedIndex: _selectedTab,
        onDestinationSelected: (index) {
          setState(() => _selectedTab = index);
          if (index == 3) _refreshHistory();
        },
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFFFE7DE),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.center_focus_weak_rounded),
            selectedIcon: Icon(Icons.center_focus_strong_rounded),
            label: 'Scan',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart_rounded),
            label: 'Statistics',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_rounded),
            label: 'History',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  Widget _buildScanTab() {
    final hasResult = _result != null;
    // _classifying is true the moment we have an image but no result yet —
    // covers both the brief gap before _loading is set and the full
    // inference period. This prevents showing the camera/gallery buttons
    // in the window between setState(_image) and _classifyImage() running.
    final bool classifying = _image != null && !hasResult;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      children: [
        const Text(
          'Scan a tomato',
          style: TextStyle(
            color: _ink,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          hasResult
              ? 'Result shown below. Say "scan tomato" to scan again.'
              : classifying
              ? 'Checking maturity…'
              : 'Say "scan tomato" or tap Camera below.',
          style: const TextStyle(color: _muted, fontSize: 13),
        ),
        const SizedBox(height: 18),

        // ── Loading state: image captured, waiting for result ─────────────
        if (classifying) ...[
          const LinearProgressIndicator(
            color: _tomato,
            backgroundColor: Color(0xFFF1E5E0),
          ),
          const SizedBox(height: 32),
          const Center(
            child: Text(
              'Analysing your tomato…',
              style: TextStyle(color: _muted, fontSize: 13),
            ),
          ),
        ]
        // ── Result ready: show it at the top, nothing else ────────────────
        else if (hasResult) ...[
          _buildResult(_result!),
        ]
        // ── No image yet: show camera/gallery UI ──────────────────────────
        else ...[
          Semantics(
            label: 'Tomato scan area. Tap to open camera.',
            button: true,
            child: GestureDetector(
              onTap: () => _pick(ImageSource.camera),
              child: AspectRatio(
                aspectRatio: 1.2,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    color: const Color(0xFFFFE9E1),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('🍅', style: TextStyle(fontSize: 54)),
                        SizedBox(height: 12),
                        Text(
                          'Tap here or say "scan tomato"',
                          style: TextStyle(
                            color: _ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Tap anywhere to open camera',
                          style: TextStyle(color: _muted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _PickerButton(
                  icon: Icons.camera_alt_outlined,
                  label: 'Camera',
                  onPressed: () => _pick(ImageSource.camera),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PickerButton(
                  icon: Icons.photo_library_outlined,
                  label: 'Gallery',
                  onPressed: () => _pick(ImageSource.gallery),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: 'Open camera to scan a tomato',
            button: true,
            child: SizedBox(
              width: double.infinity,
              height: 60,
              child: FilledButton.icon(
                onPressed: () => _pick(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_outlined, size: 24),
                label: const Text(
                  'Scan a tomato',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: _tomato,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildResult(ScanResult result) {
    // TFLite (EfficientNetB0) is the primary model driving the UI.
    final prediction = result.tflite.prediction;
    final meetsConfidenceThreshold =
        result.tflite.confidence >= ClassifierService.confidenceThreshold;
    final label = prediction.isEmpty
        ? 'Unknown'
        : prediction[0].toUpperCase() + prediction.substring(1);
    final probabilities = result.tflite.probabilities;

    final guidance = meetsConfidenceThreshold
        ? switch (prediction.toLowerCase()) {
            'ripe' =>
              'Ready to harvest. Pick gently and enjoy fresh or store at room temperature.',
            'unripe' =>
              'Still developing. Leave it on the vine and check again as its color changes.',
            'overripe' =>
              'Past peak maturity. Use promptly if the tomato is sound and free from spoilage.',
            _ => 'Review the photo and try another scan in good light.',
          }
        : 'Low confidence — treat this as a tentative result. Try a clearer photo in good light.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (result.isOffline)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF4E3),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.cloud_off_outlined,
                  color: Color(0xFF9A6528),
                  size: 17,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'This result has not synced to your scan history.',
                    style: TextStyle(color: Color(0xFF80531F), fontSize: 11),
                  ),
                ),
              ],
            ),
          ),

        // ── Scanned image with maturity label overlay ─────────────────────
        if (_image != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              children: [
                // The photo the user just took
                AspectRatio(
                  aspectRatio: 1.2,
                  child: Image.file(
                    _image!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, e, s) => Container(
                      color: const Color(0xFFFFE9E1),
                      child: const Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          size: 48,
                          color: _muted,
                        ),
                      ),
                    ),
                  ),
                ),
                // Gradient so the label text is always readable
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.60),
                        ],
                        stops: const [0.45, 1.0],
                      ),
                    ),
                  ),
                ),
                // Maturity label + confidence pill bottom-left
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 14,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: maturityColor(
                            prediction,
                          ).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${(result.tflite.confidence * 100).round()}%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Volume replay button top-right
                Positioned(
                  top: 10,
                  right: 10,
                  child: Tooltip(
                    message: 'Read result aloud',
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.35),
                      shape: const CircleBorder(),
                      child: IconButton(
                        iconSize: 20,
                        icon: const Icon(
                          Icons.volume_up_rounded,
                          color: Colors.white,
                        ),
                        onPressed: () {
                          TtsService.instance.speakResult(
                            prediction: result.tflite.prediction,
                            confidence: result.tflite.confidence,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Text(
              'MATURITY ASSESSMENT',
              style: TextStyle(
                color: _tomatoDark,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
            // Show volume button here only when there is no image
            if (_image == null) ...[
              const Spacer(),
              Tooltip(
                message: 'Read result aloud',
                child: IconButton(
                  iconSize: 20,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.volume_up_rounded, color: _tomatoDark),
                  onPressed: () {
                    TtsService.instance.speakResult(
                      prediction: result.tflite.prediction,
                      confidence: result.tflite.confidence,
                    );
                  },
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 9),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF0E9),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!meetsConfidenceThreshold) ...[
                const Text(
                  'Below the 80% confidence threshold',
                  style: TextStyle(
                    color: Color(0xFF9A6528),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 7),
              ],
              Text(
                guidance,
                style: const TextStyle(
                  color: _tomatoDark,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 21),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Maturity breakdown',
                style: TextStyle(
                  color: _ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Text(
              'AI confidence',
              style: TextStyle(color: _muted, fontSize: 10),
            ),
          ],
        ),
        const SizedBox(height: 13),
        _ProbabilityRow(label: 'Unripe', value: probabilities.unripe),
        _ProbabilityRow(label: 'Ripe', value: probabilities.ripe),
        _ProbabilityRow(label: 'Overripe', value: probabilities.overripe),
        const SizedBox(height: 14),
        // Rescan — clears and immediately reopens the camera so a blind
        // user can keep scanning without finding any other button.
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton.icon(
            onPressed: () {
              _clearScan();
              _pick(ImageSource.camera);
            },
            icon: const Icon(Icons.camera_alt_outlined),
            label: Text(
              meetsConfidenceThreshold ? 'Scan another tomato' : 'Retake photo',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: _tomato,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton.icon(
            onPressed: () => setState(() => _selectedTab = 3),
            icon: const Icon(Icons.bookmark_border, size: 18),
            label: Text(
              result.isOffline ? 'View scan history' : 'Saved to scan history',
            ),
            style: TextButton.styleFrom(foregroundColor: _ink),
          ),
        ),
      ],
    );
  }
}

class _PickerButton extends StatelessWidget {
  const _PickerButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: _tomatoDark,
        minimumSize: const Size.fromHeight(46),
        side: const BorderSide(color: _line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

class _ProbabilityRow extends StatelessWidget {
  const _ProbabilityRow({required this.label, required this.value});

  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    final color = maturityColor(label);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          SizedBox(
            width: 65,
            child: Text(
              label,
              style: const TextStyle(color: _muted, fontSize: 12),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: value.clamp(0, 1),
                color: color,
                backgroundColor: const Color(0xFFF0EFED),
                minHeight: 7,
              ),
            ),
          ),
          SizedBox(
            width: 48,
            child: Text(
              '${(value * 100).round()}%',
              textAlign: TextAlign.right,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
