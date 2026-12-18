import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';

// ---------------------------------------------------------------------------
// Whiteboard: the Guru draws, everyone in class sees it live.
// Points are stored 0..1 so the drawing fits any screen size.
// ---------------------------------------------------------------------------

class Stroke {
  Stroke(this.color, this.width, [List<Offset>? points]) : points = points ?? [];
  final int color;
  final double width;
  final List<Offset> points;

  Map<String, dynamic> toJson() => {
        'c': color,
        'w': width,
        'p': [for (final p in points) ...[(p.dx * 1000).round(), (p.dy * 1000).round()]],
      };

  factory Stroke.fromJson(Map<String, dynamic> m) {
    final raw = (m['p'] as List).cast<num>();
    return Stroke(
      (m['c'] as num).toInt(),
      (m['w'] as num).toDouble(),
      [for (var i = 0; i + 1 < raw.length; i += 2) Offset(raw[i] / 1000, raw[i + 1] / 1000)],
    );
  }
}

class Whiteboard extends StatefulWidget {
  const Whiteboard({
    super.key,
    required this.strokes,
    required this.canDraw,
    this.onStroke,
    this.onClear,
  });

  final List<Stroke> strokes;
  final bool canDraw;
  final void Function(Stroke)? onStroke;
  final VoidCallback? onClear;

  @override
  State<Whiteboard> createState() => _WhiteboardState();
}

class _WhiteboardState extends State<Whiteboard> {
  static const _colors = [0xFF111111, 0xFFD7141A, 0xFF1F5FD6, 0xFF0B7A3B];
  int _color = _colors.first;
  bool _thick = false;
  Stroke? _current;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: K53Colors.white,
        child: Stack(children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (_, c) {
                Offset norm(Offset p) =>
                    Offset((p.dx / c.maxWidth).clamp(0, 1), (p.dy / c.maxHeight).clamp(0, 1));
                return GestureDetector(
                  onPanStart: !widget.canDraw
                      ? null
                      : (d) => setState(() => _current = Stroke(_color, _thick ? 8 : 3.5, [norm(d.localPosition)])),
                  onPanUpdate: !widget.canDraw
                      ? null
                      : (d) => setState(() => _current?.points.add(norm(d.localPosition))),
                  onPanEnd: !widget.canDraw
                      ? null
                      : (_) {
                          final s = _current;
                          if (s != null && s.points.length > 1) widget.onStroke?.call(s);
                          setState(() => _current = null);
                        },
                  child: CustomPaint(
                    painter: _BoardPainter([...widget.strokes, if (_current != null) _current!]),
                    size: Size.infinite,
                  ),
                );
              },
            ),
          ),
          if (widget.strokes.isEmpty && _current == null)
            IgnorePointer(
              child: Center(
                child: Text(widget.canDraw ? 'Draw here' : 'The Guru’s whiteboard',
                    style: const TextStyle(color: K53Colors.muted, fontWeight: FontWeight.w700)),
              ),
            ),
          if (widget.canDraw)
            Positioned(
              left: 8,
              top: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: K53Colors.paper,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: K53Colors.ink, width: 2),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final c in _colors)
                    GestureDetector(
                      onTap: () => setState(() => _color = c),
                      child: Container(
                        margin: const EdgeInsets.all(3),
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: Color(c),
                          shape: BoxShape.circle,
                          border: Border.all(color: _color == c ? K53Colors.yellow : K53Colors.white, width: 3),
                        ),
                      ),
                    ),
                  TextButton(
                    onPressed: () => setState(() => _thick = !_thick),
                    child: Text(_thick ? 'THICK' : 'THIN',
                        style: const TextStyle(fontWeight: FontWeight.w900, color: K53Colors.ink)),
                  ),
                  TextButton(
                    onPressed: widget.onClear,
                    child: const Text('CLEAR', style: TextStyle(fontWeight: FontWeight.w900, color: K53Colors.redDark)),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.strokes);
  final List<Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      if (s.points.length < 2) continue;
      final paint = Paint()
        ..color = Color(s.color)
        ..strokeWidth = s.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(s.points.first.dx * size.width, s.points.first.dy * size.height);
      for (final p in s.points.skip(1)) {
        path.lineTo(p.dx * size.width, p.dy * size.height);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_BoardPainter old) => true;
}

// ---------------------------------------------------------------------------
// Live quiz: the Guru pushes a K53 question; learners answer; results show live.
// ---------------------------------------------------------------------------

class LivePoll {
  LivePoll(this.question) : votes = List.filled(question.options.length, 0);
  final Question question;
  final List<int> votes;
  int? myAnswer;
  bool revealed = false;

  int get total => votes.fold(0, (a, b) => a + b);
}

/// Card shown over the stage while a quiz question is open.
class PollCard extends StatelessWidget {
  const PollCard({super.key, required this.poll, required this.isHost, this.onAnswer, this.onReveal, this.onClose});
  final LivePoll poll;
  final bool isHost;
  final void Function(int)? onAnswer;
  final VoidCallback? onReveal;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final q = poll.question;
    final showResults = isHost || poll.myAnswer != null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: K53Style.card(color: K53Colors.paper),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Tag('LIVE QUIZ'),
          const Spacer(),
          if (isHost) Text('${poll.total} answered', style: const TextStyle(fontWeight: FontWeight.w800)),
          if (onClose != null)
            IconButton(tooltip: 'Close quiz', icon: const Icon(Icons.close), onPressed: onClose),
        ]),
        if (q.imageUrl != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Center(child: K53Image(q.imageUrl!, height: 90))),
        const SizedBox(height: 6),
        Text(q.text, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        const SizedBox(height: 8),
        for (var i = 0; i < q.options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              onTap: poll.myAnswer == null && !isHost ? () => onAnswer?.call(i) : null,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                decoration: BoxDecoration(
                  color: poll.revealed && i == q.answerIndex
                      ? const Color(0xFFD4EFDD)
                      : (poll.myAnswer == i ? K53Colors.yellow : K53Colors.white),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: K53Colors.ink, width: 2),
                ),
                child: Stack(children: [
                  if (showResults && poll.total > 0)
                    Positioned.fill(
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: poll.votes[i] / poll.total,
                        child: Container(
                          decoration: BoxDecoration(
                            color: K53Colors.yellow.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      Text('${String.fromCharCode(65 + i)}. ', style: const TextStyle(fontWeight: FontWeight.w900)),
                      Expanded(child: Text(q.options[i], style: const TextStyle(fontWeight: FontWeight.w700))),
                      if (showResults && poll.total > 0)
                        Text('${(poll.votes[i] * 100 / poll.total).round()}%',
                            style: const TextStyle(fontWeight: FontWeight.w900)),
                      if (poll.revealed && i == q.answerIndex)
                        const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check_circle, color: K53Colors.greenDark)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        if (poll.revealed && q.explanation.isNotEmpty)
          Text(q.explanation, style: const TextStyle(fontSize: 13)),
        if (isHost && !poll.revealed)
          FilledButton(onPressed: onReveal, child: const Text('SHOW THE ANSWER')),
        if (!isHost && poll.myAnswer == null)
          const Text('Tap your answer', textAlign: TextAlign.center, style: TextStyle(color: K53Colors.muted)),
      ]),
    );
  }
}

/// Lets the Guru pick a question from the bank to ask the class.
Future<Question?> pickQuizQuestion(BuildContext context, List<Question> pool) {
  return showModalBottomSheet<Question>(
    context: context,
    isScrollControlled: true,
    backgroundColor: K53Colors.paper,
    showDragHandle: true,
    builder: (_) => SizedBox(
      height: MediaQuery.of(context).size.height * 0.7,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        children: [
          Text('ASK THE CLASS', style: K53Style.display(26)),
          const Text('Pick a question. Everyone answers on their phone and you see the results live.'),
          const SizedBox(height: 8),
          for (final q in pool)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: q.imageUrl != null ? SizedBox(width: 44, child: K53Image(q.imageUrl!, height: 40)) : const Icon(Icons.quiz),
              title: Text(q.text, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(q.section.label),
              onTap: () => Navigator.pop(context, q),
            ),
        ],
      ),
    ),
  );
}
