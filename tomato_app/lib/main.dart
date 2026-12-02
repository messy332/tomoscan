import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'classifier/classifier_service.dart';
import 'firebase_options.dart';
import 'screens/animated_tomato_icon.dart';
import 'screens/auth/landing_screen.dart';
import 'screens/home_screen.dart';
import 'navigation/app_route_observer.dart';
import 'services/auth_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(_warmUpClassifier());

  bool firebaseReady = false;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    firebaseReady = true;
  } catch (error) {
    debugPrint('Firebase initialization failed: $error');
    firebaseReady = false;
  }

  if (firebaseReady) {
    await AuthService.instance.initialize();
  }
  runApp(TomatoApp(firebaseReady: firebaseReady));
}

Future<void> _warmUpClassifier() async {
  try {
    await ClassifierService.instance.warmUp();
  } catch (error, stackTrace) {
    debugPrint(
      '[Startup] local classifier warm-up failed: $error\n$stackTrace',
    );
  }
}

class TomatoApp extends StatelessWidget {
  const TomatoApp({super.key, required this.firebaseReady});

  final bool firebaseReady;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tomoscan',
      debugShowCheckedModeBanner: false,
      navigatorObservers: [appRouteObserver],
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFE8441A)),
        useMaterial3: true,
      ),
      home: firebaseReady ? const _AuthGate() : const LandingScreen(),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final stream = FirebaseAuth.instance.authStateChanges();

    return StreamBuilder<User?>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const LandingScreen();
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: AnimatedTomatoIcon(size: 64)),
          );
        }

        final user = snapshot.data;
        // Fix #12: snapshot.data already reflects currentUser from the same
        // Firebase stream that hasActiveSession reads. The OR was redundant
        // and could never be true when user == null.
        return user != null ? const HomeScreen() : const LandingScreen();
      },
    );
  }
}
