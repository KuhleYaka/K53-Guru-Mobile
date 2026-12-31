import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import 'class_panels.dart' show addClassToCalendar;
import 'invite.dart';

String _two(int n) => n.toString().padLeft(2, '0');
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String classWhen(ClassSession c) {
  final d = c.startAt;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = day.difference(today).inDays;
  final label = diff == 0
      ? 'Today'
      : diff == 1
          ? 'Tomorrow'
          : diff == -1
              ? 'Yesterday'
              : '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
  return '$label · ${_two(d.hour)}:${_two(d.minute)} · ${c.durationMin} min';
}

/// The class list shown in the Learn tab: live now, upcoming, and past recordings.
class ClassesView extends ConsumerWidget {
  const ClassesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAdmin = ref.watch(currentUserProvider).valueOrNull?.isAdmin ?? false;
    return AsyncBody(
      value: ref.watch(classesProvider),
      data: (all) {
        final live = all.where((c) => c.isLive).toList();
        final upcoming = all.where((c) => c.status == ClassStatus.scheduled).toList();
        final past = all.where((c) => c.status == ClassStatus.ended).toList().reversed.toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (isAdmin) ...[
            K53Button(
              label: 'Schedule a class',
              icon: Icons.add,
              onPressed: () => context.push('/classes/new'),
            ),
            const SizedBox(height: 6),
          ],
          for (final c in live) ...[
            const SizedBox(height: 8),
            _LiveCard(session: c),
          ],
          SectionTitle('Upcoming (${upcoming.length})'),
          if (upcoming.isEmpty) const Text('No classes scheduled yet. Check back soon.'),
          for (final c in upcoming)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: _ClassRow(session: c)),
          if (past.isNotEmpty) ...[
            const SectionTitle('Recordings'),
            for (final c in past)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: _ClassRow(session: c)),
          ],
        ]);
      },
    );
  }
}

class _LiveCard extends StatelessWidget {
  const _LiveCard({required this.session});
  final ClassSession session;

  @override
  Widget build(BuildContext context) => K53Card(
        color: K53Colors.red,
        semanticLabel: 'Live now: ${session.title}. Join class.',
        onTap: () => context.push('/class/${session.id}'),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Tag('● LIVE NOW', color: K53Colors.white, textColor: K53Colors.redDark),
              const SizedBox(height: 6),
              Text(session.title.toUpperCase(), style: K53Style.display(28, color: K53Colors.white)),
              Text('${session.hostName} · ${session.attendees} learners in class',
                  style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w700)),
            ]),
          ),
          const GuruPortrait(size: 72),
        ]),
      );
}

class _ClassRow extends StatelessWidget {
  const _ClassRow({required this.session});
  final ClassSession session;

  @override
  Widget build(BuildContext context) {
    final ended = session.status == ClassStatus.ended;
    return K53Card(
      padding: const EdgeInsets.all(12),
      semanticLabel: '${session.title}, ${classWhen(session)}',
      onTap: () => context.push('/class/${session.id}'),
      child: Row(children: [
        Container(
          width: 54,
          height: 58,
          decoration: BoxDecoration(
            color: ended ? K53Colors.asphalt : K53Colors.yellow,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: K53Colors.ink, width: 2),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(_months[session.startAt.month - 1].toUpperCase(),
                style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w900, color: ended ? K53Colors.yellow : K53Colors.ink)),
            Text('${session.startAt.day}',
                style: K53Style.display(26, color: ended ? K53Colors.white : K53Colors.ink)),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(session.title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
            Text(classWhen(session), style: const TextStyle(color: K53Colors.muted, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              if (session.premiumOnly) const Tag('PREMIUM'),
              if (ended && session.recordingLessonId != null)
                const Tag('▶ RECORDING', color: K53Colors.greenDark, textColor: K53Colors.white),
            ]),
          ]),
        ),
        const Icon(Icons.chevron_right),
      ]),
    );
  }
}

/// Class page: details, join button and the class chat (like a Teams channel).
class ClassDetailScreen extends ConsumerWidget {
  const ClassDetailScreen({super.key, required this.classId});
  final String classId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider).valueOrNull;
    return Scaffold(
      appBar: const K53TopBar(title: 'Class'),
      body: AsyncBody(
        value: ref.watch(classProvider(classId)),
        data: (c) {
          if (c == null) return const Center(child: Text('This class is not available.'));
          final locked = c.premiumOnly && !(user?.isPremium ?? false) && !(user?.isAdmin ?? false);
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (c.isLive) const Tag('● LIVE NOW', color: K53Colors.red, textColor: K53Colors.white),
                const SizedBox(height: 6),
                Text(c.title.toUpperCase(), style: K53Style.display(32)),
                Text('${c.hostName} · ${classWhen(c)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                if (c.description.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(c.description, style: const TextStyle(fontSize: 15)),
                ],
                const SizedBox(height: 12),
                if (c.status == ClassStatus.ended)
                  c.recordingLessonId == null
                      ? (user?.isAdmin ?? false)
                          ? K53Button(
                              label: 'Attach recording',
                              icon: Icons.video_library,
                              onPressed: () => _attachRecording(context, ref, c),
                            )
                          : const Text('The recording will appear here soon.')
                      : K53Button(
                          label: 'Watch the recording',
                          icon: Icons.play_arrow,
                          onPressed: () => context.push('/lesson/${c.recordingLessonId}'),
                        )
                else if (locked)
                  K53Button(label: 'Premium class: unlock for R60', onPressed: () => context.push('/subscribe'))
                else if (user?.isAdmin ?? false)
                  K53Button(
                    label: c.isLive ? 'Rejoin as host' : 'Start class (go live)',
                    icon: Icons.videocam,
                    background: K53Colors.red,
                    foreground: K53Colors.white,
                    shadow: K53Colors.ink,
                    onPressed: () async {
                      if (!c.isLive) await ref.read(repoProvider).setClassStatus(c.id, ClassStatus.live);
                      if (context.mounted) context.push('/class/${c.id}/live');
                    },
                  )
                else
                  K53Button(
                    label: c.canJoin ? 'Join class' : 'Opens 10 min before start',
                    icon: Icons.videocam,
                    background: K53Colors.red,
                    foreground: K53Colors.white,
                    shadow: K53Colors.ink,
                    onPressed: c.canJoin ? () => context.push('/class/${c.id}/live') : null,
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Wrap(spacing: 8, runSpacing: 6, children: [
                if (c.status != ClassStatus.ended)
                  OutlinedButton.icon(
                    onPressed: () => showClassInvite(context, c),
                    icon: const Icon(Icons.share),
                    label: Text((user?.isAdmin ?? false) ? 'Invite learners' : 'Invite a friend'),
                  ),
                if (c.status == ClassStatus.scheduled)
                  OutlinedButton.icon(
                    onPressed: () => addClassToCalendar(context, c),
                    icon: const Icon(Icons.event),
                    label: const Text('Add to calendar'),
                  ),
                if (user?.isAdmin ?? false)
                  OutlinedButton.icon(
                    onPressed: () => context.push('/class/${c.id}/attendance'),
                    icon: const Icon(Icons.fact_check),
                    label: const Text('Attendance'),
                  ),
              ]),
            ),
            Container(height: 2.5, color: K53Colors.ink),
            Expanded(child: ClassChat(classId: c.id, enabled: !locked)),
          ]);
        },
      ),
    );
  }
}

/// Creator Studio: link an uploaded lesson video as this class's recording.
Future<void> _attachRecording(BuildContext context, WidgetRef ref, ClassSession c) async {
  final lessons = await ref.read(lessonsProvider(null).future);
  if (!context.mounted) return;
  final picked = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: K53Colors.paper,
    showDragHandle: true,
    builder: (_) => ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        Text('PICK THE RECORDING', style: K53Style.display(24)),
        const Text('Upload it first in Creator Studio > Upload a lesson.'),
        for (final l in lessons)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.play_circle),
            title: Text(l.title),
            subtitle: Text(l.duration),
            onTap: () => Navigator.pop(context, l.id),
          ),
      ],
    ),
  );
  if (picked != null) await ref.read(repoProvider).attachRecording(c.id, picked);
}

/// Class chat with questions for the Guru. Used on the class page and inside the live room.
class ClassChat extends ConsumerStatefulWidget {
  const ClassChat({super.key, required this.classId, this.enabled = true, this.dark = false});
  final String classId;
  final bool enabled;
  final bool dark;

  @override
  ConsumerState<ClassChat> createState() => _ClassChatState();
}

class _ClassChatState extends ConsumerState<ClassChat> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  bool _question = false;

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final user = ref.read(currentUserProvider).valueOrNull;
    final text = _text.text.trim();
    if (user == null || text.isEmpty) return;
    _text.clear();
    await ref.read(repoProvider).sendMessage(widget.classId, user, text, isQuestion: _question);
    setState(() => _question = false);
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUserProvider).valueOrNull?.uid;
    final fg = widget.dark ? K53Colors.white : K53Colors.ink;
    final msgs = ref.watch(messagesProvider(widget.classId)).valueOrNull ?? const <ChatMessage>[];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
    return Column(children: [
      Expanded(
        child: msgs.isEmpty
            ? Center(child: Text('No messages yet. Say hi!', style: TextStyle(color: fg)))
            : ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(14),
                itemCount: msgs.length,
                itemBuilder: (_, i) {
                  final m = msgs[i];
                  final mine = m.uid == me;
                  final bg = m.isHost
                      ? K53Colors.yellow
                      : m.isQuestion
                          ? const Color(0xFFE8F0FF)
                          : (mine ? const Color(0xFFFFF1C2) : K53Colors.white);
                  return Align(
                    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 290),
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: K53Colors.ink, width: 2),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(m.isHost ? '${m.name} · HOST' : m.name,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: K53Colors.ink)),
                          const SizedBox(width: 6),
                          Text('${_two(m.sentAt.hour)}:${_two(m.sentAt.minute)}',
                              style: const TextStyle(fontSize: 11, color: K53Colors.muted)),
                        ]),
                        if (m.isQuestion)
                          const Text('QUESTION',
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: K53Colors.blue)),
                        Text(m.text, style: const TextStyle(color: K53Colors.ink, fontSize: 15)),
                      ]),
                    ),
                  );
                },
              ),
      ),
      if (widget.enabled)
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(children: [
              IconButton(
                tooltip: _question ? 'Sending as a question' : 'Ask as a question',
                isSelected: _question,
                icon: Icon(_question ? Icons.help : Icons.help_outline, color: _question ? K53Colors.blue : fg),
                onPressed: () => setState(() => _question = !_question),
              ),
              Expanded(
                child: TextField(
                  controller: _text,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: _question ? 'Ask the Guru a question…' : 'Message the class…',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SquareIconButton(icon: Icons.send, label: 'Send message', color: K53Colors.yellow, onTap: _send),
            ]),
          ),
        ),
    ]);
  }
}

/// Creator Studio: schedule a live class.
class ScheduleClassScreen extends ConsumerStatefulWidget {
  const ScheduleClassScreen({super.key});

  @override
  ConsumerState<ScheduleClassScreen> createState() => _ScheduleClassScreenState();
}

class _ScheduleClassScreenState extends ConsumerState<ScheduleClassScreen> {
  final _title = TextEditingController();
  final _desc = TextEditingController();
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _time = const TimeOfDay(hour: 18, minute: 0);
  int _duration = 60;
  String? _moduleId;
  bool _premium = false;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final modules = ref.watch(modulesProvider).valueOrNull ?? const <Module>[];
    return Scaffold(
      appBar: const K53TopBar(title: 'Schedule a class'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        children: [
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Class title')),
          const SizedBox(height: 12),
          TextField(controller: _desc, maxLines: 3, decoration: const InputDecoration(labelText: 'What we will cover')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            value: _moduleId,
            decoration: const InputDecoration(labelText: 'Module (optional)'),
            items: [
              const DropdownMenuItem(value: null, child: Text('General')),
              for (final m in modules) DropdownMenuItem(value: m.id, child: Text('${m.order}. ${m.title}')),
            ],
            onChanged: (v) => setState(() => _moduleId = v),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: K53Card(
                semanticLabel: 'Choose date',
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                    initialDate: _date,
                  );
                  if (d != null) setState(() => _date = d);
                },
                child: Text('${_date.day} ${_months[_date.month - 1]} ${_date.year}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: K53Card(
                semanticLabel: 'Choose time',
                onTap: () async {
                  final t = await showTimePicker(context: context, initialTime: _time);
                  if (t != null) setState(() => _time = t);
                },
                child: Text('${_two(_time.hour)}:${_two(_time.minute)}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          const Text('Length', style: TextStyle(fontWeight: FontWeight.w800)),
          Wrap(spacing: 8, children: [
            for (final m in const [30, 45, 60, 90, 120])
              ChoiceChip(
                label: Text('$m min'),
                selected: _duration == m,
                selectedColor: K53Colors.yellow,
                onSelected: (_) => setState(() => _duration = m),
              ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Subscribers only', style: TextStyle(fontWeight: FontWeight.w800)),
            value: _premium,
            onChanged: (v) => setState(() => _premium = v),
          ),
          const SizedBox(height: 16),
          K53Button(
            label: 'Schedule class',
            busy: _busy,
            onPressed: () async {
              if (_title.text.trim().isEmpty) {
                showSnack(context, 'Give the class a title.');
                return;
              }
              setState(() => _busy = true);
              await ref.read(repoProvider).scheduleClass(
                    title: _title.text.trim(),
                    description: _desc.text.trim(),
                    moduleId: _moduleId,
                    startAt: DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute),
                    durationMin: _duration,
                    premiumOnly: _premium,
                  );
              if (context.mounted) context.pop();
            },
          ),
        ],
      ),
    );
  }
}
