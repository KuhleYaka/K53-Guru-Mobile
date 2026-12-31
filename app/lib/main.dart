import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/router.dart';
import 'app/theme.dart';
import 'data/models.dart';
import 'data/providers.dart';
import 'firebase_options.dart';
import 'services/ads.dart';
import 'services/billing.dart';
import 'services/push.dart';
import 'services/settings.dart';

/// Run with --dart-define=USE_EMULATORS=true to use the local Firebase emulators.
const _useEmulators = bool.fromEnvironment('USE_EMULATORS');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (demoMode) {
    runApp(const ProviderScope(child: K53GuruApp()));
    return;
  }
  await Firebase.initializeApp(
    options: _useEmulators ? DefaultFirebaseOptions.emulator : DefaultFirebaseOptions.currentPlatform,
  );

  if (_useEmulators) {
    const host = String.fromEnvironment('EMULATOR_HOST', defaultValue: '10.0.2.2');
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    await FirebaseStorage.instance.useStorageEmulator(host, 9199);
    FirebaseFunctions.instanceFor(region: 'africa-south1').useFunctionsEmulator(host, 5001);
  }

  try {
    FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: true);
  } catch (e) {
    debugPrint('Firestore settings: $e');
  }

  // Ads and store billing exist only on Android/iOS; the web build is a preview.
  // They start in the background so a problem with either never stops the app opening.
  if (!kIsWeb) {
    Ads.init().catchError((Object e) => debugPrint('Ads init failed: $e'));
    Billing.init().catchError((Object e) => debugPrint('Billing init failed: $e'));
  }

  runApp(const ProviderScope(child: K53GuruApp()));
}

class K53GuruApp extends ConsumerWidget {
  const K53GuruApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final access = ref.watch(accessSettingsProvider);

    Push.openRoute = (route) => router.push(route);
    ref.listen(currentUserProvider, (_, next) {
      final u = next.valueOrNull;
      if (demoMode || u == null) return;
      Push.start(uid: u.uid, premium: u.isPremium, school: u.role == UserRole.school);
    });

    // Keep RevenueCat tied to the signed-in Firebase user.
    ref.listen(authProvider, (prev, next) {
      final uid = next.valueOrNull;
      if (demoMode) return;
      if (uid != null && uid != prev?.valueOrNull) {
        Billing.identify(uid);
      } else if (uid == null && prev?.valueOrNull != null) {
        Billing.reset();
        Push.stop();
      }
    });

    return MaterialApp.router(
      title: 'K53 Guru',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: Push.messenger,
      theme: buildTheme(highContrast: access.highContrast),
      routerConfig: router,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        // On a desktop browser the app is shown in a phone frame; on phones it fills the screen.
        final framed = kIsWeb && mq.size.width >= 520;
        final base = framed
            ? mq.copyWith(size: const Size(392, 860), padding: EdgeInsets.zero, viewPadding: EdgeInsets.zero)
            : mq;
        // Respect the phone's text size, then apply the in-app multiplier (max 2x).
        final scale = (mq.textScaler.scale(1) * access.textScale).clamp(1.0, 2.0);
        final app = MediaQuery(
          data: base.copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: access.reduceMotion || mq.disableAnimations,
          ),
          child: child!,
        );
        if (!framed) return app;
        return ColoredBox(
          color: const Color(0xFF2A2A2A),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FittedBox(
                child: Container(
                  width: 412,
                  height: 880,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(36),
                    border: Border.all(color: const Color(0xFF111111), width: 10),
                  ),
                  child: app,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
