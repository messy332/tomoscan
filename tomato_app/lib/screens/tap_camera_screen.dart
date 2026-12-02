import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/tts_service.dart';

/// Full-screen in-app camera.
///
/// A blind user can tap anywhere on the screen to capture a photo.
/// A visible shutter button is also shown at the bottom for sighted users.
/// Returns the captured [File], or null if the user cancelled.
///
/// [onCaptureReady] is called with a callback once the camera is initialised.
/// Pass it to a voice command handler so saying "capture" triggers the same
/// shutter path the tap button uses — the camera pops itself after capture,
/// exactly like the button flow.
class TapCameraScreen extends StatefulWidget {
  const TapCameraScreen({super.key, this.onCaptureReady});

  /// Called once the camera is live, with a function that fires the shutter.
  /// Store this in a variable and call it from your voice handler.
  final void Function(Future<void> Function() triggerCapture)? onCaptureReady;

  @override
  State<TapCameraScreen> createState() => _TapCameraScreenState();
}

enum _CameraError {
  permission,
  permDeniedForever,
  noCameras,
  hardware,
}

class _TapCameraScreenState extends State<TapCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _initialising   = true;
  bool _capturing      = false;
  bool _initInProgress = false;
  bool _flashVisible   = false; // white flash shown on capture

  /// Set to true the instant we call Navigator.pop so that no lifecycle
  /// callback, error handler, or setState can touch the widget tree after
  /// the photo has been captured and the screen is mid-pop.
  bool _popping = false;

  _CameraError? _error;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tearDownController();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  void _tearDownController() {
    final c = _controller;
    _controller = null;
    c?.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Never touch state if we are already in the middle of popping.
    // This is the primary fix: on Android some devices fire an `inactive`
    // lifecycle event when the camera shutter fires, which previously tore
    // down the controller and triggered a re-init that showed the error screen.
    if (_popping) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      // Do NOT tear down while capturing — the shutter fires an inactive
      // event on certain Android devices. Only tear down if we are not
      // in the middle of taking a picture.
      if (!_capturing) {
        _tearDownController();
      }
    } else if (state == AppLifecycleState.resumed) {
      // Re-init only if: not popping, not capturing, no live controller,
      // and no error already set (errors are shown to the user intentionally).
      if (!_capturing && _controller == null && _error == null) {
        _initCamera();
      }
    }
  }

  // ── Camera initialisation ─────────────────────────────────────────────────

  Future<void> _initCamera() async {
    if (_initInProgress || _popping) return;
    _initInProgress = true;

    if (!mounted) { _initInProgress = false; return; }

    setState(() {
      _initialising = true;
      _error = null;
    });

    try {
      // ── Step 1: request camera permission at runtime ──────────────────────
      final status = await Permission.camera.request();

      if (!mounted || _popping) { _initInProgress = false; return; }

      if (status.isPermanentlyDenied) {
        setState(() {
          _error = _CameraError.permDeniedForever;
          _initialising = false;
        });
        await TtsService.instance.speak(
          'Camera access is permanently blocked. '
          'Please open app settings and allow camera access, then try again.',
        );
        return;
      }

      if (!status.isGranted) {
        setState(() {
          _error = _CameraError.permission;
          _initialising = false;
        });
        await TtsService.instance.speak(
          'Camera permission is required to scan a tomato. '
          'Please allow camera access when prompted.',
        );
        return;
      }

      // ── Step 2: get available cameras ─────────────────────────────────────
      final cameras = await availableCameras();

      if (!mounted || _popping) { _initInProgress = false; return; }

      if (cameras.isEmpty) {
        setState(() {
          _error = _CameraError.noCameras;
          _initialising = false;
        });
        await TtsService.instance.speak('No camera was found on this device.');
        return;
      }

      final camera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);

      // ── Step 3: create and initialise the controller ──────────────────────
      final controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();

      if (!mounted || _popping) {
        controller.dispose();
        _initInProgress = false;
        return;
      }

      _controller = controller;
      setState(() => _initialising = false);

      // Notify the caller that the shutter is ready.
      // The callback receives _capture directly — the same function the tap
      // button uses — so voice triggers the identical code path.
      widget.onCaptureReady?.call(_capture);

    } on CameraException catch (e) {
      if (!mounted || _popping) { _initInProgress = false; return; }

      final isPermError = e.code == 'cameraPermission' ||
          e.code == 'permissionDenied' ||
          e.code == 'permissionDeniedAccessDenied';

      setState(() {
        _error = isPermError ? _CameraError.permission : _CameraError.hardware;
        _initialising = false;
      });

      await TtsService.instance.speak(
        isPermError
            ? 'Camera permission was denied. Please allow camera access and try again.'
            : 'Could not start the camera. Please close the app and try again.',
      );
    } catch (_) {
      if (!mounted || _popping) { _initInProgress = false; return; }
      setState(() {
        _error = _CameraError.hardware;
        _initialising = false;
      });
      await TtsService.instance.speak(
        'Could not start the camera. Please try again.',
      );
    } finally {
      _initInProgress = false;
    }
  }

  // ── Capture ───────────────────────────────────────────────────────────────

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized ||
        _capturing || _popping) {
      return;
    }

    setState(() => _capturing = true);
    try {
      HapticFeedback.heavyImpact();

      // Flash white for 120 ms so the user sees the shutter fired.
      setState(() => _flashVisible = true);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (mounted) setState(() => _flashVisible = false);

      final xFile = await controller.takePicture();
      final file  = File(xFile.path);

      if (!mounted) return;

      // Set _popping BEFORE Navigator.pop so that any lifecycle callbacks
      // fired during the pop animation are immediately ignored.
      _popping = true;
      setState(() => _capturing = false);
      Navigator.of(context, rootNavigator: true).pop(file);

    } catch (_) {
      if (!mounted) return;
      setState(() => _capturing = false);
      await TtsService.instance.speak(
        'Could not take the photo. Please try again.',
      );
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_initialising) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (_error != null) {
      return _buildError(_error!);
    }

    return _buildPreview(_controller!);
  }

  Widget _buildError(_CameraError kind) {
    final String message;
    final String buttonLabel;
    final VoidCallback buttonAction;

    switch (kind) {
      case _CameraError.permission:
        message      = 'Camera permission is required to scan a tomato.\n\nTap "Allow" to grant access.';
        buttonLabel  = 'Allow camera access';
        buttonAction = () async {
          final status = await Permission.camera.request();
          if (status.isGranted && mounted) _initCamera();
        };
      case _CameraError.permDeniedForever:
        message      = 'Camera access is permanently blocked.\n\nOpen Settings and allow camera access for Tomoscan.';
        buttonLabel  = 'Open Settings';
        buttonAction = () async {
          await openAppSettings();
          if (mounted) _initCamera();
        };
      case _CameraError.noCameras:
        message      = 'No camera was found on this device.';
        buttonLabel  = 'Go back';
        buttonAction = () => Navigator.of(context, rootNavigator: true).pop();
      case _CameraError.hardware:
        message      = 'Could not start the camera.\n\nClose the app completely and try again.';
        buttonLabel  = 'Go back';
        buttonAction = () => Navigator.of(context, rootNavigator: true).pop();
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.camera_alt_outlined,
                color: Colors.white54, size: 52),
            const SizedBox(height: 20),
            Text(
              message,
              style: const TextStyle(
                  color: Colors.white70, fontSize: 14, height: 1.5),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton(
                onPressed: buttonAction,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF4F1F),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                child: Text(buttonLabel,
                    style:
                        const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
            if (kind != _CameraError.noCameras &&
                kind != _CameraError.hardware) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
                child: const Text('Cancel',
                    style: TextStyle(color: Colors.white54)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPreview(CameraController controller) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Camera preview with correct aspect ratio — letterboxed on tall screens.
        Center(
          child: AspectRatio(
            aspectRatio: 1 / controller.value.aspectRatio,
            child: CameraPreview(controller),
          ),
        ),

        // Full-screen tap area — covers the entire screen including the
        // black letterbox bars so a blind user can tap anywhere and capture.
        Semantics(
          label: 'Camera preview. Tap anywhere on the screen to take a photo.',
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _capturing ? null : _capture,
            child: const SizedBox.expand(),
          ),
        ),

        // Shutter flash — brief white overlay so the user knows the tap registered.
        if (_flashVisible)
          const SizedBox.expand(
            child: ColoredBox(color: Colors.white),
          ),

        // Top bar: cancel — sits above the tap layer so it still works.
        SafeArea(
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: IconButton(
                icon: const Icon(Icons.close_rounded,
                    color: Colors.white, size: 28),
                tooltip: 'Cancel',
                onPressed: () {
                  _popping = true;
                  Navigator.of(context, rootNavigator: true).pop();
                },
              ),
            ),
          ),
        ),

        // Bottom: hint + shutter button — also above the tap layer.
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Tap anywhere on the screen to take a photo',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  GestureDetector(
                    onTap: _capturing ? null : _capture,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _capturing ? Colors.white38 : Colors.white,
                        border: Border.all(color: Colors.white54, width: 4),
                      ),
                      child: _capturing
                          ? const Padding(
                              padding: EdgeInsets.all(20),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black54,
                              ),
                            )
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
