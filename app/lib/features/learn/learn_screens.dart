import 'dart:convert';

import 'package:chewie/chewie.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../services/ads.dart';
import '../../services/downloads.dart';
import '../../services/settings.dart';
import '../../services/speech.dart';
import '../classes/classes_screens.dart';
import '../tests/drivers_test_screen.dart';

/// All 14 modules: learner's (signs, rules, controls) and driver's (practical test).
class SyllabusScreen extends ConsumerWidget {
  const SyllabusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(progressProvider).valueOrNull ?? const {};
    return Scaffold(
      appBar: K53TopBar(
        title: 'Everything K53',
        subtitle: 'Every module has videos, notes and a quiz',
        actions: [
          SquareIconButton(
            icon: Icons.search,
            label: 'Search signs',
            color: K53Colors.yellow,
            onTap: () => context.push('/signs'),
          ),
        ],
      ),
      body: AsyncBody(
        value: ref.watch(modulesProvider),
        data: (modules) {
          Widget group(String title, String sub, Track t) {
            final list = modules.where((m) => m.track == t).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SectionTitle(title),
              Text(sub, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: K53Colors.muted)),
              const SizedBox(height: 8),
              for (final m in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ModuleRow(module: m, progress: progress[m.id]),
                ),
            ]);
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 32),
            children: [
              group("Learner's licence", 'Code 1 · 2 · 3', Track.learners),
              group("Driver's licence", 'Code A · B · EB · C1 · C · EC', Track.drivers),
            ],
          );
        },
      ),
    );
  }
}

class _ModuleRow extends StatelessWidget {
  const _ModuleRow({required this.module, this.progress});
  final Module module;
  final ModuleProgress? progress;

  @override
  Widget build(BuildContext context) {
    final best = progress?.bestQuiz;
    final drivers = module.track == Track.drivers;
    final (status, bg, fg) = best == null
        ? ('START', K53Colors.white, K53Colors.ink)
        : best >= 0.8
            ? ('${(best * 100).round()}%', K53Colors.greenDark, K53Colors.white)
            : ('${(best * 100).round()}%', K53Colors.yellow, K53Colors.ink);
    return K53Card(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      radius: 12,
      semanticLabel: 'Module ${module.order}, ${module.title}, ${best == null ? 'not started' : 'best quiz $status'}',
      onTap: () => context.push('/module/${module.id}'),
      child: Row(children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: drivers ? K53Colors.red : K53Colors.yellow,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: K53Colors.ink, width: 2),
          ),
          child: Text('${module.order}',
              style: K53Style.display(20, color: drivers ? K53Colors.white : K53Colors.ink)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(module.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            Text(module.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: K53Colors.muted)),
          ]),
        ),
        Tag(status, color: bg, textColor: fg),
      ]),
    );
  }
}

class ModuleScreen extends ConsumerWidget {
  const ModuleScreen({super.key, required this.moduleId});
  final String moduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final module = ref.watch(moduleProvider(moduleId));
    final done = ref.watch(progressProvider).valueOrNull?[moduleId]?.lessonsDone ?? const {};
    final premium = ref.watch(isPremiumProvider);
    if (module == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: K53Colors.ink)));
    }
    final checklists = module.track == Track.drivers ? checklistsForModule(module.id) : const <Checklist>[];

    return Scaffold(
      appBar: K53TopBar(title: module.title, subtitle: 'Module ${module.order}'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        children: [
          Text(module.subtitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SectionTitle('Lessons'),
          AsyncBody(
            value: ref.watch(lessonsProvider(moduleId)),
            data: (lessons) => lessons.isEmpty
                ? const Text('Lessons for this module are coming soon.')
                : Column(children: [
                    for (final l in lessons)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: K53Card(
                          padding: const EdgeInsets.all(12),
                          semanticLabel:
                              '${l.title}, ${l.duration}${done.contains(l.id) ? ', watched' : ''}${!l.free && !premium ? ', subscribers only' : ''}',
                          onTap: () => context.push('/lesson/${l.id}'),
                          child: Row(children: [
                            Icon(
                              done.contains(l.id)
                                  ? Icons.check_circle
                                  : (!l.free && !premium ? Icons.lock : Icons.play_circle_fill),
                              color: done.contains(l.id) ? K53Colors.greenDark : K53Colors.ink,
                              size: 30,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Text(l.title, style: const TextStyle(fontWeight: FontWeight.w800))),
                            if (l.free) const Tag('FREE'),
                            const SizedBox(width: 8),
                            Text(l.duration, style: const TextStyle(fontWeight: FontWeight.w700)),
                          ]),
                        ),
                      ),
                  ]),
          ),
          if (checklists.isNotEmpty) ...[
            const SectionTitle('Practise it'),
            for (final c in checklists)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: K53Card(
                  semanticLabel: '${c.title} checklist',
                  onTap: () => context.push('/drivers/checklist/${c.id}'),
                  child: Row(children: [
                    const Icon(Icons.checklist),
                    const SizedBox(width: 12),
                    Expanded(child: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w800))),
                    const Icon(Icons.chevron_right),
                  ]),
                ),
              ),
          ],
          const SizedBox(height: 16),
          K53Button(
            label: 'Take the module quiz',
            icon: Icons.quiz,
            background: K53Colors.red,
            foreground: K53Colors.white,
            shadow: K53Colors.ink,
            onPressed: () => context.push('/quiz?module=$moduleId'),
          ),
        ],
      ),
    );
  }
}

class LessonScreen extends ConsumerWidget {
  const LessonScreen({super.key, required this.lessonId});
  final String lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lessons = ref.watch(lessonsProvider(null));
    final premium = ref.watch(isPremiumProvider);
    return Scaffold(
      appBar: const K53TopBar(title: 'Lesson'),
      body: AsyncBody(
        value: lessons,
        data: (all) {
          final lesson = all.where((l) => l.id == lessonId).firstOrNull;
          if (lesson == null) return const Center(child: Text('This lesson is not available.'));
          final locked = !lesson.free && !premium;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: locked ? const _LockedVideo() : _Player(lesson: lesson),
                ),
              ),
              const SizedBox(height: 14),
              Text(lesson.title.toUpperCase(), style: K53Style.display(32)),
              const SizedBox(height: 6),
              Row(children: [
                const GuruPortrait(size: 44),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('The K53 Guru · Your K53 instructor',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                Text(lesson.duration, style: const TextStyle(fontWeight: FontWeight.w800)),
              ]),
              if (lesson.notes.isNotEmpty) ...[
                SectionTitle('Notes',
                    action: 'Read aloud',
                    onAction: () => Speech.say(lesson.notes, ref.read(currentUserProvider).valueOrNull?.language)),
                Text(lesson.notes, style: const TextStyle(fontSize: 16, height: 1.45)),
              ],
              const SizedBox(height: 20),
              if (!locked && Downloads.supported && !demoMode) ...[
                _DownloadButton(lesson: lesson, premium: premium),
                const SizedBox(height: 12),
              ],
              if (!locked)
                K53Button(
                  label: 'Mark as watched',
                  icon: Icons.check,
                  onPressed: () async {
                    final uid = ref.read(authProvider).valueOrNull;
                    if (uid == null) return;
                    await ref.read(repoProvider).markLessonDone(uid, lesson);
                    if (context.mounted) showSnack(context, 'Nice! Lesson done.');
                  },
                ),
              const SizedBox(height: 12),
              const FreeUserBanner(),
            ],
          );
        },
      ),
    );
  }
}

/// Save the lesson on the phone (premium) to watch without data.
class _DownloadButton extends ConsumerStatefulWidget {
  const _DownloadButton({required this.lesson, required this.premium});
  final Lesson lesson;
  final bool premium;

  @override
  ConsumerState<_DownloadButton> createState() => _DownloadButtonState();
}

class _DownloadButtonState extends ConsumerState<_DownloadButton> {
  bool? _saved;
  double? _progress;

  @override
  void initState() {
    super.initState();
    Downloads.fileFor(widget.lesson.id).then((f) {
      if (mounted) setState(() => _saved = f != null);
    });
  }

  Future<void> _download() async {
    setState(() => _progress = 0);
    try {
      final url = await ref.read(repoProvider).videoUrl(widget.lesson.videoPath);
      await Downloads.download(
        lessonId: widget.lesson.id,
        title: widget.lesson.title,
        url: url,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      ref.invalidate(downloadsProvider);
      if (mounted) {
        setState(() {
          _saved = true;
          _progress = null;
        });
        showSnack(context, 'Saved. You can watch this lesson without data.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _progress = null);
        showSnack(context, 'Download did not finish. Check your connection and try again.');
      }
    }
  }

  Future<void> _remove() async {
    await Downloads.remove(widget.lesson.id);
    ref.invalidate(downloadsProvider);
    if (mounted) setState(() => _saved = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_saved == null) return const SizedBox.shrink();
    if (!widget.premium) {
      return OutlinedButton.icon(
        onPressed: () => context.push('/subscribe'),
        icon: const Icon(Icons.download_for_offline_outlined),
        label: const Text('Premium: save lessons to watch offline'),
      );
    }
    if (_progress != null) {
      final p = _progress!;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(p < 0 ? 'Saving to your phone…' : 'Saving to your phone… ${(p * 100).round()}%',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: p < 0 ? null : p),
      ]);
    }
    return _saved!
        ? OutlinedButton.icon(
            onPressed: _remove,
            icon: const Icon(Icons.offline_pin),
            label: const Text('Saved on this phone · Remove'),
          )
        : OutlinedButton.icon(
            onPressed: _download,
            icon: const Icon(Icons.download),
            label: const Text('Save to watch offline'),
          );
  }
}

/// Lessons saved on this phone.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(downloadsProvider);
    return Scaffold(
      appBar: const K53TopBar(title: 'Offline lessons'),
      body: AsyncBody(
        value: list,
        data: (items) => items.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No lessons saved yet. Open a lesson and tap "Save to watch offline".',
                    style: TextStyle(fontSize: 16)),
              )
            : ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  for (final d in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: K53Card(
                        onTap: () => context.push('/lesson/${d.id}'),
                        child: Row(children: [
                          const Icon(Icons.offline_pin),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(d.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                              Text(d.size, style: const TextStyle(color: K53Colors.muted)),
                            ]),
                          ),
                          IconButton(
                            tooltip: 'Remove',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              await Downloads.remove(d.id);
                              ref.invalidate(downloadsProvider);
                            },
                          ),
                        ]),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _LockedVideo extends StatelessWidget {
  const _LockedVideo();

  @override
  Widget build(BuildContext context) => Container(
        color: K53Colors.asphalt,
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.lock, color: K53Colors.yellow, size: 40),
          const SizedBox(height: 8),
          const Text('This lesson is for subscribers',
              style: TextStyle(color: K53Colors.white, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          SizedBox(
            width: 220,
            child: K53Button(label: 'Unlock for R60', onPressed: () => context.push('/subscribe')),
          ),
        ]),
      );
}

class _Player extends ConsumerStatefulWidget {
  const _Player({required this.lesson});
  final Lesson lesson;

  @override
  ConsumerState<_Player> createState() => _PlayerState();
}

class _PlayerState extends ConsumerState<_Player> {
  VideoPlayerController? _video;
  ChewieController? _chewie;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<ClosedCaptionFile> _captions(String lang) async {
    final ref = FirebaseStorage.instance.ref('captions/${widget.lesson.id}_$lang.vtt');
    final bytes = await ref.getData(512 * 1024);
    return WebVTTCaptionFile(utf8.decode(bytes ?? const <int>[]));
  }

  Future<void> _init() async {
    try {
      final settings = ref.read(accessSettingsProvider);
      final lang = ref.read(currentUserProvider).valueOrNull?.language ?? 'en';
      final local = demoMode ? null : await Downloads.fileFor(widget.lesson.id);
      final captions = settings.captions && !demoMode && local == null ? _captions(lang) : null;
      final VideoPlayerController video;
      if (local != null) {
        video = VideoPlayerController.file(local, closedCaptionFile: captions);
      } else {
        final url = await ref.read(repoProvider).videoUrl(widget.lesson.videoPath);
        video = VideoPlayerController.networkUrl(Uri.parse(url), closedCaptionFile: captions);
      }
      await video.initialize();
      if (!mounted) {
        await video.dispose();
        return;
      }
      setState(() {
        _video = video;
        _chewie = ChewieController(
          videoPlayerController: video,
          autoPlay: true,
          showOptions: true,
          allowPlaybackSpeedChanging: true,
        );
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load the video. Check your connection.');
    }
  }

  @override
  void dispose() {
    _chewie?.dispose();
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return ColoredBox(
        color: K53Colors.asphalt,
        child: Center(child: Text(_error!, style: const TextStyle(color: K53Colors.white))),
      );
    }
    if (_chewie == null) {
      return const ColoredBox(
        color: K53Colors.asphalt,
        child: Center(child: CircularProgressIndicator(color: K53Colors.yellow)),
      );
    }
    return Chewie(controller: _chewie!);
  }
}

/// Learn tab: live classes (Teams-style) and the video library.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  int _tab = 0; // 0 classes, 1 videos
  String _q = '';
  LessonKind _kind = LessonKind.full;
  String? _module;

  @override
  Widget build(BuildContext context) {
    final premium = ref.watch(isPremiumProvider);
    final modules = ref.watch(modulesProvider).valueOrNull ?? const <Module>[];
    final progress = ref.watch(progressProvider).valueOrNull ?? const {};
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('LEARN', style: K53Style.display(44)),
              const Spacer(),
              TextButton(
                onPressed: () => context.push('/syllabus'),
                child: const Text('All 14 K53 modules',
                    style: TextStyle(fontWeight: FontWeight.w800, color: K53Colors.blue)),
              ),
            ]),
            const SizedBox(height: 8),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, icon: Icon(Icons.groups), label: Text('LIVE CLASSES')),
                ButtonSegment(value: 1, icon: Icon(Icons.play_circle), label: Text('VIDEOS')),
              ],
              selected: {_tab},
              onSelectionChanged: (v) => setState(() => _tab = v.first),
            ),
            const SizedBox(height: 12),
            if (_tab == 0)
              const ClassesView()
            else
              AsyncBody(
                value: ref.watch(lessonsProvider(null)),
                data: (all) {
                  // Keep going: the next unwatched lesson in modules already started.
                  final next = <Lesson>[];
                  for (final m in modules) {
                    final done = progress[m.id]?.lessonsDone ?? const <String>{};
                    if (done.isEmpty) continue;
                    final n = all.where((l) => l.moduleId == m.id && !done.contains(l.id)).firstOrNull;
                    if (n != null) next.add(n);
                  }
                  final list = all
                      .where((l) =>
                          l.kind == _kind &&
                          (_module == null || l.moduleId == _module) &&
                          (_q.isEmpty || l.title.toLowerCase().contains(_q)))
                      .toList();
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search: parallel parking, stop signs…',
                      ),
                      onChanged: (v) => setState(() => _q = v.toLowerCase()),
                    ),
                    if (next.isNotEmpty && _q.isEmpty) ...[
                      const SectionTitle('Keep going'),
                      SizedBox(
                        height: 120,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: next.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 10),
                          itemBuilder: (_, i) => SizedBox(
                            width: 200,
                            child: K53Card(
                              color: K53Colors.asphalt,
                              padding: const EdgeInsets.all(10),
                              semanticLabel: 'Continue: ${next[i].title}',
                              onTap: () => context.push('/lesson/${next[i].id}'),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                const Icon(Icons.play_circle_fill, color: K53Colors.yellow, size: 28),
                                const Spacer(),
                                Text(next[i].title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w800)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SegmentedButton<LessonKind>(
                      segments: const [
                        ButtonSegment(value: LessonKind.full, label: Text('FULL LESSONS')),
                        ButtonSegment(value: LessonKind.clip, label: Text('QUICK CLIPS')),
                      ],
                      selected: {_kind},
                      onSelectionChanged: (v) => setState(() => _kind = v.first),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 40,
                      child: ListView(scrollDirection: Axis.horizontal, children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: const Text('All topics'),
                            selected: _module == null,
                            selectedColor: K53Colors.yellow,
                            onSelected: (_) => setState(() => _module = null),
                          ),
                        ),
                        for (final m in modules)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(m.title),
                              selected: _module == m.id,
                              selectedColor: K53Colors.yellow,
                              onSelected: (_) => setState(() => _module = m.id),
                            ),
                          ),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    if (list.isEmpty)
                      const Padding(padding: EdgeInsets.all(24), child: Text('No lessons found.')),
                    for (final l in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: K53Card(
                          padding: const EdgeInsets.all(10),
                          semanticLabel:
                              '${l.title}, ${l.duration}${!l.free && !premium ? ', subscribers only' : ''}',
                          onTap: () => context.push('/lesson/${l.id}'),
                          child: Row(children: [
                            Container(
                              width: 96,
                              height: 60,
                              decoration: BoxDecoration(
                                color: K53Colors.asphalt,
                                borderRadius: BorderRadius.circular(10),
                                image: l.thumbUrl == null
                                    ? null
                                    : DecorationImage(image: NetworkImage(l.thumbUrl!), fit: BoxFit.cover),
                              ),
                              child: Icon(!l.free && !premium ? Icons.lock : Icons.play_arrow, color: K53Colors.yellow),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(l.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                                const SizedBox(height: 4),
                                Row(children: [
                                  Text(l.duration, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  if (l.free) ...[const SizedBox(width: 8), const Tag('FREE')],
                                ]),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                  ]);
                },
              ),
          ],
        ),
      ),
    );
  }
}
