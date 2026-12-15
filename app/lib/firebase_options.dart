// Placeholder. Generate the real file with:
//   dart pub global activate flutterfire_cli
//   flutterfire configure --project=<your-firebase-project-id>
// That command overwrites this file with your project's keys.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError('K53 Guru is a mobile app: Android and iOS only.');
    }
  }

  static const android = FirebaseOptions(
    apiKey: 'REPLACE_ME',
    appId: 'REPLACE_ME',
    messagingSenderId: 'REPLACE_ME',
    projectId: 'k53-guru',
    storageBucket: 'k53-guru.appspot.com',
  );

  static const ios = FirebaseOptions(
    apiKey: 'REPLACE_ME',
    appId: 'REPLACE_ME',
    messagingSenderId: 'REPLACE_ME',
    projectId: 'k53-guru',
    storageBucket: 'k53-guru.appspot.com',
    iosBundleId: 'za.co.k53guru.k53Guru',
  );
}
