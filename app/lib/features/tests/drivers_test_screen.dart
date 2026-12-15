import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../services/ads.dart';

/// A practical-test checklist. Content lives in code because the K53 practical
/// procedure is stable; the Guru's videos for each part live in Firestore.
class Checklist {
  const Checklist(this.id, this.moduleId, this.title, this.subtitle, this.items);
  final String id;
  final String moduleId;
  final String title;
  final String subtitle;
  final List<String> items;
}

const checklists = <Checklist>[
  Checklist('pretrip', 'm10-pretrip', 'Pre-trip inspection', 'Outside and inside, in K53 order', [
    'Walk around: look under the vehicle for leaks',
    'Tyres: tread, damage and pressure (all four plus spare)',
    'Lights and lenses: clean and not cracked',
    'Windscreen and windows: clean, no cracks in view',
    'Number plates and licence disc: present and valid',
    'Mirrors: clean and not damaged',
    'Doors: closed properly',
    'Adjust seat, then head restraint',
    'Adjust mirrors: rear-view, then side mirrors',
    'Fasten seatbelt; check it locks',
    'Handbrake on, gear in neutral before starting',
    'Start engine; check warning lights and gauges',
    'Test hooter, indicators, wipers and washers',
    'Test brake lights and headlights (high and low)',
  ]),
  Checklist('observation', 'm11-observation', 'Observation routine', 'Mirrors, blind spots, signals', [
    'Check rear-view mirror',
    'Check the side mirror on the side you are moving to',
    'Check the blind spot over your shoulder',
    'Signal in good time',
    'Check again just before moving',
    'Move off or change lanes smoothly',
    'Cancel the indicator',
    'Scan intersections left, right, left before crossing',
  ]),
  Checklist('alley', 'm12-yard', 'Alley docking', 'Yard test', [
    'Observation routine before moving off',
    'Reverse slowly, steering early',
    'Look back and use mirrors throughout',
    'Do not touch the poles or lines',
    'Stop fully inside the alley',
    'Drive out with observation and signal',
  ]),
  Checklist('parallel', 'm12-yard', 'Parallel parking', 'Yard test', [
    'Stop parallel to the front marker',
    'Observation and signal before reversing',
    'Reverse and turn in at the right point',
    'Straighten without touching the kerb line',
    'Finish within the bay',
    'Pull out with observation and signal',
  ]),
  Checklist('turn', 'm12-yard', 'Turn in the road', 'Yard test', [
    'Observation routine before each move',
    'Turn in the fewest moves allowed',
    'Do not touch the kerb lines',
    'Use clutch control, no stalling',
    'Finish facing the opposite way in the correct lane',
  ]),
  Checklist('incline', 'm12-yard', 'Incline start', 'Yard test', [
    'Stop on the incline with the handbrake on',
    'Observation routine',
    'Find the biting point',
    'Release handbrake without rolling back',
    'Move off smoothly',
  ]),
  Checklist('road', 'm13-road', 'Road test', 'On the road with the examiner', [
    'Keep a safe following distance',
    'Keep to the speed limit and road conditions',
    'Correct lane position at all times',
    'Full stop behind the line at stop signs',
    'Yield correctly at yield signs and traffic circles',
    'Observation and signal for every lane change and turn',
    'Correct procedure at four-way stops',
    'Obey traffic lights and road markings',
    'Smooth gear changes and braking',
    'Hands on the steering wheel at all times',
  ]),
  Checklist('instantfail', 'm14-instant-fail', 'Instant-fail mistakes', 'Know them before test day', [
    'Not stopping fully at a stop sign or red light',
    'Not wearing a seatbelt',
    'Rolling back on the incline',
    'Hitting a pole or the kerb in the yard',
    'Disobeying a traffic sign or signal',
    'Speeding',
    'Failing to yield to pedestrians or traffic with right of way',
    'Any action that makes the examiner intervene',
  ]),
];

List<Checklist> checklistsForModule(String moduleId) =>
    checklists.where((c) => c.moduleId == moduleId).toList();

class DriversTestScreen extends ConsumerStatefulWidget {
  const DriversTestScreen({super.key});

  @override
  ConsumerState<DriversTestScreen> createState() => _DriversTestScreenState();
}

class _DriversTestScreenState extends ConsumerState<DriversTestScreen> {
  String _code = 'B';
  static const _codes = {'A': 'A (BIKE)', 'B': 'B (CAR)', 'C1': 'C1', 'EC': 'C / EC'};

  @override
  Widget build(BuildContext context) {
    final icons = {
      'pretrip': Icons.directions_car,
      'observation': Icons.visibility,
      'alley': Icons.garage,
      'parallel': Icons.local_parking,
      'turn': Icons.u_turn_left,
      'incline': Icons.terrain,
      'road': Icons.alt_route,
      'instantfail': Icons.cancel,
    };
    return Scaffold(
      appBar: const K53TopBar(title: "Driver's test prep"),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
        children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in _codes.entries)
              ChoiceChip(
                label: Text(e.value, style: const TextStyle(fontWeight: FontWeight.w800)),
                selected: _code == e.key,
                selectedColor: K53Colors.yellow,
                side: const BorderSide(color: K53Colors.ink, width: 2),
                onSelected: (_) => setState(() => _code = e.key),
              ),
          ]),
          const SizedBox(height: 14),
          K53Card(
            color: K53Colors.yellow,
            semanticLabel: 'Mock driving test with a friend',
            onTap: () => context.push('/drivers/checklist/mock'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Tag('MOCK DRIVING TEST'),
              const SizedBox(height: 8),
              Text('RUN THE WHOLE TEST WITH A FRIEND', style: K53Style.display(30)),
              const SizedBox(height: 4),
              const Text("They tick faults on this phone while you drive. You get a score sheet like the examiner's.",
                  style: TextStyle(fontWeight: FontWeight.w600)),
            ]),
          ),
          const SectionTitle('Practise each part'),
          for (final c in checklists)
            if (_code != 'A' || c.id != 'alley')
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: K53Card(
                  color: c.id == 'instantfail' ? const Color(0xFFFFE9E9) : K53Colors.white,
                  semanticLabel: '${c.title}, ${c.items.length} checks',
                  onTap: () => context.push('/drivers/checklist/${c.id}'),
                  child: Row(children: [
                    Icon(icons[c.id], size: 30, color: c.id == 'instantfail' ? K53Colors.redDark : K53Colors.ink),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        Text(c.subtitle, style: const TextStyle(fontSize: 12, color: K53Colors.muted)),
                      ]),
                    ),
                    Text('${c.items.length}', style: const TextStyle(fontWeight: FontWeight.w900)),
                  ]),
                ),
              ),
          const SizedBox(height: 6),
          K53Button(
            label: 'Find a driving school',
            onPressed: () => context.go('/schools'),
          ),
          const SizedBox(height: 12),
          const FreeUserBanner(),
        ],
      ),
    );
  }
}

/// Tick each check as OK or fault. 'mock' runs every checklist except the instant-fail list.
class ChecklistScreen extends StatefulWidget {
  const ChecklistScreen({super.key, required this.id});
  final String id;

  @override
  State<ChecklistScreen> createState() => _ChecklistScreenState();
}

class _ChecklistScreenState extends State<ChecklistScreen> {
  late final List<(String, String)> _items = widget.id == 'mock'
      ? [
          for (final c in checklists.where((c) => c.id != 'instantfail'))
            for (final i in c.items) (c.title, i),
        ]
      : [
          for (final c in checklists.where((c) => c.id == widget.id))
            for (final i in c.items) (c.title, i),
        ];

  /// index -> true (OK) / false (fault)
  final _marks = <int, bool>{};

  @override
  Widget build(BuildContext context) {
    final title = widget.id == 'mock'
        ? 'Mock driving test'
        : checklists.firstWhere((c) => c.id == widget.id, orElse: () => checklists.first).title;
    final faults = _marks.values.where((v) => !v).length;
    final done = _marks.length;
    String? lastGroup;

    return Scaffold(
      appBar: K53TopBar(title: title, subtitle: '$done of ${_items.length} checked · $faults faults'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
        children: [
          for (var i = 0; i < _items.length; i++) ...[
            if (widget.id == 'mock' && _items[i].$1 != lastGroup) ...[
              SectionTitle(lastGroup = _items[i].$1),
            ],
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: K53Card(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                color: _marks[i] == null
                    ? K53Colors.white
                    : (_marks[i]! ? const Color(0xFFE6F4EC) : const Color(0xFFFFE9E9)),
                child: Row(children: [
                  Expanded(child: Text(_items[i].$2, style: const TextStyle(fontWeight: FontWeight.w700))),
                  IconButton(
                    tooltip: 'OK',
                    isSelected: _marks[i] == true,
                    icon: Icon(_marks[i] == true ? Icons.check_circle : Icons.check_circle_outline,
                        color: K53Colors.greenDark),
                    onPressed: () => setState(() => _marks[i] = true),
                  ),
                  IconButton(
                    tooltip: 'Fault',
                    isSelected: _marks[i] == false,
                    icon: Icon(_marks[i] == false ? Icons.cancel : Icons.cancel_outlined, color: K53Colors.redDark),
                    onPressed: () => setState(() => _marks[i] = false),
                  ),
                ]),
              ),
            ),
          ],
          const SizedBox(height: 12),
          K53Button(
            label: 'See my score',
            onPressed: () => showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: Text(faults == 0 && done == _items.length ? 'Clean run!' : 'Your score sheet'),
                content: Text(
                  '$done of ${_items.length} checks done.\n$faults fault${faults == 1 ? '' : 's'}.\n\n'
                  '${faults == 0 ? 'Keep practising until it feels automatic.' : 'Watch the lesson for the parts you got wrong, then try again.'}',
                ),
                actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
