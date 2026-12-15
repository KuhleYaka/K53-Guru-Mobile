import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../data/providers.dart';

/// AdMob for free users only. Subscribers never load an ad.
/// Real unit ids are passed with --dart-define; Google's test ids are the fallback.
abstract final class Ads {
  static const _bannerAndroid = String.fromEnvironment('ADMOB_BANNER_ANDROID',
      defaultValue: 'ca-app-pub-3940256099942544/6300978111');
  static const _bannerIos = String.fromEnvironment('ADMOB_BANNER_IOS',
      defaultValue: 'ca-app-pub-3940256099942544/2934735716');
  static const _interAndroid = String.fromEnvironment('ADMOB_INTER_ANDROID',
      defaultValue: 'ca-app-pub-3940256099942544/1033173712');
  static const _interIos = String.fromEnvironment('ADMOB_INTER_IOS',
      defaultValue: 'ca-app-pub-3940256099942544/4411468910');

  static String get bannerId => Platform.isAndroid ? _bannerAndroid : _bannerIos;
  static String get interstitialId => Platform.isAndroid ? _interAndroid : _interIos;

  static Future<void> init() => MobileAds.instance.initialize();

  /// Shown after a finished test, never in the middle of one.
  static Future<void> showInterstitial() async {
    await InterstitialAd.load(
      adUnitId: interstitialId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) => ad.dispose(),
            onAdFailedToShowFullScreenContent: (ad, _) => ad.dispose(),
          );
          ad.show();
        },
        onAdFailedToLoad: (_) {},
      ),
    );
  }
}

/// A banner that only appears for free users.
class FreeUserBanner extends ConsumerStatefulWidget {
  const FreeUserBanner({super.key});

  @override
  ConsumerState<FreeUserBanner> createState() => _FreeUserBannerState();
}

class _FreeUserBannerState extends ConsumerState<FreeUserBanner> {
  BannerAd? _ad;
  bool _loaded = false;

  void _load() {
    if (_ad != null) return;
    _ad = BannerAd(
      adUnitId: Ads.bannerId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          _ad = null;
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final premium = ref.watch(isPremiumProvider);
    if (premium || kIsWeb) return const SizedBox.shrink();
    _load();
    if (!_loaded || _ad == null) return const SizedBox(height: 50);
    return Semantics(
      label: 'Advertisement',
      child: SizedBox(height: 50, child: AdWidget(ad: _ad!)),
    );
  }
}
