import 'package:flutter_test/flutter_test.dart';
import 'package:k53_guru/data/models.dart';
import 'package:k53_guru/features/admin/question_csv.dart';

const modules = [
  Module(id: 'm02-regulatory', order: 2, title: 'Regulatory signs', subtitle: '', track: Track.learners),
  Module(id: 'm08-rules', order: 8, title: 'Rules', subtitle: '', track: Track.learners),
];

void main() {
  test('parses quotes, commas and escaped quotes', () {
    final rows = parseCsv('a,"b, c","say ""hi"""\r\n1,2,3\n');
    expect(rows, [
      ['a', 'b, c', 'say "hi"'],
      ['1', '2', '3'],
    ]);
  });

  test('the template imports cleanly', () {
    final r = questionsFromCsv(questionCsvTemplate, modules);
    expect(r.errors, isEmpty);
    expect(r.questions.single.moduleId, 'm02-regulatory');
    expect(r.questions.single.answerIndex, 0);
    expect(r.questions.single.codes, ['1', '2', '3']);
    expect(r.questions.single.imageUrl, 'asset:signs/stop.svg');
  });

  test('reports bad rows and keeps good ones', () {
    const csv = 'section,module,codes,question,option_a,option_b,option_c,answer,explanation\n'
        'rules,8,2,Speed limit in town?,60,80,100,A,Built-up areas are 60.\n'
        'rules,8,2,Missing answer,a,b,c,D,\n'
        'colours,8,2,Bad section,a,b,c,A,\n'
        'rules,99,2,Bad module,a,b,c,A,\n';
    final r = questionsFromCsv(csv, modules);
    expect(r.questions.length, 1);
    expect(r.questions.single.codes, ['2']);
    expect(r.errors.length, 3);
    expect(r.errors.first, startsWith('Row 3'));
  });

  test('missing column is reported', () {
    final r = questionsFromCsv('section,module\nrules,8\n', modules);
    expect(r.questions, isEmpty);
    expect(r.errors.single, contains('codes'));
  });
}
