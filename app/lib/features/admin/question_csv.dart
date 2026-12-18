import '../../data/models.dart';

/// Columns the bulk import expects, in this order (first row is the header).
const questionCsvColumns = [
  'section', // signs | rules | controls
  'module', // module number 1-9 or module id, e.g. m02-regulatory
  'codes', // learner's codes, e.g. "1 2 3" or "2"
  'question',
  'option_a',
  'option_b',
  'option_c',
  'answer', // A, B or C
  'explanation',
  'image_url', // optional: https://..., or asset:signs/stop.svg
];

const questionCsvTemplate =
    'section,module,codes,question,option_a,option_b,option_c,answer,explanation,image_url\n'
    'signs,2,1 2 3,What does this sign mean?,Stop completely,Slow down,Yield,A,'
    'Stop behind the line even if the road is clear.,asset:signs/stop.svg\n';

/// RFC 4180 CSV: commas, double-quoted fields, "" inside quotes, CRLF or LF.
List<List<String>> parseCsv(String input) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < input.length; i++) {
    final c = input[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < input.length && input[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      row.add(field.toString());
      field.clear();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < input.length && input[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      if (row.any((f) => f.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      field.write(c);
    }
  }
  row.add(field.toString());
  if (row.any((f) => f.trim().isNotEmpty)) rows.add(row);
  return rows;
}

class CsvImportResult {
  const CsvImportResult(this.questions, this.errors);
  final List<Question> questions;

  /// One line per row that could not be imported, e.g. "Row 7: answer must be A, B or C".
  final List<String> errors;
}

/// Turns CSV text into questions. [modules] maps module numbers to ids.
CsvImportResult questionsFromCsv(String text, List<Module> modules) {
  final rows = parseCsv(text.startsWith('\uFEFF') ? text.substring(1) : text);
  final out = <Question>[];
  final errors = <String>[];
  if (rows.isEmpty) return const CsvImportResult([], ['The file is empty.']);

  final header = rows.first.map((h) => h.trim().toLowerCase()).toList();
  int col(String name) => header.indexOf(name);
  for (final required in questionCsvColumns.take(8)) {
    if (col(required) < 0) return CsvImportResult(const [], ['Missing column "$required".']);
  }

  final byNumber = {for (final m in modules) '${m.order}': m.id};
  final ids = modules.map((m) => m.id).toSet();

  for (var r = 1; r < rows.length; r++) {
    final row = rows[r];
    String get(String name) {
      final i = col(name);
      return i >= 0 && i < row.length ? row[i].trim() : '';
    }

    final line = 'Row ${r + 1}';
    final section = TestSection.values.asNameMap()[get('section').toLowerCase()];
    if (section == null) {
      errors.add('$line: section must be signs, rules or controls');
      continue;
    }
    final moduleRaw = get('module');
    final moduleId = byNumber[moduleRaw] ?? (ids.contains(moduleRaw) ? moduleRaw : null);
    if (moduleId == null) {
      errors.add('$line: unknown module "$moduleRaw"');
      continue;
    }
    final text = get('question');
    final options = [get('option_a'), get('option_b'), get('option_c')];
    if (text.isEmpty || options.any((o) => o.isEmpty)) {
      errors.add('$line: question and all three options are required');
      continue;
    }
    final answer = 'ABC'.indexOf(get('answer').toUpperCase());
    if (answer < 0 || get('answer').length != 1) {
      errors.add('$line: answer must be A, B or C');
      continue;
    }
    final codes = get('codes')
        .split(RegExp(r'[\s;,/]+'))
        .where((c) => const {'1', '2', '3'}.contains(c))
        .toSet()
        .toList()
      ..sort();
    final image = get('image_url');
    out.add(Question(
      id: '',
      section: section,
      moduleId: moduleId,
      codes: codes.isEmpty ? const ['1', '2', '3'] : codes,
      text: text,
      options: options,
      answerIndex: answer,
      explanation: get('explanation'),
      imageUrl: image.isEmpty ? null : image,
    ));
  }
  return CsvImportResult(out, errors);
}
