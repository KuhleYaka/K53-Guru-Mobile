import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../services/ads.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider).valueOrNull;
    final best = ref.watch(sectionBestProvider).valueOrNull ?? const {};
    final modules = ref.watch(modulesProvider).valueOrNull ?? const <Module>[];
    final progress = ref.watch(progressProvider).valueOrNull ?? const {};
    final clips = (ref.watch(lessonsProvider(null)).valueOrNull ?? const <Lesson>[])
        .where((l) => l.kind == LessonKind.clip)
        .take(8)
        .toList();

    // Next module = first learner's module without a passing quiz.
    final next = modules.where((m) => (progress[m.id]?.bestQuiz ?? 0) < 0.8).firstOrNull;
    final daysLeft = user?.goalDate?.difference(DateTime.now()).inDays;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
          children: [
            Row(children: [
              const K53Logo(size: 44),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('K53 GURU', style: K53Style.display(28)),
                  const Text('LEARN · PRACTISE · PASS',
                      style: TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.6, color: K53Colors.muted)),
                ]),
              ),
              if (user?.isAdmin ?? false)
                SquareIconButton(
                    icon: Icons.video_call, label: 'Creator Studio', onTap: () => context.push('/admin')),
            ]),
            const SizedBox(height: 16),
            K53Card(
              color: K53Colors.asphalt,
              semanticLabel: next == null ? 'Open syllabus' : 'Continue ${next.title}',
              onTap: () => next == null ? context.push('/syllabus') : context.push('/module/${next.id}'),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Sawubona, ${_firstName(user?.name)}',
                        style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(next == null ? 'ALL MODULES DONE. BOOK YOUR TEST!' : 'CONTINUE: ${next.title}',
                        style: K53Style.display(30, color: K53Colors.yellow)),
                    if (daysLeft != null && daysLeft >= 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Tag('$daysLeft DAYS TO YOUR TEST', color: K53Colors.yellow, textColor: K53Colors.ink),
                      ),
                    if (user?.goalDate == null)
                      TextButton(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        onPressed: () => context.push('/goal'),
                        child: const Text('Set your test date',
                            style: TextStyle(color: K53Colors.white, decoration: TextDecoration.underline)),
                      ),
                  ]),
                ),
                const GuruPortrait(size: 92),
              ]),
            ),
            const _LiveClassBanner(),
            SectionTitle('Test readiness', action: 'Practise', onAction: () => context.go('/tests')),
            K53Card(
              child: Column(children: [
                for (final s in TestSection.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(s.label, style: const TextStyle(fontWeight: FontWeight.w800))),
                        Text('${((best[s] ?? 0) * 100).round()}%',
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                      ]),
                      const SizedBox(height: 4),
                      K53Progress(best[s] ?? 0, label: s.label),
                    ]),
                  ),
              ]),
            ),
            const SectionTitle('Everything K53'),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.6,
              children: [
                _Quick(Icons.map, '14 modules', () => context.push('/syllabus')),
                _Quick(Icons.signpost, 'Sign library', () => context.push('/signs')),
                _Quick(Icons.timer, 'Mock test', () => context.push('/quiz?mode=mock'), color: K53Colors.red, dark: true),
                _Quick(Icons.directions_car, "Driver's test", () => context.push('/drivers')),
              ],
            ),
            if (clips.isNotEmpty) ...[
              SectionTitle('Quick clips from the Guru', action: 'All', onAction: () => context.go('/videos')),
              SizedBox(
                height: 150,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: clips.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => SizedBox(
                    width: 112,
                    child: K53Card(
                      color: K53Colors.asphalt,
                      padding: const EdgeInsets.all(10),
                      semanticLabel: '${clips[i].title}, ${clips[i].duration}',
                      onTap: () => context.push('/lesson/${clips[i].id}'),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Icon(Icons.play_circle_fill, color: K53Colors.yellow, size: 30),
                        const Spacer(),
                        Text(clips[i].title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ),
                ),
              ),
            ],
            if (!(user?.isPremium ?? false)) ...[
              const SizedBox(height: 18),
              K53Card(
                color: K53Colors.yellow,
                semanticLabel: 'Go premium for R60 a month',
                onTap: () => context.push('/subscribe'),
                child: Row(children: [
                  Expanded(
                    child: Text('NO ADS + EVERY LESSON FOR R60/MONTH', style: K53Style.display(24)),
                  ),
                  const Icon(Icons.chevron_right, size: 30),
                ]),
              ),
              const SizedBox(height: 12),
              const FreeUserBanner(),
            ],
          ],
        ),
      ),
    );
  }
}

class _Quick extends StatelessWidget {
  const _Quick(this.icon, this.label, this.onTap, {this.color = K53Colors.white, this.dark = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;
  final bool dark;

  @override
  Widget build(BuildContext context) => K53Card(
        color: color,
        semanticLabel: label,
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 28, color: dark ? K53Colors.white : K53Colors.ink),
          const Spacer(),
          Text(label.toUpperCase(), style: K53Style.display(22, color: dark ? K53Colors.white : K53Colors.ink)),
        ]),
      );
}

/// Shows the live class (or the next one) on Home.
class _LiveClassBanner extends ConsumerWidget {
  const _LiveClassBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classes = ref.watch(classesProvider).valueOrNull ?? const <ClassSession>[];
    final live = classes.where((c) => c.isLive).firstOrNull;
    final next = live ?? classes.where((c) => c.status == ClassStatus.scheduled).firstOrNull;
    if (next == null) return const SizedBox.shrink();
    final d = next.startAt;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: K53Card(
        color: live != null ? K53Colors.red : K53Colors.white,
        semanticLabel: live != null ? 'Live class now: ${next.title}' : 'Next live class: ${next.title}',
        onTap: () => context.push('/class/${next.id}'),
        child: Row(children: [
          Icon(Icons.groups, size: 34, color: live != null ? K53Colors.white : K53Colors.ink),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(live != null ? '● LIVE CLASS NOW' : 'NEXT LIVE CLASS',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                      color: live != null ? K53Colors.white : K53Colors.muted)),
              Text(next.title,
                  style: TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 16, color: live != null ? K53Colors.white : K53Colors.ink)),
              if (live == null)
                Text('${d.day}/${d.month} at ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
          Text(live != null ? 'JOIN' : 'VIEW',
              style: K53Style.display(22, color: live != null ? K53Colors.white : K53Colors.ink)),
        ]),
      ),
    );
  }
}

/// "Thabo Mokoena" -> "Thabo"; names like "The K53 Guru" are kept whole.
String _firstName(String? name) {
  final n = (name ?? '').trim();
  if (n.isEmpty) return 'learner';
  final first = n.split(' ').first;
  return first.toLowerCase() == 'the' ? n : first;
}
