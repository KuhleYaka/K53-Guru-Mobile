import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../services/ads.dart';
import '../../services/settings.dart';
import '../../services/speech.dart';
import 'test_engine.dart';

class TestHubScreen extends ConsumerWidget {
  const TestHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final best = ref.watch(sectionBestProvider).valueOrNull ?? const {};
    final format = ref.watch(testFormatProvider).valueOrNull ?? TestFormat.standard;
    final premium = ref.watch(isPremiumProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
          children: [
            Text('TESTS', style: K53Style.display(44)),
            const SizedBox(height: 12),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text("LEARNER'S")),
                ButtonSegment(value: 1, label: Text("DRIVER'S")),
              ],
              selected: const {0},
              onSelectionChanged: (s) {
                if (s.first == 1) context.push('/drivers');
              },
            ),
            const SizedBox(height: 14),
            K53Card(
              color: K53Colors.red,
              semanticLabel: 'Start full mock test, ${format.totalQuestions} questions, ${format.minutes} minutes',
              onTap: () => context.push('/quiz?mode=mock'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Tag('FULL MOCK TEST', color: K53Colors.white, textColor: K53Colors.ink),
                const SizedBox(height: 8),
                Text('SIT THE REAL THING, THE K53 WAY', style: K53Style.display(34, color: K53Colors.white)),
                const SizedBox(height: 6),
                Text(
                  '${format.totalQuestions} questions · ${format.sections.length} sections · '
                  '${format.minutes} min. Pass every section.',
                  style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w600),
                ),
              ]),
            ),
            const SectionTitle('Practise one section'),
            for (final s in TestSection.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: K53Card(
                  semanticLabel: '${s.label} practice, best ${((best[s] ?? 0) * 100).round()} percent',
                  onTap: () => context.push('/quiz?section=${s.name}'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(s.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                      Text('Pass ${format.sections[s]!.passMark}/${format.sections[s]!.count}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 6),
                    K53Progress(best[s] ?? 0, label: s.label),
                  ]),
                ),
              ),
            Row(children: [
              Expanded(
                child: K53Button(label: 'Quiz by topic', onPressed: () => context.push('/syllabus')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: K53Button(
                  label: 'Sign flashcards',
                  background: K53Colors.white,
                  foreground: K53Colors.ink,
                  shadow: K53Colors.ink,
                  onPressed: () => context.push('/signs'),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Text(
              premium
                  ? 'Questions match the computerised DLTC test. Unlimited tests.'
                  : 'Questions match the computerised DLTC test. Free: $freeMockTestsPerMonth mock tests a month.',
              style: const TextStyle(color: K53Colors.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            const FreeUserBanner(),
          ],
        ),
      ),
    );
  }
}

/// Runs a mock test (timed, no feedback until the end) or a practice quiz
/// (instant feedback with the Guru's explanation).
class QuizScreen extends ConsumerStatefulWidget {
  const QuizScreen({super.key, required this.mock, this.moduleId, this.section});
  final bool mock;
  final String? moduleId;
  final TestSection? section;

  @override
  ConsumerState<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends ConsumerState<QuizScreen> {
  List<Question>? _questions;
  TestFormat? _format;
  String? _blocked;
  final _answers = <String, int>{};
  int _i = 0;
  Timer? _timer;
  Duration _left = Duration.zero;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(repoProvider);
    final user = await ref.read(currentUserProvider.future);
    final pool = await ref.read(questionPoolProvider.future);
    final format = await ref.read(testFormatProvider.future);
    final code = user?.licenceCode ?? '2';

    if (widget.mock && !(user?.isPremium ?? false) && user != null) {
      final used = await repo.mockTestsThisMonth(user.uid);
      if (used >= freeMockTestsPerMonth) {
        if (!mounted) return;
        setState(() => _blocked =
            "You've used your $freeMockTestsPerMonth free mock tests this month. Subscribe for unlimited tests.");
        return;
      }
    }

    final List<Question> qs;
    if (widget.mock) {
      qs = TestEngine.buildMock(pool, format, code);
    } else if (widget.moduleId != null) {
      qs = TestEngine.buildTopicQuiz(pool, widget.moduleId!, code);
    } else {
      final s = widget.section ?? TestSection.signs;
      qs = (pool.where((q) => q.section == s && (q.codes.isEmpty || q.codes.contains(code))).toList()
            ..shuffle(Random()))
          .take(20)
          .toList();
    }
    if (!mounted) return;
    setState(() {
      _questions = qs;
      _format = format;
    });
    if (widget.mock && qs.isNotEmpty) {
      _left = Duration(minutes: format.minutes);
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_left.inSeconds <= 1) {
          _submit();
        } else {
          setState(() => _left -= const Duration(seconds: 1));
        }
      });
    }
    _maybeRead();
  }

  void _maybeRead() {
    final qs = _questions;
    if (qs == null || qs.isEmpty || !ref.read(accessSettingsProvider).readAloud) return;
    final q = qs[_i];
    final options = [for (var k = 0; k < q.options.length; k++) '${String.fromCharCode(65 + k)}. ${q.options[k]}'];
    Speech.say('${q.text}. ${options.join('. ')}', ref.read(currentUserProvider).valueOrNull?.language);
  }

  @override
  void dispose() {
    _timer?.cancel();
    Speech.stop();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    _submitting = true;
    _timer?.cancel();
    final qs = _questions!;
    final result = TestEngine.score(qs, _answers, format: widget.mock ? _format : null);
    final uid = ref.read(authProvider).valueOrNull?.uid;
    if (uid != null) {
      await ref.read(repoProvider).saveAttempt(
            uid,
            result,
            kind: widget.mock ? 'mock' : (widget.moduleId != null ? 'topic' : 'section'),
            moduleId: widget.moduleId,
          );
    }
    if (!ref.read(isPremiumProvider)) unawaited(Ads.showInterstitial());
    if (!mounted) return;
    context.pushReplacement('/results',
        extra: ResultsArgs(result: result, mock: widget.mock, moduleId: widget.moduleId, answers: Map.of(_answers)));
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.mock ? 'Mock test' : (widget.section?.label ?? 'Quiz');
    if (_blocked != null) {
      return Scaffold(
        appBar: K53TopBar(title: title),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const GuruPortrait(size: 140),
            const SizedBox(height: 16),
            Text(_blocked!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 20),
            K53Button(label: 'Go unlimited for R60', onPressed: () => context.pushReplacement('/subscribe')),
          ]),
        ),
      );
    }
    final qs = _questions;
    if (qs == null) {
      return Scaffold(appBar: K53TopBar(title: title), body: const Center(child: CircularProgressIndicator(color: K53Colors.ink)));
    }
    if (qs.isEmpty) {
      return Scaffold(
        appBar: K53TopBar(title: title),
        body: const Center(child: Text('Questions for this topic are coming soon.')),
      );
    }

    final q = qs[_i];
    final chosen = _answers[q.id];
    final reveal = !widget.mock && chosen != null;
    final colourBlind = ref.watch(accessSettingsProvider).colourBlindMarks;

    return Scaffold(
      appBar: K53TopBar(
        title: title,
        subtitle: 'Question ${_i + 1} of ${qs.length} · ${q.section.label}',
        actions: [
          if (widget.mock)
            Semantics(
              label: 'Time left ${_left.inMinutes} minutes',
              child: Tag(
                '${_left.inMinutes}:${(_left.inSeconds % 60).toString().padLeft(2, '0')}',
                color: _left.inMinutes < 5 ? K53Colors.red : K53Colors.ink,
                textColor: _left.inMinutes < 5 ? K53Colors.white : K53Colors.yellow,
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: K53Progress((_i + 1) / qs.length, height: 8, label: 'Progress'),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                if (q.imageUrl != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Image.network(q.imageUrl!, height: 150, semanticLabel: 'Sign for this question'),
                    ),
                  ),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(q.text, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, height: 1.3))),
                  IconButton(
                    tooltip: 'Read question aloud',
                    icon: const Icon(Icons.volume_up),
                    onPressed: () {
                      final opts = [for (var k = 0; k < q.options.length; k++) '${String.fromCharCode(65 + k)}. ${q.options[k]}'];
                      Speech.say('${q.text}. ${opts.join('. ')}', ref.read(currentUserProvider).valueOrNull?.language);
                    },
                  ),
                ]),
                const SizedBox(height: 16),
                for (var k = 0; k < q.options.length; k++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _Option(
                      letter: String.fromCharCode(65 + k),
                      text: q.options[k],
                      selected: chosen == k,
                      state: !reveal
                          ? _OptState.neutral
                          : k == q.answerIndex
                              ? _OptState.correct
                              : (k == chosen ? _OptState.wrong : _OptState.neutral),
                      marks: colourBlind,
                      onTap: reveal ? null : () => setState(() => _answers[q.id] = k),
                    ),
                  ),
                if (reveal && q.explanation.isNotEmpty)
                  K53Card(
                    color: K53Colors.asphalt,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const GuruPortrait(size: 48),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text.rich(TextSpan(children: [
                          const TextSpan(text: 'THE GURU SAYS: ', style: TextStyle(color: K53Colors.yellow, fontWeight: FontWeight.w900)),
                          TextSpan(text: q.explanation, style: const TextStyle(color: K53Colors.white)),
                        ])),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Row(children: [
              if (_i > 0)
                SquareIconButton(
                  icon: Icons.chevron_left,
                  label: 'Previous question',
                  onTap: () {
                    setState(() => _i--);
                    _maybeRead();
                  },
                ),
              if (_i > 0) const SizedBox(width: 12),
              Expanded(
                child: K53Button(
                  label: _i == qs.length - 1 ? (widget.mock ? 'Hand in test' : 'Finish') : 'Next',
                  background: _i == qs.length - 1 ? K53Colors.red : K53Colors.ink,
                  foreground: _i == qs.length - 1 ? K53Colors.white : K53Colors.yellow,
                  busy: _submitting,
                  onPressed: () {
                    if (_i == qs.length - 1) {
                      _confirmSubmit(qs.length);
                    } else {
                      setState(() => _i++);
                      _maybeRead();
                    }
                  },
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Future<void> _confirmSubmit(int total) async {
    final unanswered = total - _answers.length;
    if (unanswered > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Hand in now?'),
          content: Text('You have $unanswered unanswered question${unanswered == 1 ? '' : 's'}. They count as wrong.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep going')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hand in')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _submit();
  }
}

enum _OptState { neutral, correct, wrong }

class _Option extends StatelessWidget {
  const _Option({
    required this.letter,
    required this.text,
    required this.selected,
    required this.state,
    required this.marks,
    this.onTap,
  });
  final String letter;
  final String text;
  final bool selected;
  final _OptState state;
  final bool marks;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (state) {
      _OptState.correct => (K53Colors.greenDark, K53Colors.white),
      _OptState.wrong => (K53Colors.redDark, K53Colors.white),
      _OptState.neutral => (selected ? K53Colors.yellow : K53Colors.white, K53Colors.ink),
    };
    final stateLabel = switch (state) {
      _OptState.correct => ', correct answer',
      _OptState.wrong => ', your answer, wrong',
      _OptState.neutral => selected ? ', selected' : '',
    };
    return K53Card(
      color: bg,
      padding: const EdgeInsets.all(12),
      semanticLabel: 'Option $letter: $text$stateLabel',
      onTap: onTap,
      child: Row(children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: K53Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: K53Colors.ink, width: 2),
          ),
          child: Text(letter, style: K53Style.display(22)),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w700))),
        if (marks && state == _OptState.correct) Icon(Icons.check_circle, color: fg),
        if (marks && state == _OptState.wrong) Icon(Icons.cancel, color: fg),
      ]),
    );
  }
}

class ResultsArgs {
  const ResultsArgs({required this.result, required this.mock, this.moduleId, this.answers = const {}});
  final TestResult result;
  final bool mock;
  final String? moduleId;
  final Map<String, int> answers;
}

class ResultsScreen extends StatelessWidget {
  const ResultsScreen({super.key, required this.args});
  final ResultsArgs args;

  @override
  Widget build(BuildContext context) {
    final r = args.result;
    final weakest = r.weakest;
    return Scaffold(
      backgroundColor: r.passed ? const Color(0xFFE6F4EC) : K53Colors.paper,
      appBar: const K53TopBar(title: 'Results'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        children: [
          K53Card(
            child: Row(children: [
              const GuruPortrait(size: 104),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.passed ? 'YOU PASSED!' : 'NOT YET.', style: K53Style.display(44)),
                  Text('${r.correct} of ${r.total} correct (${(r.ratio * 100).round()}%)',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          for (final e in r.sections.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: K53Card(
                semanticLabel:
                    '${e.key.label}: ${e.value.correct} of ${e.value.total}, ${e.value.passed ? 'passed' : 'failed'}, pass mark ${e.value.passMark}',
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(e.key.label, style: const TextStyle(fontWeight: FontWeight.w800))),
                    Tag(e.value.passed ? 'PASS' : 'FAIL',
                        color: e.value.passed ? K53Colors.greenDark : K53Colors.redDark, textColor: K53Colors.white),
                  ]),
                  const SizedBox(height: 6),
                  Text('${e.value.correct}/${e.value.total} · need ${e.value.passMark}'),
                  const SizedBox(height: 6),
                  K53Progress(e.value.ratio, label: e.key.label),
                ]),
              ),
            ),
          if (weakest != null && !r.passed)
            K53Card(
              color: K53Colors.asphalt,
              child: Text.rich(TextSpan(children: [
                const TextSpan(text: 'THE GURU SAYS: ', style: TextStyle(color: K53Colors.yellow, fontWeight: FontWeight.w900)),
                TextSpan(
                  text: 'Work on ${weakest.label.toLowerCase()} next. Watch the lessons, then try again.',
                  style: const TextStyle(color: K53Colors.white),
                ),
              ])),
            ),
          if (r.mistakes.isNotEmpty) ...[
            SectionTitle('Review mistakes (${r.mistakes.length})'),
            for (final q in r.mistakes)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: K53Card(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(q.text, style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    if (args.answers[q.id] != null)
                      Text('Your answer: ${q.options[args.answers[q.id]!]}',
                          style: const TextStyle(color: K53Colors.redDark, fontWeight: FontWeight.w700)),
                    Text('Correct: ${q.options[q.answerIndex]}',
                        style: const TextStyle(color: K53Colors.greenDark, fontWeight: FontWeight.w800)),
                    if (q.explanation.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(q.explanation),
                    ],
                  ]),
                ),
              ),
          ],
          const SizedBox(height: 10),
          K53Button(
            label: 'Try again',
            onPressed: () => context.pushReplacement(
              args.mock ? '/quiz?mode=mock' : (args.moduleId != null ? '/quiz?module=${args.moduleId}' : '/tests'),
            ),
          ),
          const SizedBox(height: 12),
          K53Button(
            label: 'Back to tests',
            background: K53Colors.white,
            foreground: K53Colors.ink,
            shadow: K53Colors.ink,
            onPressed: () => context.go('/tests'),
          ),
        ],
      ),
    );
  }
}
