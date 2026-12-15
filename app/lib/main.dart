import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/router.dart';
import 'app/theme.dart';
import 'data/providers.dart';
import 'firebase_options.dart';
import 'services/ads.dart';
import 'services/billing.dart';
import 'services/settings.dart';

/// Run with --dart-define=USE_EMULATORS=true to use the local Firebase emulators.
const _useEmulators = bool.fromEnvironment('USE_EMULATORS');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  if (_useEmulators) {
    const host = String.fromEnvironment('EMULATOR_HOST', defaultValue: '10.0.2.2');
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    await FirebaseStorage.instance.useStorageEmulator(host, 9199);
    FirebaseFunctions.instanceFor(region: 'africa-south1').useFunctionsEmulator(host, 5001);
  }

  FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: true);

  await Future.wait([Ads.init(), Billing.init()]);

  runApp(const ProviderScope(child: K53GuruApp()));
}

class K53GuruApp extends ConsumerWidget {
  const K53GuruApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final access = ref.watch(accessSettingsProvider);

    // Keep RevenueCat tied to the signed-in Firebase user.
    ref.listen(authProvider, (prev, next) {
      final uid = next.valueOrNull?.uid;
      if (uid != null && uid != prev?.valueOrNull?.uid) {
        Billing.identify(uid);
      } else if (uid == null && prev?.valueOrNull != null) {
        Billing.reset();
      }
    });

    return MaterialApp.router(
      title: 'K53 Guru',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(highContrast: access.highContrast),
      routerConfig: router,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        // Respect the phone's text size, then apply the in-app multiplier (max 2x).
        final scale = (mq.textScaler.scale(1) * access.textScale).clamp(1.0, 2.0);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: access.reduceMotion || mq.disableAnimations,
          ),
          child: child!,
        );
      },
    );
  }
}
