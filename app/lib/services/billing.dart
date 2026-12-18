import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// R60/month subscription through Google Play and the App Store, managed by
/// RevenueCat. RevenueCat calls our `revenueCatWebhook` Cloud Function, which
/// sets `users/{uid}.premiumUntil`. The app trusts Firestore, not the device.
class Billing {
  static const entitlement = 'premium';

  /// R50 once-off unlock (a non-consumable product in the "unlock" offering).
  static const accessEntitlement = 'full_access';

  static const _androidKey = String.fromEnvironment('RC_ANDROID_KEY');
  static const _iosKey = String.fromEnvironment('RC_IOS_KEY');

  static bool _configured = false;

  static bool get available => !kIsWeb && (Platform.isAndroid ? _androidKey.isNotEmpty : _iosKey.isNotEmpty);

  static Future<void> init() async {
    if (_configured || !available) return;
    await Purchases.setLogLevel(kDebugMode ? LogLevel.debug : LogLevel.warn);
    await Purchases.configure(PurchasesConfiguration(Platform.isAndroid ? _androidKey : _iosKey));
    _configured = true;
  }

  /// Ties purchases to the Firebase uid so the webhook knows which user paid.
  static Future<void> identify(String uid) async {
    if (!_configured) return;
    await Purchases.logIn(uid);
  }

  static Future<void> reset() async {
    if (!_configured) return;
    await Purchases.logOut();
  }

  /// The monthly R60 package from the "default" offering.
  static Future<Package?> monthly() async {
    if (!_configured) return null;
    final offerings = await Purchases.getOfferings();
    return offerings.current?.monthly ?? offerings.current?.availablePackages.firstOrNull;
  }

  /// The R50 once-off unlock package.
  static Future<Package?> unlock() async {
    if (!_configured) return null;
    final offerings = await Purchases.getOfferings();
    final o = offerings.all['unlock'];
    return o?.lifetime ?? o?.availablePackages.firstOrNull;
  }

  /// Returns true if the purchase unlocked something.
  static Future<bool> buy(Package package) async {
    try {
      final info = await Purchases.purchasePackage(package);
      return info.entitlements.active.containsKey(entitlement) ||
          info.entitlements.active.containsKey(accessEntitlement);
    } on PlatformException catch (e) {
      if (PurchasesErrorHelper.getErrorCode(e) == PurchasesErrorCode.purchaseCancelledError) {
        return false;
      }
      rethrow;
    }
  }

  static Future<bool> restore() async {
    if (!_configured) return false;
    final info = await Purchases.restorePurchases();
    return info.entitlements.active.containsKey(entitlement) ||
        info.entitlements.active.containsKey(accessEntitlement);
  }
}
