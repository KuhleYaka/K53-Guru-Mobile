// Placeholder. Generate the real file with:
//   dart pub global activate flutterfire_cli
//   flutterfire configure --project=<your-firebase-project-id>
// That command overwrites this file with your project's keys.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web; // browser preview of the mobile UI
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError('K53 Guru is a mobile app: Android and iOS only.');
    }
  }

  static const web = FirebaseOptions(
    apiKey: 'demo-api-key',
    appId: '1:000000000000:web:0000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'demo-k53',
    authDomain: 'demo-k53.firebaseapp.com',
    storageBucket: 'demo-k53.appspot.com',
  );

  // Demo values: work with the local Firebase emulators (project "demo-k53").
  static const android = FirebaseOptions(
    apiKey: 'demo-api-key',
    appId: '1:000000000000:android:0000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'demo-k53',
    storageBucket: 'demo-k53.appspot.com',
  );

  static const ios = FirebaseOptions(
    apiKey: 'demo-api-key',
    appId: '1:000000000000:ios:0000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'demo-k53',
    storageBucket: 'demo-k53.appspot.com',
    iosBundleId: 'za.co.k53guru.k53Guru',
  );
}
