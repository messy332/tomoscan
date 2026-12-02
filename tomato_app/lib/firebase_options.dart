import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError('Firebase is not configured for web.');
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'Firebase is configured for Android only. Run FlutterFire configure '
          'to add this platform.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAVXBA2PNwy0ZiNGy0Os9OUKmqH0JAxWpc',
    appId: '1:721960009896:android:8c2b44679715946887829d',
    messagingSenderId: '721960009896',
    projectId: 'tomoscan-3ce6e',
    databaseURL:
        'https://tomoscan-3ce6e-default-rtdb.asia-southeast1.firebasedatabase.app',
    storageBucket: 'tomoscan-3ce6e.firebasestorage.app',
  );
}
