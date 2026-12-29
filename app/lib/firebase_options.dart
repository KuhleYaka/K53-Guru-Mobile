// Firebase project "k53-guru". These keys identify the project; they are not secrets.
// Access is controlled by the security rules in /firebase.
// To regenerate: flutterfire configure --project=k53-guru

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError('K53 Guru is a mobile app: Android and iOS only.');
    }
  }

  /// Local emulators (project "demo-k53"), used with --dart-define=USE_EMULATORS=true.
  static FirebaseOptions get emulator => FirebaseOptions(
        apiKey: 'demo-api-key',
        appId: currentPlatform.appId,
        messagingSenderId: '000000000000',
        projectId: 'demo-k53',
        storageBucket: 'demo-k53.appspot.com',
        iosBundleId: kIsWeb ? null : currentPlatform.iosBundleId,
      );

  static const _apiKey = 'AIzaSyB8z60QmemsYmQEOvWqQ_4ZqLFzYS45VZY';
  static const _sender = '701085921112';
  static const _project = 'k53-guru';
  static const _bucket = 'k53-guru.firebasestorage.app';

  static const web = FirebaseOptions(
    apiKey: _apiKey,
    appId: '1:701085921112:web:d092c564ee95c91708bf2d',
    messagingSenderId: _sender,
    projectId: _project,
    authDomain: 'k53-guru.firebaseapp.com',
    storageBucket: _bucket,
    measurementId: 'G-PMC1HTQFQ7',
  );

  static const android = FirebaseOptions(
    apiKey: _apiKey,
    appId: '1:701085921112:android:263098db7b19384308bf2d',
    messagingSenderId: _sender,
    projectId: _project,
    storageBucket: _bucket,
  );

  static const ios = FirebaseOptions(
    apiKey: _apiKey,
    appId: '1:701085921112:ios:69acec2f2196a3c908bf2d',
    messagingSenderId: _sender,
    projectId: _project,
    storageBucket: _bucket,
    iosBundleId: 'za.co.k53guru.k53Guru',
  );
}
