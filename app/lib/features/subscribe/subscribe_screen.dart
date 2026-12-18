import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/providers.dart';
import '../../services/billing.dart';

class SubscribeScreen extends ConsumerStatefulWidget {
  const SubscribeScreen({super.key});

  @override
  ConsumerState<SubscribeScreen> createState() => _SubscribeScreenState();
}

class _SubscribeScreenState extends ConsumerState<SubscribeScreen> {
  Package? _package;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Billing.monthly().then((p) {
      if (mounted) setState(() {
        _package = p;
        _loading = false;
      });
    }).catchError((_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  Future<void> _buy() async {
    final p = _package;
    if (p == null) return;
    setState(() => _busy = true);
    try {
      final ok = await Billing.buy(p);
      if (ok && mounted) {
        showSnack(context, 'Welcome to premium! Unlocking everything…');
      }
    } on PlatformException catch (e) {
      if (mounted) showSnack(context, 'Payment did not go through: ${e.message}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    setState(() => _busy = true);
    try {
      final ok = await Billing.restore();
      if (mounted) showSnack(context, ok ? 'Subscription restored.' : 'No subscription found on this account.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider).valueOrNull;
    if (user?.isPremium ?? false) return _Active(until: user!.premiumUntil!);

    return Scaffold(
      appBar: const K53TopBar(title: 'Go premium'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        children: [
          Row(children: [
            const GuruPortrait(size: 84),
            const SizedBox(width: 12),
            Expanded(child: Text('EVERY LESSON. NO ADS. UNLIMITED TESTS.', style: K53Style.display(30))),
          ]),
          const SizedBox(height: 18),
          // Price styled like a number plate.
          Semantics(
            label: 'R60 per month',
            excludeSemantics: true,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: K53Style.card(color: K53Colors.yellow),
              child: Column(children: [
                Text(_package?.storeProduct.priceString ?? 'R60', style: K53Style.display(72)),
                const Text('PER MONTH · CANCEL ANY TIME',
                    style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5)),
              ]),
            ),
          ),
          const SizedBox(height: 18),
          for (final f in const [
            'All video lessons by the K53 Guru',
            'Unlimited mock tests and quizzes',
            'No ads, anywhere',
            'Download lessons for offline',
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                const Icon(Icons.check_circle, color: K53Colors.greenDark),
                const SizedBox(width: 10),
                Expanded(child: Text(f, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              ]),
            ),
          const SizedBox(height: 22),
          if (_loading)
            const Center(child: CircularProgressIndicator(color: K53Colors.ink))
          else if (_package == null && demoMode)
            K53Button(
              label: 'Subscribe for R60 (preview)',
              background: K53Colors.red,
              foreground: K53Colors.white,
              shadow: K53Colors.ink,
              onPressed: () => ref.read(repoProvider).updateUser(user?.uid ?? '', {
                'premiumUntil': DateTime.now().add(const Duration(days: 30)),
              }),
            )
          else if (_package == null)
            const Text('Subscriptions are not set up on this build yet.', textAlign: TextAlign.center)
          else
            K53Button(
              label: 'Subscribe for ${_package!.storeProduct.priceString}',
              busy: _busy,
              background: K53Colors.red,
              foreground: K53Colors.white,
              shadow: K53Colors.ink,
              onPressed: _buy,
            ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: _busy ? null : _restore,
              child: const Text('Restore purchase',
                  style: TextStyle(fontWeight: FontWeight.w800, color: K53Colors.ink)),
            ),
          ),
          const Text(
            'Billed monthly through Google Play or the App Store. Cancel in your store settings at least 24 hours before renewal.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: K53Colors.muted),
          ),
        ],
      ),
    );
  }
}

class _Active extends StatelessWidget {
  const _Active({required this.until});
  final DateTime until;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFE6F4EC),
        appBar: const K53TopBar(title: 'Premium'),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const GuruPortrait(size: 184),
            const SizedBox(height: 16),
            Text("YOU'RE PREMIUM", style: K53Style.display(48)),
            Text('Renews or ends on ${until.day}/${until.month}/${until.year}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            const Text('"One lesson a day and you\'ll walk into that test ready." The K53 Guru',
                textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 24),
            K53Button(
              label: 'Manage subscription',
              onPressed: () => launchUrl(
                Uri.parse(Theme.of(context).platform == TargetPlatform.iOS
                    ? 'https://apps.apple.com/account/subscriptions'
                    : 'https://play.google.com/store/account/subscriptions'),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ]),
        ),
      );
}

/// R50 once-off unlock, shown after sign-up until paid.
class UnlockScreen extends ConsumerStatefulWidget {
  const UnlockScreen({super.key});

  @override
  ConsumerState<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends ConsumerState<UnlockScreen> {
  Package? _package;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Billing.unlock().then((p) {
      if (mounted) {
        setState(() {
          _package = p;
          _loading = false;
        });
      }
    }).catchError((_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  Future<void> _buy() async {
    final user = ref.read(currentUserProvider).valueOrNull;
    setState(() => _busy = true);
    try {
      if (_package == null && demoMode) {
        await ref.read(repoProvider).updateUser(user?.uid ?? '', {'fullAccess': true});
      } else if (_package != null) {
        // The webhook sets fullAccess; the router opens the app when it lands.
        final ok = await Billing.buy(_package!);
        if (ok && mounted) showSnack(context, 'Thank you! Unlocking K53 Guru…');
      }
    } on PlatformException catch (e) {
      if (mounted) showSnack(context, 'Payment did not go through: ${e.message}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: K53Colors.yellow,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 32),
          children: [
            const Center(child: GuruPortrait(size: 150)),
            const SizedBox(height: 14),
            Text('UNLOCK K53 GURU', style: K53Style.display(46), textAlign: TextAlign.center),
            const Text('One payment. Yours to keep.',
                textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: K53Style.card(),
              child: Column(children: [
                Text(_package?.storeProduct.priceString ?? 'R50', style: K53Style.display(64)),
                const Text('ONCE-OFF', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2)),
              ]),
            ),
            const SizedBox(height: 16),
            for (final f in const [
              'All 14 K53 modules and the sign library',
              'Practice quizzes and 64-question mock tests',
              "Driver's test checklists",
              'Live classes with the Guru',
              'Vetted driving schools and lay-buy lesson packages',
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  const Icon(Icons.check_circle, color: K53Colors.ink),
                  const SizedBox(width: 10),
                  Expanded(child: Text(f, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                ]),
              ),
            const SizedBox(height: 8),
            const Text('Want every video and no ads? Add Premium for R60/month any time.',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 20),
            if (_loading)
              const Center(child: CircularProgressIndicator(color: K53Colors.ink))
            else if (_package == null && !demoMode)
              const Text('The unlock is not set up on this build yet.', textAlign: TextAlign.center)
            else
              K53Button(
                label: demoMode && _package == null ? 'Unlock for R50 (preview)' : 'Unlock for ${_package!.storeProduct.priceString}',
                busy: _busy,
                onPressed: _buy,
              ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: () async {
                  final ok = await Billing.restore();
                  if (context.mounted) showSnack(context, ok ? 'Purchase restored.' : 'No purchase found on this account.');
                },
                child: const Text('Restore purchase', style: TextStyle(fontWeight: FontWeight.w800, color: K53Colors.ink)),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: () => ref.read(repoProvider).signOut(),
                child: const Text('Log out', style: TextStyle(color: K53Colors.ink)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
