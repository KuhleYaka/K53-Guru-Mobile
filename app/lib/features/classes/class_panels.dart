import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import 'classes_screens.dart' show classWhen;
import 'invite.dart';

// ---------------------------------------------------------------------------
// Providers
// ---------------------------------------------------------------------------

final lobbyProvider =
    StreamProvider.autoDispose.family<List<LobbyEntry>, String>((ref, id) => ref.watch(repoProvider).watchLobby(id));
final classQuestionsProvider = StreamProvider.autoDispose
    .family<List<ClassQuestion>, String>((ref, id) => ref.watch(repoProvider).watchQuestions(id));
final attendanceProvider = StreamProvider.autoDispose
    .family<List<AttendanceRow>, String>((ref, id) => ref.watch(repoProvider).watchAttendance(id));

/// The uid inside a LiveKit identity ("host:<uid>:<suffix>" or "learner:<uid>:<suffix>").
String uidOfIdentity(String identity) {
  final parts = identity.split(':');
  return parts.length > 1 ? parts[1] : identity;
}

// ---------------------------------------------------------------------------
// Q&A panel
// ---------------------------------------------------------------------------

Future<void> showQaPanel(BuildContext context, {required String classId, required bool canTeach, void Function(String text)? onPutOnStage}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: K53Colors.paper,
      showDragHandle: true,
      builder: (_) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: _QaPanel(classId: classId, canTeach: canTeach, onPutOnStage: onPutOnStage),
      ),
    );

class _QaPanel extends ConsumerStatefulWidget {
  const _QaPanel({required this.classId, required this.canTeach, this.onPutOnStage});
  final String classId;
  final bool canTeach;
  final void Function(String text)? onPutOnStage;

  @override
  ConsumerState<_QaPanel> createState() => _QaPanelState();
}

class _QaPanelState extends ConsumerState<_QaPanel> {
  final _text = TextEditingController();
  bool _showAnswered = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    try {
      await ref.read(repoProvider).askQuestion(widget.classId, t);
    } catch (_) {
      if (mounted) showSnack(context, 'Could not post your question. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authProvider).valueOrNull;
    final repo = ref.read(repoProvider);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(children: [
          Expanded(child: Text('Q&A', style: K53Style.display(28))),
          FilterChip(
            label: const Text('Answered'),
            selected: _showAnswered,
            onSelected: (v) => setState(() => _showAnswered = v),
          ),
        ]),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 18),
        child: Text('Ask the Guru anything. Upvote the questions you also want answered.',
            style: TextStyle(color: K53Colors.muted)),
      ),
      Expanded(
        child: AsyncBody(
          value: ref.watch(classQuestionsProvider(widget.classId)),
          data: (all) {
            final list = all.where((q) => q.answered == _showAnswered).toList()
              ..sort((a, b) => b.votes.length.compareTo(a.votes.length));
            if (list.isEmpty) {
              return Center(child: Text(_showAnswered ? 'Nothing answered yet.' : 'No questions yet. Be the first!'));
            }
            return ListView(
              padding: const EdgeInsets.all(14),
              children: [
                for (final q in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: K53Card(
                      padding: const EdgeInsets.all(10),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Column(children: [
                          IconButton(
                            tooltip: 'Upvote',
                            icon: Icon(q.votes.contains(me) ? Icons.thumb_up : Icons.thumb_up_outlined),
                            onPressed: () => repo.voteQuestion(widget.classId, q.id, !q.votes.contains(me)),
                          ),
                          Text('${q.votes.length}', style: const TextStyle(fontWeight: FontWeight.w900)),
                        ]),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(q.text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                            Text(q.byName, style: const TextStyle(color: K53Colors.muted, fontSize: 12)),
                            if (widget.canTeach)
                              Wrap(spacing: 6, children: [
                                if (widget.onPutOnStage != null && !q.answered)
                                  TextButton(
                                    onPressed: () {
                                      widget.onPutOnStage!(q.text);
                                      Navigator.pop(context);
                                    },
                                    child: const Text('Show on stage'),
                                  ),
                                TextButton(
                                  onPressed: () => repo.markQuestionAnswered(widget.classId, q.id, !q.answered),
                                  child: Text(q.answered ? 'Not answered' : 'Mark answered'),
                                ),
                              ]),
                          ]),
                        ),
                      ]),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, 6, 14, 10 + MediaQuery.of(context).viewInsets.bottom),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _text,
                maxLength: 300,
                decoration: const InputDecoration(hintText: 'Ask a question…', counterText: ''),
                onSubmitted: (_) => _ask(),
              ),
            ),
            IconButton(tooltip: 'Ask', icon: const Icon(Icons.send), onPressed: _ask),
          ]),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Waiting room
// ---------------------------------------------------------------------------

Future<void> showLobbyPanel(BuildContext context, {required String classId, required bool lobbyOn, required ValueChanged<bool> onToggle}) =>
    showModalBottomSheet(
      context: context,
      backgroundColor: K53Colors.paper,
      showDragHandle: true,
      builder: (_) => _LobbyPanel(classId: classId, lobbyOn: lobbyOn, onToggle: onToggle),
    );

class _LobbyPanel extends ConsumerStatefulWidget {
  const _LobbyPanel({required this.classId, required this.lobbyOn, required this.onToggle});
  final String classId;
  final bool lobbyOn;
  final ValueChanged<bool> onToggle;

  @override
  ConsumerState<_LobbyPanel> createState() => _LobbyPanelState();
}

class _LobbyPanelState extends ConsumerState<_LobbyPanel> {
  late bool _on = widget.lobbyOn;

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(repoProvider);
    final waiting = (ref.watch(lobbyProvider(widget.classId)).valueOrNull ?? const <LobbyEntry>[])
        .where((e) => e.status == 'waiting')
        .toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('WAITING ROOM', style: K53Style.display(26)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _on,
          title: const Text('Learners wait until you let them in', style: TextStyle(fontWeight: FontWeight.w800)),
          onChanged: (v) {
            setState(() => _on = v);
            widget.onToggle(v);
          },
        ),
        if (waiting.isEmpty)
          const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Nobody is waiting.'))
        else ...[
          K53Button(
            label: 'Let everyone in (${waiting.length})',
            onPressed: () async {
              for (final e in waiting) {
                await repo.setLobbyStatus(widget.classId, e.uid, 'admitted');
              }
            },
          ),
          const SizedBox(height: 6),
          for (final e in waiting)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(backgroundColor: K53Colors.yellow, child: Text(e.name[0].toUpperCase())),
              title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                TextButton(onPressed: () => repo.setLobbyStatus(widget.classId, e.uid, 'denied'), child: const Text('Deny')),
                FilledButton(onPressed: () => repo.setLobbyStatus(widget.classId, e.uid, 'admitted'), child: const Text('Admit')),
              ]),
            ),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Attendance report
// ---------------------------------------------------------------------------

class AttendanceScreen extends ConsumerWidget {
  const AttendanceScreen({super.key, required this.classId});
  final String classId;

  String _t(DateTime? d) => d == null ? '-' : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(classProvider(classId)).valueOrNull;
    return Scaffold(
      appBar: K53TopBar(title: 'Attendance', subtitle: session?.title),
      body: AsyncBody(
        value: ref.watch(attendanceProvider(classId)),
        data: (rows) {
          final list = [...rows]..sort((a, b) => b.seconds.compareTo(a.seconds));
          final csv = StringBuffer('Name,Joined,Left,Minutes\n');
          for (final r in list) {
            csv.writeln('"${r.name.replaceAll('"', "'")}",${_t(r.joinedAt)},${_t(r.leftAt)},${(r.seconds / 60).round()}');
          }
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Text('${list.length} people attended', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              K53Button(
                label: 'Copy as spreadsheet (CSV)',
                icon: Icons.copy,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: csv.toString()));
                  if (context.mounted) showSnack(context, 'Copied. Paste it into Excel or Google Sheets.');
                },
              ),
              const SizedBox(height: 12),
              for (final r in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: K53Card(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Expanded(child: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w800))),
                      Text('${_t(r.joinedAt)} - ${_t(r.leftAt)}'),
                      const SizedBox(width: 12),
                      Text('${(r.seconds / 60).round()} min', style: const TextStyle(fontWeight: FontWeight.w900)),
                    ]),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Add to calendar
// ---------------------------------------------------------------------------

Future<void> addClassToCalendar(BuildContext context, ClassSession c) async {
  String fmt(DateTime d) {
    final u = d.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}00Z';
  }

  final uri = Uri.https('calendar.google.com', '/calendar/render', {
    'action': 'TEMPLATE',
    'text': 'K53 Guru live class: ${c.title}',
    'dates': '${fmt(c.startAt)}/${fmt(c.endAt)}',
    'details': '${c.description}\n\nJoin: ${classInviteUrl(c)}',
  });
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && context.mounted) {
    showSnack(context, 'Could not open the calendar. Class time: ${classWhen(c)}');
  }
}

// ---------------------------------------------------------------------------
// Slides
// ---------------------------------------------------------------------------

class Slide {
  const Slide(this.image, this.caption);
  final String image;
  final String caption;
}

class SlideDeck {
  const SlideDeck(this.id, this.title, this.slides);
  final String id;
  final String title;
  final List<Slide> slides;
}

const _categoryTitles = {
  'regulatory': 'Regulatory signs',
  'warning': 'Warning signs',
  'guidance': 'Guidance signs',
  'information': 'Information signs',
  'temporary': 'Temporary signs',
  'markings': 'Road markings',
  'signals': 'Traffic signals',
};

/// Decks every phone can show from the app itself (so only a deck id and page travel in class).
List<SlideDeck> buildDecks(List<RoadSign> signs, ClassSession? session) {
  final decks = <SlideDeck>[];
  if ((session?.slides ?? const []).isNotEmpty) {
    decks.add(SlideDeck('uploaded', 'My slides',
        [for (final (i, s) in session!.slides.indexed) Slide(s, 'Slide ${i + 1}')]));
  }
  decks.add(const SlideDeck('diagrams', 'K53 diagrams', [
    Slide('asset:diagrams/four-way-stop.svg', 'Four-way stop: first to stop, first to go'),
    Slide('asset:diagrams/traffic-circle.svg', 'Traffic circle: give way to the right'),
    Slide('asset:diagrams/following-distance.svg', 'Following distance: keep at least 2 seconds'),
  ]));
  final byCat = <String, List<RoadSign>>{};
  for (final s in signs.where((s) => s.imageUrl != null)) {
    byCat.putIfAbsent(s.category, () => []).add(s);
  }
  for (final e in byCat.entries) {
    decks.add(SlideDeck('signs-${e.key}', _categoryTitles[e.key] ?? e.key,
        [for (final s in e.value) Slide(s.imageUrl!, '${s.name}: ${s.meaning}')]));
  }
  return decks;
}

/// Lets the teacher pick a deck (or upload slide pictures). Returns the deck id.
Future<String?> pickSlideDeck(BuildContext context, WidgetRef ref, {required String classId, required bool canUpload}) =>
    showModalBottomSheet<String>(
      context: context,
      backgroundColor: K53Colors.paper,
      showDragHandle: true,
      builder: (sheet) => Consumer(builder: (_, ref, __) {
        final signs = ref.watch(signsProvider).valueOrNull ?? const <RoadSign>[];
        final decks = buildDecks(signs, ref.watch(classProvider(classId)).valueOrNull);
        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          shrinkWrap: true,
          children: [
            Text('SHOW SLIDES', style: K53Style.display(26)),
            const Text('Everyone sees the slide you show. Swipe or tap the arrows to move on.'),
            for (final d in decks)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 44, child: K53Image(d.slides.first.image, height: 36)),
                title: Text(d.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text('${d.slides.length} slides'),
                onTap: () => Navigator.pop(sheet, d.id),
              ),
            if (canUpload)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.add_photo_alternate),
                title: const Text('Upload slide pictures', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text('Photos or screenshots of PDF pages'),
                onTap: () async {
                  final files = await FilePicker.pickFiles(type: FileType.image);
                  if (files.isEmpty) return;
                  for (final f in files) {
                    try {
                      final bytes = await f.readAsBytes();
                      await ref.read(repoProvider).uploadSlide(classId, bytes, 'image/${(f.extension ?? 'jpeg').toLowerCase()}');
                    } catch (e) {
                      if (sheet.mounted) showSnack(sheet, 'Could not upload ${f.name}. File storage is switched on with the Blaze plan.');
                      return;
                    }
                  }
                  if (sheet.mounted) Navigator.pop(sheet, 'uploaded');
                },
              ),
          ],
        );
      }),
    );

/// The slide on the stage, with page controls for the teacher.
class SlideStage extends StatelessWidget {
  const SlideStage({super.key, required this.deck, required this.index, required this.canControl, this.onIndex, this.onClose});
  final SlideDeck deck;
  final int index;
  final bool canControl;
  final ValueChanged<int>? onIndex;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final i = index.clamp(0, deck.slides.length - 1);
    final s = deck.slides[i];
    return Container(
      decoration: BoxDecoration(color: K53Colors.white, borderRadius: BorderRadius.circular(16)),
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text(deck.title.toUpperCase(), style: K53Style.display(20))),
          Text('${i + 1} / ${deck.slides.length}', style: const TextStyle(fontWeight: FontWeight.w800)),
          if (canControl && onClose != null) IconButton(tooltip: 'Stop slides', icon: const Icon(Icons.close), onPressed: onClose),
        ]),
        Expanded(
          child: GestureDetector(
            onHorizontalDragEnd: !canControl
                ? null
                : (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (v < 0 && i < deck.slides.length - 1) onIndex?.call(i + 1);
                    if (v > 0 && i > 0) onIndex?.call(i - 1);
                  },
            child: Center(child: LayoutBuilder(builder: (_, box) => K53Image(s.image, height: box.maxHeight * 0.92))),
          ),
        ),
        Text(s.caption, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        if (canControl)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(tooltip: 'Previous', icon: const Icon(Icons.chevron_left, size: 34), onPressed: i > 0 ? () => onIndex?.call(i - 1) : null),
            IconButton(
                tooltip: 'Next',
                icon: const Icon(Icons.chevron_right, size: 34),
                onPressed: i < deck.slides.length - 1 ? () => onIndex?.call(i + 1) : null),
          ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Breakout rooms
// ---------------------------------------------------------------------------

/// Host sheet: split the class into rooms, open/close them, visit one.
Future<void> showBreakoutPanel(
  BuildContext context,
  WidgetRef ref, {
  required ClassSession session,
  required List<({String uid, String name})> learners,
  required String? visiting,
  required ValueChanged<String?> onVisit,
}) =>
    showModalBottomSheet(
      context: context,
      backgroundColor: K53Colors.paper,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) {
        var count = session.breakoutCount < 2 ? 2 : session.breakoutCount;
        return StatefulBuilder(builder: (_, setLocal) {
          final repo = ref.read(repoProvider);
          return Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('BREAKOUT ROOMS', style: K53Style.display(26)),
              if (!session.breakoutsOpen) ...[
                Text('Split ${learners.length} learners into small groups. They move to their room automatically and come back when you close the rooms.'),
                const SizedBox(height: 8),
                Row(children: [
                  const Text('Rooms:', style: TextStyle(fontWeight: FontWeight.w800)),
                  for (final n in [2, 3, 4, 5, 6])
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ChoiceChip(label: Text('$n'), selected: count == n, onSelected: (_) => setLocal(() => count = n)),
                    ),
                ]),
                const SizedBox(height: 12),
                K53Button(
                  label: 'Open $count rooms',
                  onPressed: learners.isEmpty
                      ? null
                      : () async {
                          final assign = {for (final (i, l) in learners.indexed) l.uid: (i % count) + 1};
                          await repo.updateClass(session.id, {
                            'breakouts': {'open': true, 'count': count, 'assign': assign},
                          });
                          if (sheet.mounted) Navigator.pop(sheet);
                        },
                ),
              ] else ...[
                for (var n = 1; n <= session.breakoutCount; n++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Room $n', style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text([
                      for (final l in learners)
                        if (session.breakoutAssign[l.uid] == n) l.name
                    ].join(', ')),
                    trailing: visiting == 'b$n'
                        ? const Tag('YOU ARE HERE')
                        : TextButton(
                            onPressed: () {
                              Navigator.pop(sheet);
                              onVisit('b$n');
                            },
                            child: const Text('Visit')),
                  ),
                if (visiting != null)
                  OutlinedButton(
                    onPressed: () {
                      Navigator.pop(sheet);
                      onVisit(null);
                    },
                    child: const Text('Back to the main room'),
                  ),
                const SizedBox(height: 8),
                K53Button(
                  label: 'Close rooms: everyone back',
                  background: K53Colors.red,
                  foreground: K53Colors.white,
                  shadow: K53Colors.ink,
                  onPressed: () async {
                    await repo.updateClass(session.id, {
                      'breakouts': {'open': false, 'count': session.breakoutCount, 'assign': <String, int>{}},
                    });
                    if (sheet.mounted) Navigator.pop(sheet);
                    if (visiting != null) onVisit(null);
                  },
                ),
              ],
            ]),
          );
        });
      },
    );

// ---------------------------------------------------------------------------
// Quiz leaderboard
// ---------------------------------------------------------------------------

class LeaderboardCard extends StatelessWidget {
  const LeaderboardCard({super.key, required this.rows, this.onClose, this.onShare});
  final List<(String, int)> rows;
  final VoidCallback? onClose;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) => K53Card(
        color: K53Colors.yellow,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('QUIZ LEADERBOARD', style: K53Style.display(24))),
            if (onClose != null) IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: onClose),
          ]),
          if (rows.isEmpty) const Text('No correct answers yet. Ask a quiz question first.'),
          for (final (i, r) in rows.take(5).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Text(['🥇', '🥈', '🥉', '4.', '5.'][i], style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
                Expanded(child: Text(r.$1, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                Text('${r.$2} right', style: const TextStyle(fontWeight: FontWeight.w900)),
              ]),
            ),
          if (onShare != null) ...[
            const SizedBox(height: 8),
            K53Button(label: 'Show to the class', onPressed: onShare),
          ],
        ]),
      );
}
