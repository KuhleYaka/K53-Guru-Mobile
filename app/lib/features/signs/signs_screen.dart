import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../services/speech.dart';

const signCategories = {
  'regulatory': 'Regulatory',
  'warning': 'Warning',
  'guidance': 'Guidance',
  'information': 'Information',
  'temporary': 'Temporary & roadworks',
  'markings': 'Road markings',
  'signals': 'Traffic signals',
};

/// Every sign, marking and signal in the K53 manual: browse, search, flashcards, quiz.
class SignsScreen extends ConsumerStatefulWidget {
  const SignsScreen({super.key, this.category});
  final String? category;

  @override
  ConsumerState<SignsScreen> createState() => _SignsScreenState();
}

class _SignsScreenState extends ConsumerState<SignsScreen> {
  late String? _cat = widget.category;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const K53TopBar(title: 'Sign library', subtitle: 'Every sign, marking and signal'),
      body: AsyncBody(
        value: ref.watch(signsProvider),
        data: (signs) {
          final list = signs
              .where((s) =>
                  (_cat == null || s.category == _cat) &&
                  (_q.isEmpty || s.name.toLowerCase().contains(_q) || s.meaning.toLowerCase().contains(_q)))
              .toList();
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search a sign, e.g. "yield"'),
                onChanged: (v) => setState(() => _q = v.toLowerCase()),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                children: [
                  _chip('All (${signs.length})', null),
                  for (final e in signCategories.entries)
                    _chip('${e.value} (${signs.where((s) => s.category == e.key).length})', e.key),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
              child: Row(children: [
                Expanded(
                  child: K53Button(
                    label: 'Flashcards',
                    onPressed: list.isEmpty
                        ? null
                        : () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => FlashcardsScreen(signs: list..shuffle()),
                            )),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: K53Button(
                    label: 'Sign quiz',
                    background: K53Colors.red,
                    foreground: K53Colors.white,
                    shadow: K53Colors.ink,
                    onPressed: () => context.push('/quiz?section=signs'),
                  ),
                ),
              ]),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 32),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 180,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.82,
                ),
                itemCount: list.length,
                itemBuilder: (_, i) => _SignTile(sign: list[i]),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _chip(String label, String? value) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
          selected: _cat == value,
          selectedColor: K53Colors.yellow,
          side: const BorderSide(color: K53Colors.ink, width: 2),
          onSelected: (_) => setState(() => _cat = value),
        ),
      );
}

class _SignImage extends StatelessWidget {
  const _SignImage(this.sign, {this.size = 90});
  final RoadSign sign;
  final double size;

  @override
  Widget build(BuildContext context) => sign.imageUrl == null
      ? Icon(Icons.signpost, size: size * 0.7)
      : Image.network(sign.imageUrl!, height: size, semanticLabel: sign.name);
}

class _SignTile extends ConsumerWidget {
  const _SignTile({required this.sign});
  final RoadSign sign;

  @override
  Widget build(BuildContext context, WidgetRef ref) => K53Card(
        padding: const EdgeInsets.all(10),
        semanticLabel: sign.name,
        onTap: () => showModalBottomSheet(
          context: context,
          backgroundColor: K53Colors.paper,
          showDragHandle: true,
          builder: (_) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _SignImage(sign, size: 140),
              const SizedBox(height: 12),
              Text(sign.name.toUpperCase(), style: K53Style.display(30), textAlign: TextAlign.center),
              Tag(signCategories[sign.category]?.toUpperCase() ?? sign.category),
              const SizedBox(height: 10),
              Text(sign.meaning, style: const TextStyle(fontSize: 16, height: 1.4), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              K53Button(
                label: 'Read aloud',
                icon: Icons.volume_up,
                onPressed: () => Speech.say('${sign.name}. ${sign.meaning}',
                    ref.read(currentUserProvider).valueOrNull?.language),
              ),
            ]),
          ),
        ),
        child: Column(children: [
          Expanded(child: Center(child: _SignImage(sign))),
          const SizedBox(height: 6),
          Text(sign.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
        ]),
      );
}

/// Tap to flip: sign on the front, meaning on the back.
class FlashcardsScreen extends StatefulWidget {
  const FlashcardsScreen({super.key, required this.signs});
  final List<RoadSign> signs;

  @override
  State<FlashcardsScreen> createState() => _FlashcardsScreenState();
}

class _FlashcardsScreenState extends State<FlashcardsScreen> {
  final _flipped = <int>{};
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: K53TopBar(title: 'Flashcards', subtitle: '${_page + 1} of ${widget.signs.length}'),
      body: PageView.builder(
        itemCount: widget.signs.length,
        onPageChanged: (p) => setState(() => _page = p),
        itemBuilder: (_, i) {
          final s = widget.signs[i];
          final back = _flipped.contains(i);
          return Padding(
            padding: const EdgeInsets.all(24),
            child: K53Card(
              color: back ? K53Colors.yellow : K53Colors.white,
              semanticLabel: back ? '${s.name}. ${s.meaning}' : 'Sign card. Tap to see the meaning.',
              onTap: () => setState(() => back ? _flipped.remove(i) : _flipped.add(i)),
              child: Center(
                child: back
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(s.name.toUpperCase(), style: K53Style.display(36), textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        Text(s.meaning, style: const TextStyle(fontSize: 18, height: 1.4), textAlign: TextAlign.center),
                      ])
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        _SignImage(s, size: 200),
                        const SizedBox(height: 18),
                        const Text('Tap to flip', style: TextStyle(fontWeight: FontWeight.w800)),
                      ]),
              ),
            ),
          );
        },
      ),
    );
  }
}
