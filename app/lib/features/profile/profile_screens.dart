import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../services/settings.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider).valueOrNull;
    final progress = ref.watch(progressProvider).valueOrNull ?? const {};
    final modules = ref.watch(modulesProvider).valueOrNull ?? const <Module>[];
    final bookings = ref.watch(myBookingsProvider).valueOrNull ?? const <Booking>[];
    final plans = ref.watch(myPlansProvider).valueOrNull ?? const <LaybyPlan>[];
    final passed = modules.where((m) => (progress[m.id]?.bestQuiz ?? 0) >= 0.8).length;
    final watched = progress.values.fold<int>(0, (a, p) => a + p.lessonsDone.length);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
          children: [
            Text('ME', style: K53Style.display(44)),
            const SizedBox(height: 10),
            // Learner card styled like a licence card.
            K53Card(
              color: K53Colors.yellow,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('K53 GURU LEARNER CARD', style: K53Style.display(18)),
                  const Spacer(),
                  if (user?.isPremium ?? false) const Tag('PREMIUM'),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Container(
                    width: 64,
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: K53Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: K53Colors.ink, width: 2.5),
                    ),
                    child: Text(
                      (user?.name.isNotEmpty ?? false) ? user!.name[0].toUpperCase() : '?',
                      style: K53Style.display(40),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(user?.name ?? '', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                      Text('Code ${user?.licenceCode ?? '-'} learner', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  _Stat('$passed/${modules.length}', 'modules passed'),
                  _Stat('$watched', 'lessons watched'),
                  _Stat('${bookings.length}', 'bookings'),
                ]),
              ]),
            ),
            if (bookings.isNotEmpty) ...[
              const SectionTitle('My bookings'),
              for (final b in bookings.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: K53Card(
                    child: Row(children: [
                      Expanded(child: Text(b.schoolName, style: const TextStyle(fontWeight: FontWeight.w800))),
                      Tag(b.status.name.toUpperCase()),
                    ]),
                  ),
                ),
            ],
            if (plans.isNotEmpty) ...[
              const SectionTitle('Payment plans'),
              for (final p in plans)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: K53Card(
                    semanticLabel: '${p.packageName} at ${p.schoolName}: R${p.paidZar} of R${p.totalZar} paid',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(p.packageName, style: const TextStyle(fontWeight: FontWeight.w900))),
                        Tag(p.status == PlanStatus.paid ? 'PAID UP' : 'LAY-BUY',
                            color: p.status == PlanStatus.paid ? K53Colors.greenDark : K53Colors.ink,
                            textColor: p.status == PlanStatus.paid ? K53Colors.white : K53Colors.yellow),
                      ]),
                      Text(p.schoolName, style: const TextStyle(color: K53Colors.muted)),
                      const SizedBox(height: 6),
                      K53Progress(p.progress, label: 'Paid'),
                      const SizedBox(height: 4),
                      Text(
                        p.status == PlanStatus.paid
                            ? 'R${p.totalZar} paid. Your lessons are ready to book.'
                            : 'R${p.paidZar} of R${p.totalZar} paid · R${p.instalmentZar}/month · R${p.remainingZar} to go',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ]),
                  ),
                ),
            ],
            const SectionTitle('Settings'),
            K53Card(
              padding: EdgeInsets.zero,
              child: Column(children: [
                _Link(user?.isPremium ?? false ? 'My subscription' : 'Go premium · R60/month', () => context.push('/subscribe')),
                _Link('Change licence code or test date', () => context.push('/goal')),
                if (!kIsWeb) _Link('Offline lessons (saved on this phone)', () => context.push('/downloads')),
                _Link('Notifications', () => context.push('/notifications')),
                _Link('Accessibility, language and data', () => context.push('/access')),
                if (user?.role == UserRole.school)
                  _Link('School mode: my bookings', () => context.push('/school-mode'))
                else
                  _Link('Own a driving school? List it', () => context.push('/school-mode')),
                if (user?.isAdmin ?? false) _Link('Creator Studio', () => context.push('/admin')),
                _Link('Log out', () => ref.read(repoProvider).signOut(), danger: true, last: true),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: K53Style.display(28)),
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.onTap, {this.danger = false, this.last = false});
  final String label;
  final VoidCallback onTap;
  final bool danger;
  final bool last;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            border: last ? null : const Border(bottom: BorderSide(color: K53Colors.ink, width: 2)),
          ),
          child: Row(children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: danger ? K53Colors.redDark : K53Colors.ink)),
            ),
            if (!danger) const Icon(Icons.chevron_right),
          ]),
        ),
      );
}

const appLanguages = {
  'en': 'English',
  'zu': 'isiZulu',
  'xh': 'isiXhosa',
  'af': 'Afrikaans',
  'st': 'Sesotho',
  'tn': 'Setswana',
};

class AccessScreen extends ConsumerWidget {
  const AccessScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(accessSettingsProvider);
    final n = ref.read(accessSettingsProvider.notifier);
    final user = ref.watch(currentUserProvider).valueOrNull;

    Widget toggle(String title, String sub, bool value, AccessSettings Function(bool) next) => SwitchListTile(
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(sub),
          value: value,
          onChanged: (v) => n.update(next(v)),
        );

    return Scaffold(
      appBar: const K53TopBar(title: 'Learn your way', subtitle: 'Accessibility, language and data'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
        children: [
          const SectionTitle('Language'),
          const Text('Used for captions, read-aloud and lesson notes where available.',
              style: TextStyle(color: K53Colors.muted)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in appLanguages.entries)
              ChoiceChip(
                label: Text(e.value, style: const TextStyle(fontWeight: FontWeight.w800)),
                selected: (user?.language ?? 'en') == e.key,
                selectedColor: K53Colors.yellow,
                side: const BorderSide(color: K53Colors.ink, width: 2),
                onSelected: (_) {
                  if (user != null) ref.read(repoProvider).updateUser(user.uid, {'language': e.key});
                },
              ),
          ]),
          const SectionTitle('See and hear'),
          K53Card(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              ListTile(
                title: const Text('Text size', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Slider(
                  value: s.textScale,
                  min: 1.0,
                  max: 1.6,
                  divisions: 6,
                  label: '${(s.textScale * 100).round()}%',
                  onChanged: (v) => n.update(s.copyWith(textScale: v)),
                ),
              ),
              toggle('Read questions aloud', 'Every test question and answer', s.readAloud,
                  (v) => s.copyWith(readAloud: v)),
              toggle('Captions on all videos', 'In your chosen language', s.captions, (v) => s.copyWith(captions: v)),
              toggle('High contrast', 'Bolder lines and plain white background', s.highContrast,
                  (v) => s.copyWith(highContrast: v)),
              toggle('Colour-blind friendly answers', 'Ticks and crosses, not only colours', s.colourBlindMarks,
                  (v) => s.copyWith(colourBlindMarks: v)),
              toggle('Reduce motion', 'No animations', s.reduceMotion, (v) => s.copyWith(reduceMotion: v)),
            ]),
          ),
          const SectionTitle('Data and offline'),
          K53Card(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              toggle('Keep course offline', 'Notes, signs and tests stay on your phone', s.offline,
                  (v) => s.copyWith(offline: v)),
              toggle('Data saver', 'Lower video quality on mobile data', s.dataSaver, (v) => s.copyWith(dataSaver: v)),
            ]),
          ),
        ],
      ),
    );
  }
}
