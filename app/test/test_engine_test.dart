import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:k53_guru/data/models.dart';
import 'package:k53_guru/features/tests/test_engine.dart';

Question q(String id, TestSection s, {List<String> codes = const ['1', '2', '3'], String module = 'm'}) => Question(
      id: id,
      section: s,
      moduleId: module,
      codes: codes,
      text: 'Q$id',
      options: const ['a', 'b', 'c'],
      answerIndex: 0,
    );

List<Question> pool() => [
      for (var i = 0; i < 40; i++) q('s$i', TestSection.signs),
      for (var i = 0; i < 40; i++) q('r$i', TestSection.rules),
      for (var i = 0; i < 12; i++) q('c$i', TestSection.controls, codes: const ['2']),
      for (var i = 0; i < 12; i++) q('m$i', TestSection.controls, codes: const ['1']),
    ];

void main() {
  group('buildMock', () {
    test('uses the official section sizes: 28 + 28 + 8 = 64', () {
      final t = TestEngine.buildMock(pool(), TestFormat.standard, '2', random: Random(1));
      expect(t.length, 64);
      expect(t.where((x) => x.section == TestSection.signs).length, 28);
      expect(t.where((x) => x.section == TestSection.rules).length, 28);
      expect(t.where((x) => x.section == TestSection.controls).length, 8);
    });

    test('only includes questions for the learner\'s code', () {
      final t = TestEngine.buildMock(pool(), TestFormat.standard, '1', random: Random(1));
      expect(t.where((x) => x.section == TestSection.controls).every((x) => x.codes.contains('1')), isTrue);
    });

    test('never repeats a question', () {
      final t = TestEngine.buildMock(pool(), TestFormat.standard, '2');
      expect(t.map((x) => x.id).toSet().length, t.length);
    });
  });

  group('score', () {
    test('passes only when every section passes', () {
      final t = TestEngine.buildMock(pool(), TestFormat.standard, '2', random: Random(2));
      // Answer everything right except 6 signs questions -> 22/28 signs (needs 23).
      final answers = {for (final x in t) x.id: 0};
      final signs = t.where((x) => x.section == TestSection.signs).take(6);
      for (final x in signs) {
        answers[x.id] = 1;
      }
      final r = TestEngine.score(t, answers, format: TestFormat.standard);
      expect(r.sections[TestSection.signs]!.correct, 22);
      expect(r.sections[TestSection.signs]!.passed, isFalse);
      expect(r.sections[TestSection.rules]!.passed, isTrue);
      expect(r.passed, isFalse);
      expect(r.weakest, TestSection.signs);
      expect(r.mistakes.length, 6);
    });

    test('exact pass marks pass', () {
      final t = TestEngine.buildMock(pool(), TestFormat.standard, '2', random: Random(3));
      final answers = <String, int>{};
      final need = {TestSection.signs: 23, TestSection.rules: 22, TestSection.controls: 6};
      for (final s in TestSection.values) {
        for (final x in t.where((x) => x.section == s).take(need[s]!)) {
          answers[x.id] = 0;
        }
      }
      expect(TestEngine.score(t, answers, format: TestFormat.standard).passed, isTrue);
    });

    test('unanswered questions count as wrong', () {
      final t = [q('1', TestSection.rules), q('2', TestSection.rules)];
      final r = TestEngine.score(t, {'1': 0});
      expect(r.correct, 1);
      expect(r.mistakes.single.id, '2');
    });

    test('topic quiz pass mark is 80%', () {
      final t = [for (var i = 0; i < 10; i++) q('$i', TestSection.rules)];
      final eight = {for (var i = 0; i < 8; i++) '$i': 0};
      final seven = {for (var i = 0; i < 7; i++) '$i': 0};
      expect(TestEngine.score(t, eight).passed, isTrue);
      expect(TestEngine.score(t, seven).passed, isFalse);
    });
  });

  test('TestFormat.fromMap falls back to the standard format', () {
    final f = TestFormat.fromMap({'minutes': 50, 'signs': {'count': 30, 'passMark': 25}});
    expect(f.minutes, 50);
    expect(f.sections[TestSection.signs]!.count, 30);
    expect(f.sections[TestSection.rules]!.passMark, 22);
  });
}
