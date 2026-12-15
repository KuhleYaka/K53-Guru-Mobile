import 'dart:math';

import '../../data/models.dart';

/// How many questions each section has and how many you need to pass.
class SectionRule {
  const SectionRule(this.count, this.passMark);
  final int count;
  final int passMark;
}

/// Learner's licence test format. Loaded from Firestore `config/testFormat`
/// so the owner can change it if the DLTC format changes; this is the fallback.
class TestFormat {
  const TestFormat({required this.sections, required this.minutes});

  final Map<TestSection, SectionRule> sections;
  final int minutes;

  int get totalQuestions => sections.values.fold(0, (a, s) => a + s.count);

  static const standard = TestFormat(
    minutes: 60,
    sections: {
      TestSection.signs: SectionRule(28, 23),
      TestSection.rules: SectionRule(28, 22),
      TestSection.controls: SectionRule(8, 6),
    },
  );

  factory TestFormat.fromMap(Map<String, dynamic>? m) {
    if (m == null) return standard;
    final sections = <TestSection, SectionRule>{};
    for (final s in TestSection.values) {
      final v = m[s.name] as Map<String, dynamic>?;
      final fallback = standard.sections[s]!;
      sections[s] = v == null
          ? fallback
          : SectionRule((v['count'] as num).toInt(), (v['passMark'] as num).toInt());
    }
    return TestFormat(sections: sections, minutes: (m['minutes'] as num?)?.toInt() ?? 60);
  }
}

class SectionScore {
  const SectionScore({required this.correct, required this.total, required this.passMark});
  final int correct;
  final int total;
  final int passMark;
  bool get passed => correct >= passMark;
  double get ratio => total == 0 ? 0 : correct / total;
}

class TestResult {
  const TestResult(this.sections, this.mistakes);
  final Map<TestSection, SectionScore> sections;

  /// Questions answered wrong or skipped, for the review screen.
  final List<Question> mistakes;

  /// You must pass every section to pass the K53 learner's test.
  bool get passed => sections.values.every((s) => s.passed);
  int get correct => sections.values.fold(0, (a, s) => a + s.correct);
  int get total => sections.values.fold(0, (a, s) => a + s.total);
  double get ratio => total == 0 ? 0 : correct / total;

  /// The section with the lowest score, to tell the learner what to revise.
  TestSection? get weakest {
    if (sections.isEmpty) return null;
    return sections.entries.reduce((a, b) => a.value.ratio <= b.value.ratio ? a : b).key;
  }
}

abstract final class TestEngine {
  /// Picks a full mock test: the right number of questions per section,
  /// only questions valid for [code], shuffled within each section.
  static List<Question> buildMock(
    List<Question> pool,
    TestFormat format,
    String code, {
    Random? random,
  }) {
    final rnd = random ?? Random();
    final out = <Question>[];
    for (final entry in format.sections.entries) {
      final candidates = pool
          .where((q) => q.section == entry.key && (q.codes.isEmpty || q.codes.contains(code)))
          .toList()
        ..shuffle(rnd);
      out.addAll(candidates.take(entry.value.count));
    }
    return out;
  }

  /// A short quiz on one module.
  static List<Question> buildTopicQuiz(
    List<Question> pool,
    String moduleId,
    String code, {
    int count = 10,
    Random? random,
  }) {
    final rnd = random ?? Random();
    final c = pool
        .where((q) => q.moduleId == moduleId && (q.codes.isEmpty || q.codes.contains(code)))
        .toList()
      ..shuffle(rnd);
    return c.take(count).toList();
  }

  /// [answers] maps question id to the chosen option index.
  /// For a topic quiz pass [format] = null: pass mark is 80% per section.
  static TestResult score(
    List<Question> questions,
    Map<String, int> answers, {
    TestFormat? format,
  }) {
    final correct = <TestSection, int>{};
    final total = <TestSection, int>{};
    final mistakes = <Question>[];
    for (final q in questions) {
      total[q.section] = (total[q.section] ?? 0) + 1;
      if (answers[q.id] == q.answerIndex) {
        correct[q.section] = (correct[q.section] ?? 0) + 1;
      } else {
        mistakes.add(q);
      }
    }
    final sections = <TestSection, SectionScore>{};
    for (final s in total.keys) {
      final t = total[s]!;
      final rule = format?.sections[s];
      // Scale the pass mark if the pool was too small to fill the section.
      final pass = rule == null
          ? (t * 0.8).ceil()
          : (rule.passMark * t / rule.count).ceil();
      sections[s] = SectionScore(correct: correct[s] ?? 0, total: t, passMark: pass);
    }
    return TestResult(sections, mistakes);
  }
}
