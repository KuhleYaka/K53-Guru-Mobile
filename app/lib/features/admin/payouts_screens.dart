import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../services/push.dart';
import '../schools/schools_screens.dart' show rand;

final commissionsProvider = StreamProvider.autoDispose<List<Commission>>((ref) => ref.watch(repoProvider).watchCommissions());

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// What each driving school is owed for paid-off lesson packages, by month.
class PayoutsScreen extends ConsumerStatefulWidget {
  const PayoutsScreen({super.key});

  @override
  ConsumerState<PayoutsScreen> createState() => _PayoutsScreenState();
}

class _PayoutsScreenState extends ConsumerState<PayoutsScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final months = [for (var i = 0; i < 6; i++) DateTime(now.year, now.month - i)];
    return Scaffold(
      appBar: const K53TopBar(title: 'School payouts', subtitle: 'Paid-off lesson packages'),
      body: AsyncBody(
        value: ref.watch(commissionsProvider),
        data: (all) {
          final inMonth = all.where((c) => c.totalZar > 0).where((c) {
            final d = c.createdAt;
            return d != null && d.year == _month.year && d.month == _month.month;
          }).toList();
          final bySchool = <String, List<Commission>>{};
          for (final c in inMonth) {
            bySchool.putIfAbsent(c.schoolId, () => []).add(c);
          }
          final collected = inMonth.fold<int>(0, (a, c) => a + c.totalZar);
          final earned = inMonth.fold<int>(0, (a, c) => a + c.amountZar);
          final owed = inMonth.where((c) => !c.paidOut).fold<int>(0, (a, c) => a + c.schoolShareZar);
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final m in months)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('${_months[m.month - 1]} ${m.year}'),
                        selected: m == _month,
                        onSelected: (_) => setState(() => _month = m),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: _Total('Collected', rand(collected))),
                const SizedBox(width: 8),
                Expanded(child: _Total('Your commission', rand(earned), color: K53Colors.yellow)),
                const SizedBox(width: 8),
                Expanded(child: _Total('Still to pay schools', rand(owed), color: owed > 0 ? K53Colors.red : K53Colors.white, dark: owed > 0)),
              ]),
              const SizedBox(height: 6),
              const Text('Learners pay the full price into your PayFast account. Pay each school its share, then mark it paid here.',
                  style: TextStyle(color: K53Colors.muted)),
              if (bySchool.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Text('No paid-off packages this month.', style: TextStyle(fontSize: 16)),
                ),
              for (final e in bySchool.entries) _SchoolPayout(rows: e.value),
            ],
          );
        },
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total(this.label, this.value, {this.color = K53Colors.white, this.dark = false});
  final String label;
  final String value;
  final Color color;
  final bool dark;

  @override
  Widget build(BuildContext context) => K53Card(
        color: color,
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: K53Style.display(24, color: dark ? K53Colors.white : K53Colors.ink)),
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: dark ? K53Colors.white : K53Colors.ink)),
        ]),
      );
}

class _SchoolPayout extends ConsumerWidget {
  const _SchoolPayout({required this.rows});
  final List<Commission> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unpaid = rows.where((c) => !c.paidOut).toList();
    final owed = unpaid.fold<int>(0, (a, c) => a + c.schoolShareZar);
    final total = rows.fold<int>(0, (a, c) => a + c.totalZar);
    final commission = rows.fold<int>(0, (a, c) => a + c.amountZar);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: K53Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(rows.first.schoolName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            if (unpaid.isEmpty) const Tag('PAID OUT', color: K53Colors.greenDark, textColor: K53Colors.white),
          ]),
          const SizedBox(height: 6),
          Text('${rows.length} package${rows.length == 1 ? '' : 's'} · collected ${rand(total)} · '
              'commission ${rand(commission)} (${(rows.first.rate * 100).round()}%)'),
          if (unpaid.isNotEmpty) ...[
            const SizedBox(height: 10),
            K53Button(
              label: 'Mark ${rand(owed)} paid to school',
              icon: Icons.check,
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Mark as paid?'),
                    content: Text('Confirm you have paid ${rand(owed)} to ${rows.first.schoolName}.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                      TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Yes, paid')),
                    ],
                  ),
                );
                if (ok == true) await ref.read(repoProvider).markPaidOut(unpaid.map((c) => c.id).toList());
              },
            ),
          ],
        ]),
      ),
    );
  }
}

/// Send a push notification to everyone (or a group) from the app.
class AnnounceScreen extends ConsumerStatefulWidget {
  const AnnounceScreen({super.key});

  @override
  ConsumerState<AnnounceScreen> createState() => _AnnounceScreenState();
}

class _AnnounceScreenState extends ConsumerState<AnnounceScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _topic = PushTopic.news;
  String? _route = '/home';
  bool _busy = false;

  static const _audiences = [
    (PushTopic.news, 'Everyone'),
    (PushTopic.classes, 'Live class followers'),
    (PushTopic.premium, 'Premium learners'),
    (PushTopic.schools, 'Driving schools'),
  ];
  static const _targets = [('/home', 'Home'), ('/videos', 'Learn'), ('/tests', 'Tests'), ('/subscribe', 'Premium')];

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      showSnack(context, 'Add a title and a message.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(repoProvider).sendAnnouncement(
            title: _title.text.trim(),
            body: _body.text.trim(),
            topic: _topic,
            route: _route,
          );
      if (mounted) {
        showSnack(context, 'Sent. Phones get it within a minute.');
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Could not send: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const K53TopBar(title: 'Send a notification'),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            TextField(controller: _title, maxLength: 60, decoration: const InputDecoration(labelText: 'Title')),
            TextField(controller: _body, maxLength: 180, maxLines: 3, decoration: const InputDecoration(labelText: 'Message')),
            const SizedBox(height: 8),
            const Text('Send to', style: TextStyle(fontWeight: FontWeight.w800)),
            Wrap(spacing: 8, children: [
              for (final a in _audiences)
                ChoiceChip(label: Text(a.$2), selected: _topic == a.$1, onSelected: (_) => setState(() => _topic = a.$1)),
            ]),
            const SizedBox(height: 8),
            const Text('Opens', style: TextStyle(fontWeight: FontWeight.w800)),
            Wrap(spacing: 8, children: [
              for (final t in _targets)
                ChoiceChip(label: Text(t.$2), selected: _route == t.$1, onSelected: (_) => setState(() => _route = t.$1)),
            ]),
            const SizedBox(height: 20),
            K53Button(label: 'Send notification', icon: Icons.send, busy: _busy, onPressed: _send),
          ],
        ),
      );
}
