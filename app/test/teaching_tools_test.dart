import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:k53_guru/data/models.dart';
import 'package:k53_guru/features/classes/teaching_tools.dart';

void main() {
  test('whiteboard strokes survive the trip to other learners', () {
    final s = Stroke(0xFFD7141A, 3.5, [const Offset(0.1, 0.2), const Offset(0.5, 0.75)]);
    final back = Stroke.fromJson(s.toJson());
    expect(back.color, s.color);
    expect(back.width, 3.5);
    expect(back.points, [const Offset(0.1, 0.2), const Offset(0.5, 0.75)]);
  });

  test('live quiz counts votes', () {
    const q = Question(
      id: 'q', section: TestSection.rules, moduleId: 'm', codes: ['2'],
      text: 'Speed in town?', options: ['60', '80', '100'], answerIndex: 0,
    );
    final p = LivePoll(q)
      ..votes[0] += 3
      ..votes[2] += 1;
    expect(p.total, 4);
  });
}
