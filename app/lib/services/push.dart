import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Push notification topics the app uses. Server functions (and the Firebase
/// console's Messaging page) send to these.
class PushTopic {
  static const classes = 'classes'; // new classes, reminders, "live now"
  static const news = 'news'; // announcements from the Guru
  static const premium = 'premium'; // premium-only classes and content
  static const schools = 'schools'; // messages for driving schools
}

/// Firebase Cloud Messaging: permission, device token, topics, and taps.
class Push {
  static bool enabled = !kIsWeb;
  static final messenger = GlobalKey<ScaffoldMessengerState>();
  static void Function(String route)? openRoute;
  static String? _startedFor;

  static Future<bool> wants(String topic) async =>
      (await SharedPreferences.getInstance()).getBool('push.$topic') ?? true;

  static Future<void> setWants(String topic, bool on) async {
    (await SharedPreferences.getInstance()).setBool('push.$topic', on);
    if (!enabled) return;
    try {
      on ? await FirebaseMessaging.instance.subscribeToTopic(topic) : await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
    } catch (e) {
      debugPrint('Push topic $topic: $e');
    }
  }

  /// Call once the signed-in user is known.
  static Future<void> start({required String uid, required bool premium, required bool school}) async {
    if (!enabled || _startedFor == uid) return;
    _startedFor = uid;
    try {
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission();
      final token = await fm.getToken();
      if (token != null) {
        await FirebaseFirestore.instance.collection('users').doc(uid).collection('devices').doc(token).set({
          'token': token,
          'platform': defaultTargetPlatform.name,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      for (final t in [PushTopic.classes, PushTopic.news]) {
        if (await wants(t)) await fm.subscribeToTopic(t);
      }
      premium ? await fm.subscribeToTopic(PushTopic.premium) : await fm.unsubscribeFromTopic(PushTopic.premium);
      school ? await fm.subscribeToTopic(PushTopic.schools) : await fm.unsubscribeFromTopic(PushTopic.schools);

      FirebaseMessaging.onMessage.listen(_showInApp);
      FirebaseMessaging.onMessageOpenedApp.listen(_open);
      final first = await fm.getInitialMessage();
      if (first != null) _open(first);
    } catch (e) {
      debugPrint('Push start: $e');
    }
  }

  static void stop() => _startedFor = null;

  static void _open(RemoteMessage m) {
    final route = m.data['route'];
    if (route is String && route.startsWith('/')) openRoute?.call(route);
  }

  static void _showInApp(RemoteMessage m) {
    final n = m.notification;
    if (n == null) return;
    final route = m.data['route'];
    messenger.currentState?.showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Text([n.title, n.body].whereType<String>().join(' · ')),
      action: route is String && route.startsWith('/')
          ? SnackBarAction(label: 'OPEN', onPressed: () => openRoute?.call(route))
          : null,
    ));
  }
}
