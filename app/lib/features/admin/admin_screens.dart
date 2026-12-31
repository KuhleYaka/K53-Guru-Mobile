import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../school_mode/school_mode_screen.dart' show schoolDocKinds;
import '../schools/schools_screens.dart' show SchoolsMap;
import 'question_csv.dart';

/// Only the owner (role: admin) gets in. Firestore and Storage rules enforce it too.
class _AdminGate extends ConsumerWidget {
  const _AdminGate({required this.title, required this.child, this.subtitle});
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider).valueOrNull;
    return Scaffold(
      appBar: K53TopBar(title: title, subtitle: subtitle),
      body: user == null
          ? const Center(child: CircularProgressIndicator(color: K53Colors.ink))
          : user.isAdmin
              ? child
              : const Center(child: Text('Creator Studio is for the K53 Guru team only.')),
    );
  }
}

final adminStatsProvider = FutureProvider.autoDispose<Map<String, int>>((ref) => ref.watch(repoProvider).adminStats());

class AdminHomeScreen extends ConsumerWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider).valueOrNull;
    return _AdminGate(
      title: 'Creator Studio',
      subtitle: 'Molo, ${user?.name ?? 'Guru'}',
      child: RefreshIndicator(
        onRefresh: () => ref.refresh(adminStatsProvider.future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            AsyncBody(
              value: ref.watch(adminStatsProvider),
              data: (s) => GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.5,
                children: [
                  _StatTile('${s['learners']}', 'Learners'),
                  _StatTile('${s['subscribers']}', 'Paying subscribers', color: K53Colors.yellow),
                  _StatTile('${s['pendingSchools']}', 'Schools to vet', color: K53Colors.red, dark: true),
                  _StatTile('${s['bookingsThisMonth']}', 'Bookings this month'),
                ],
              ),
            ),
            const SectionTitle('Manage'),
            _Action(Icons.video_call, 'Upload a lesson', 'Video, notes, module, free or premium',
                () => context.push('/admin/upload')),
            _Action(Icons.quiz, 'Question bank', 'Add and edit test questions', () => context.push('/admin/questions')),
            _Action(Icons.verified, 'Vet driving schools', 'Approve or reject listings', () => context.push('/admin/vetting')),
            _Action(Icons.payments, 'School payouts', 'What each school is owed, by month', () => context.push('/admin/payouts')),
            _Action(Icons.campaign, 'Send a notification', 'Push a message to learners or schools', () => context.push('/admin/announce')),
            _Action(Icons.event, 'Schedule a live class', 'Learners get a notification', () => context.push('/classes/new')),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile(this.value, this.label, {this.color = K53Colors.white, this.dark = false});
  final String value;
  final String label;
  final Color color;
  final bool dark;

  @override
  Widget build(BuildContext context) => K53Card(
        color: color,
        semanticLabel: '$label: $value',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(value, style: K53Style.display(40, color: dark ? K53Colors.white : K53Colors.ink)),
          Text(label,
              style: TextStyle(fontWeight: FontWeight.w800, color: dark ? K53Colors.white : K53Colors.ink)),
        ]),
      );
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.title, this.sub, this.onTap);
  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: K53Card(
          semanticLabel: title,
          onTap: onTap,
          child: Row(children: [
            Icon(icon, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                Text(sub, style: const TextStyle(color: K53Colors.muted)),
              ]),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      );
}

class AdminUploadScreen extends ConsumerStatefulWidget {
  const AdminUploadScreen({super.key});

  @override
  ConsumerState<AdminUploadScreen> createState() => _AdminUploadScreenState();
}

class _AdminUploadScreenState extends ConsumerState<AdminUploadScreen> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  File? _file;
  int _durationSec = 0;
  String? _moduleId;
  bool _free = false;
  LessonKind _kind = LessonKind.full;
  double? _progress;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final r = await FilePicker.pickFile(type: FileType.video);
    final path = r?.path;
    if (path == null) return;
    final file = File(path);
    // Read the length so learners see it on the lesson card.
    final probe = VideoPlayerController.file(file);
    await probe.initialize();
    final secs = probe.value.duration.inSeconds;
    await probe.dispose();
    setState(() {
      _file = file;
      _durationSec = secs;
    });
  }

  Future<void> _upload() async {
    final file = _file;
    if (file == null || _moduleId == null || _title.text.trim().isEmpty) {
      showSnack(context, 'Pick a video, a module and a title.');
      return;
    }
    final repo = ref.read(repoProvider);
    final id = repo.newLessonId();
    final task = repo.uploadVideo(file, id);
    setState(() => _progress = 0);
    task.snapshotEvents.listen((s) {
      if (s.totalBytes > 0 && mounted) setState(() => _progress = s.bytesTransferred / s.totalBytes);
    });
    try {
      final snap = await task;
      if (snap.state != TaskState.success) throw Exception('Upload did not finish');
      final existing = ref.read(lessonsProvider(_moduleId)).valueOrNull ?? const [];
      await repo.saveLesson(
        id,
        Lesson(
          id: id,
          moduleId: _moduleId!,
          title: _title.text.trim(),
          durationSec: _durationSec,
          videoPath: 'videos/$id.mp4',
          free: _free,
          kind: _kind,
          order: existing.length + 1,
          notes: _notes.text.trim(),
        ),
      );
      if (!mounted) return;
      showSnack(context, 'Lesson published.');
      context.pop();
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Upload failed: $e');
        setState(() => _progress = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final modules = ref.watch(modulesProvider).valueOrNull ?? const <Module>[];
    final uploading = _progress != null;
    return _AdminGate(
      title: 'Upload a lesson',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        children: [
          K53Card(
            color: K53Colors.asphalt,
            semanticLabel: _file == null ? 'Choose a video' : 'Video chosen, tap to change',
            onTap: uploading ? null : _pick,
            child: SizedBox(
              height: 140,
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(_file == null ? Icons.video_library : Icons.check_circle, color: K53Colors.yellow, size: 44),
                  const SizedBox(height: 8),
                  Text(
                    _file == null
                        ? 'Tap to choose a video'
                        : '${_file!.path.split('/').last} · ${_durationSec ~/ 60}:${(_durationSec % 60).toString().padLeft(2, '0')}',
                    style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w800),
                    textAlign: TextAlign.center,
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 14),
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Lesson title')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _moduleId,
            decoration: const InputDecoration(labelText: 'Module'),
            items: [
              for (final m in modules) DropdownMenuItem(value: m.id, child: Text('${m.order}. ${m.title}')),
            ],
            onChanged: (v) => setState(() => _moduleId = v),
          ),
          const SizedBox(height: 12),
          SegmentedButton<LessonKind>(
            segments: const [
              ButtonSegment(value: LessonKind.full, label: Text('Full lesson')),
              ButtonSegment(value: LessonKind.clip, label: Text('Quick clip')),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.first),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Free for everyone', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('Off = subscribers only'),
            value: _free,
            onChanged: (v) => setState(() => _free = v),
          ),
          TextField(
            controller: _notes,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Lesson notes (shown under the video)'),
          ),
          const SizedBox(height: 8),
          const Text('Captions: upload captions/<lessonId>_<lang>.vtt to Storage (e.g. _en, _zu).',
              style: TextStyle(fontSize: 12, color: K53Colors.muted)),
          const SizedBox(height: 18),
          if (uploading) ...[
            K53Progress(_progress!, height: 14, label: 'Upload progress'),
            const SizedBox(height: 6),
            Text('Uploading ${(_progress! * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
          ],
          K53Button(label: 'Publish lesson', busy: uploading, onPressed: _upload),
        ],
      ),
    );
  }
}

class AdminQuestionsScreen extends ConsumerStatefulWidget {
  const AdminQuestionsScreen({super.key});

  @override
  ConsumerState<AdminQuestionsScreen> createState() => _AdminQuestionsScreenState();
}

class _AdminQuestionsScreenState extends ConsumerState<AdminQuestionsScreen> {
  TestSection _section = TestSection.signs;

  @override
  Widget build(BuildContext context) {
    return _AdminGate(
      title: 'Question bank',
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
          child: SegmentedButton<TestSection>(
            segments: const [
              ButtonSegment(value: TestSection.signs, label: Text('Signs')),
              ButtonSegment(value: TestSection.rules, label: Text('Rules')),
              ButtonSegment(value: TestSection.controls, label: Text('Controls')),
            ],
            selected: {_section},
            onSelectionChanged: (s) => setState(() => _section = s.first),
          ),
        ),
        Expanded(
          child: AsyncBody(
            value: ref.watch(questionPoolProvider),
            data: (pool) {
              final list = pool.where((q) => q.section == _section).toList();
              return ListView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 32),
                children: [
                  Text('${list.length} active questions', style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  K53Button(
                    label: 'Add question',
                    icon: Icons.add,
                    onPressed: () => _edit(context, null),
                  ),
                  const SizedBox(height: 10),
                  K53Button(
                    label: 'Import spreadsheet (CSV)',
                    icon: Icons.upload_file,
                    background: K53Colors.white,
                    foreground: K53Colors.ink,
                    shadow: K53Colors.ink,
                    onPressed: () => _importCsv(context),
                  ),
                  TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Spreadsheet format'),
                        content: SelectableText(
                          'Save as CSV with this first row:\n\n${questionCsvColumns.join(',')}\n\n'
                          'section: signs, rules or controls\nmodule: 1-9\ncodes: e.g. 1 2 3\n'
                          'answer: A, B or C\nimage_url: optional\n\nExample:\n$questionCsvTemplate',
                        ),
                        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
                      ),
                    ),
                    child: const Text('What should the spreadsheet look like?',
                        style: TextStyle(fontWeight: FontWeight.w800, color: K53Colors.blue)),
                  ),
                  const SizedBox(height: 12),
                  for (final q in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: K53Card(
                        padding: const EdgeInsets.all(12),
                        onTap: () => _edit(context, q),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(q.text, style: const TextStyle(fontWeight: FontWeight.w800)),
                          Text('Answer: ${q.options[q.answerIndex]} · codes ${q.codes.join(', ')}',
                              style: const TextStyle(color: K53Colors.muted, fontSize: 12)),
                        ]),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ]),
    );
  }

  Future<void> _importCsv(BuildContext context) async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['csv', 'txt'],
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final modules = ref.read(modulesProvider).valueOrNull ?? const <Module>[];
    final result = questionsFromCsv(utf8.decode(bytes, allowMalformed: true), modules);
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Import ${result.questions.length} questions?'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Text(result.errors.isEmpty
                ? 'Every row looks good.'
                : '${result.errors.length} rows will be skipped:\n\n${result.errors.take(30).join('\n')}'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(
            onPressed: result.questions.isEmpty ? null : () => Navigator.pop(c, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final n = await ref.read(repoProvider).importQuestions(result.questions);
    ref.invalidate(questionPoolProvider);
    if (context.mounted) showSnack(context, '$n questions added to the bank.');
  }

  Future<void> _edit(BuildContext context, Question? q) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: K53Colors.paper,
      builder: (_) => _QuestionForm(initial: q, section: _section),
    );
    if (saved == true) ref.invalidate(questionPoolProvider);
  }
}

class _QuestionForm extends ConsumerStatefulWidget {
  const _QuestionForm({this.initial, required this.section});
  final Question? initial;
  final TestSection section;

  @override
  ConsumerState<_QuestionForm> createState() => _QuestionFormState();
}

class _QuestionFormState extends ConsumerState<_QuestionForm> {
  late final _text = TextEditingController(text: widget.initial?.text);
  late final _explain = TextEditingController(text: widget.initial?.explanation);
  late final _image = TextEditingController(text: widget.initial?.imageUrl);
  late final _options = List.generate(
    3,
    (i) => TextEditingController(
        text: (widget.initial?.options.length ?? 0) > i ? widget.initial!.options[i] : ''),
  );
  late int _answer = widget.initial?.answerIndex ?? 0;
  late String? _moduleId = widget.initial?.moduleId;
  late final Set<String> _codes = {...?widget.initial?.codes, if (widget.initial == null) ...['1', '2', '3']};
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final modules = (ref.watch(modulesProvider).valueOrNull ?? const <Module>[])
        .where((m) => m.track == Track.learners)
        .toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, MediaQuery.of(context).viewInsets.bottom + 18),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.initial == null ? 'NEW QUESTION' : 'EDIT QUESTION', style: K53Style.display(28)),
          const SizedBox(height: 10),
          TextField(controller: _text, maxLines: 2, decoration: const InputDecoration(labelText: 'Question')),
          const SizedBox(height: 10),
          for (var i = 0; i < _options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Radio<int>(value: i, groupValue: _answer, onChanged: (v) => setState(() => _answer = v ?? 0)),
                Expanded(
                  child: TextField(
                    controller: _options[i],
                    decoration: InputDecoration(labelText: 'Option ${String.fromCharCode(65 + i)}'),
                  ),
                ),
              ]),
            ),
          DropdownButtonFormField<String>(
            value: _moduleId,
            decoration: const InputDecoration(labelText: 'Module'),
            items: [for (final m in modules) DropdownMenuItem(value: m.id, child: Text('${m.order}. ${m.title}'))],
            onChanged: (v) => setState(() => _moduleId = v),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final c in const ['1', '2', '3'])
              FilterChip(
                label: Text('Code $c'),
                selected: _codes.contains(c),
                onSelected: (v) => setState(() => v ? _codes.add(c) : _codes.remove(c)),
              ),
          ]),
          const SizedBox(height: 8),
          if (_image.text.isNotEmpty)
            Center(child: Padding(padding: const EdgeInsets.all(8), child: K53Image(_image.text, height: 110))),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.image),
                label: Text(_image.text.isEmpty ? 'Add sign, sketch or diagram' : 'Change picture'),
                onPressed: () async {
                  final file = await FilePicker.pickFile(type: FileType.image);
                  if (file == null) return;
                  final bytes = await file.readAsBytes();
                  final ext = (file.extension ?? 'png').toLowerCase();
                  final type = ext == 'svg' ? 'image/svg+xml' : 'image/${ext == 'jpg' ? 'jpeg' : ext}';
                  final url = await ref.read(repoProvider).uploadBytes(
                        'questions/${DateTime.now().millisecondsSinceEpoch}.$ext',
                        bytes,
                        type,
                      );
                  setState(() => _image.text = url);
                },
              ),
            ),
            if (_image.text.isNotEmpty)
              IconButton(
                tooltip: 'Remove picture',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() => _image.clear()),
              ),
          ]),
          const SizedBox(height: 8),
          TextField(controller: _explain, maxLines: 2, decoration: const InputDecoration(labelText: "The Guru's explanation")),
          const SizedBox(height: 14),
          K53Button(
            label: 'Save',
            busy: _busy,
            onPressed: () async {
              final opts = _options.map((c) => c.text.trim()).toList();
              if (_text.text.trim().isEmpty || opts.any((o) => o.isEmpty) || _moduleId == null) {
                showSnack(context, 'Fill in the question, all options and the module.');
                return;
              }
              setState(() => _busy = true);
              final repo = ref.read(repoProvider);
              await repo.saveQuestion(
                Question(
                  id: widget.initial?.id ?? '',
                  section: widget.initial?.section ?? widget.section,
                  moduleId: _moduleId!,
                  codes: _codes.toList()..sort(),
                  text: _text.text.trim(),
                  options: opts,
                  answerIndex: _answer,
                  explanation: _explain.text.trim(),
                  imageUrl: _image.text.trim().isEmpty ? null : _image.text.trim(),
                ),
                id: widget.initial?.id,
              );
              if (context.mounted) Navigator.pop(context, true);
            },
          ),
          if (widget.initial != null)
            TextButton(
              onPressed: () async {
                await ref.read(repoProvider).deactivateQuestion(widget.initial!.id);
                if (context.mounted) Navigator.pop(context, true);
              },
              child: const Text('Remove from tests', style: TextStyle(color: K53Colors.redDark, fontWeight: FontWeight.w800)),
            ),
        ]),
      ),
    );
  }
}

final _pendingSchoolsProvider = StreamProvider.autoDispose<List<School>>(
  (ref) => ref.watch(repoProvider).watchSchoolsByStatus(SchoolStatus.pending),
);

class AdminVettingScreen extends ConsumerWidget {
  const AdminVettingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _AdminGate(
      title: 'School vetting',
      subtitle: 'Registration · instructors · cars',
      child: AsyncBody(
        value: ref.watch(_pendingSchoolsProvider),
        data: (list) => list.isEmpty
            ? const Center(child: Text('No schools waiting. Sharp!'))
            : ListView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
                children: [
                  for (final s in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: K53Card(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                          Text('${s.area}, ${s.province} · ${s.phone ?? ''}'),
                          Text('Codes: ${s.codes.join(', ')}'),
                          if (s.address.isNotEmpty) Text(s.address),
                          if (s.about.isNotEmpty) Text(s.about, style: const TextStyle(color: K53Colors.muted)),
                          const SizedBox(height: 8),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            for (final e in schoolDocKinds.entries)
                              ActionChip(
                                avatar: Icon(s.docs.containsKey(e.key) ? Icons.description : Icons.close,
                                    color: s.docs.containsKey(e.key) ? K53Colors.greenDark : K53Colors.redDark),
                                label: Text(e.key[0].toUpperCase() + e.key.substring(1)),
                                onPressed: !s.docs.containsKey(e.key) || !s.docs[e.key]!.startsWith('http')
                                    ? null
                                    : () => launchUrl(Uri.parse(s.docs[e.key]!), mode: LaunchMode.externalApplication),
                              ),
                          ]),
                          if (s.lat != null) ...[
                            const SizedBox(height: 8),
                            SchoolsMap(schools: [s], height: 160),
                          ],
                          const SizedBox(height: 10),
                          const Text('Before approving, check: registration documents, instructor permits (PrDP/ID), '
                              'roadworthy cars with dual controls.',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 10),
                          Row(children: [
                            Expanded(
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                    backgroundColor: K53Colors.greenDark, foregroundColor: K53Colors.white),
                                onPressed: () => _vet(context, ref, s, true),
                                child: const Text('APPROVE'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => _vet(context, ref, s, false),
                                child: const Text('Reject'),
                              ),
                            ),
                          ]),
                        ]),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _vet(BuildContext context, WidgetRef ref, School s, bool approve) async {
    try {
      await ref.read(repoProvider).vetSchool(s.id, approve: approve);
      if (context.mounted) showSnack(context, approve ? '${s.name} approved.' : '${s.name} rejected.');
    } catch (e) {
      if (context.mounted) showSnack(context, 'Failed: $e');
    }
  }
}
