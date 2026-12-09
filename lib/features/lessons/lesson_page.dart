import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/lessons/lessons.dart';
import '../../core/puzzles/puzzles.dart';
import '../../ui/layout.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../board/board_view.dart';
import '../puzzles/puzzles_page.dart';
import 'practice_page.dart';

Color sectionColor(LessonSection s) => switch (s) {
  LessonSection.middlegame => Palette.middlegame,
  LessonSection.endgame => Palette.endgame,
};

/// Walks through a lesson one step at a time. Steps with a task wait for the
/// learner to play one of the accepted moves.
class LessonPage extends StatefulWidget {
  const LessonPage({super.key, required this.lesson});
  final Lesson lesson;

  @override
  State<LessonPage> createState() => _LessonPageState();
}

class _LessonPageState extends State<LessonPage> {
  int _i = 0;
  Position? _played; // position after the learner's move on a task step
  Move? _playedMove;
  bool? _correct;

  LessonStep get _step => widget.lesson.steps[_i];
  bool get _last => _i == widget.lesson.steps.length - 1;
  bool get _blocked => _step.task != null && _correct != true;

  void _go(int i) {
    setState(() {
      _i = i;
      _played = null;
      _playedMove = null;
      _correct = null;
    });
    if (i == widget.lesson.steps.length - 1 &&
        widget.lesson.steps[i].task == null) {
      context.read<AppState>().markLesson(widget.lesson.id, 1);
    }
  }

  void _onMove(Move m) {
    final pos = _step.position;
    final ok =
        _step.task!.contains(m.uci) || _step.task!.contains(_normalise(pos, m));
    setState(() {
      _played = pos.play(m);
      _playedMove = m;
      _correct = ok;
    });
    if (ok && _last) context.read<AppState>().markLesson(widget.lesson.id, 1);
    if (!ok) {
      Future.delayed(const Duration(milliseconds: 900), () {
        if (mounted && _correct == false) {
          setState(() {
            _played = null;
            _playedMove = null;
          });
        }
      });
    }
  }

  /// Castling is reported as king-takes-rook by chessground; accept e1g1 too.
  String _normalise(Position pos, Move m) {
    if (m is NormalMove &&
        pos.board.kingOf(pos.turn) == m.from &&
        pos.board.rooks.has(m.to) &&
        pos.board.bySide(pos.turn).has(m.to)) {
      final rank = m.from.rank;
      final toFile = m.to.file > m.from.file ? File.g : File.c;
      return NormalMove(from: m.from, to: Square.fromCoords(toFile, rank)).uci;
    }
    return m.uci;
  }

  Set<Shape> _arrows() {
    if (_played != null) return const {};
    return {
      for (final a in _step.arrows)
        Arrow(
          color: sectionColor(widget.lesson.section).withValues(alpha: 0.8),
          orig: Square.fromName(a.substring(0, 2)),
          dest: Square.fromName(a.substring(2, 4)),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    final accent = sectionColor(l.section);
    final pos = _played ?? _step.position;
    final orientation =
        l.practice?.userSide ??
        (_step.task != null ? _step.position.turn : Side.white);
    final board = BoardView(
      position: pos,
      lastMove: _playedMove ?? _step.lastMove,
      orientation: orientation,
      interactive: _step.task != null && _correct != true && _played == null,
      onlySide: _step.position.turn,
      shapes: _arrows(),
      onMove: _onMove,
    );

    final side = ListView(
      padding: const EdgeInsets.fromLTRB(4, 16, 16, 24),
      children: [
        Row(
          children: [
            Tag(l.level, color: accent),
            const SizedBox(width: 8),
            Text(
              '第 ${_i + 1} / ${l.steps.length} 步',
              style: const TextStyle(color: Palette.muted),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _StepDots(count: l.steps.length, index: _i, color: accent),
        const SizedBox(height: 16),
        Text(_step.text, style: const TextStyle(fontSize: 16, height: 1.6)),
        if (_step.task != null) ...[
          const SizedBox(height: 16),
          _TaskBanner(
            correct: _correct,
            doneText: _step.taskDone,
            color: accent,
          ),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _i == 0 ? null : () => _go(_i - 1),
              icon: const Icon(Icons.chevron_left),
              label: const Text('上一步'),
            ),
            const SizedBox(width: 10),
            if (!_last)
              FilledButton.icon(
                onPressed: _blocked ? null : () => _go(_i + 1),
                icon: const Icon(Icons.chevron_right),
                label: const Text('下一步'),
              ),
          ],
        ),
        if (_last && !_blocked) ...[
          const SizedBox(height: 24),
          Panel(
            title: '學完了，接著練習',
            accent: accent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (l.practice != null) ...[
                  Text(
                    l.practice!.text,
                    style: const TextStyle(color: Palette.muted),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PracticePage(lesson: l),
                      ),
                    ),
                    icon: const Icon(Icons.smart_toy_outlined),
                    label: Text(
                      l.practice!.goal == PracticeGoal.win
                          ? '對 Stockfish 下贏它'
                          : '對 Stockfish 守和',
                    ),
                  ),
                ],
                if (l.puzzleTheme != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => RatedPuzzlePage(theme: l.puzzleTheme!),
                      ),
                    ),
                    icon: const Icon(Icons.extension_outlined),
                    label: Text(
                      '做「${puzzleThemes[l.puzzleTheme] ?? l.puzzleTheme}」謎題',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text(l.title)),
      body: splitLayout(board: board, side: side),
    );
  }
}

class _StepDots extends StatelessWidget {
  const _StepDots({
    required this.count,
    required this.index,
    required this.color,
  });
  final int count, index;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < count; i++)
        Expanded(
          child: Container(
            height: 4,
            margin: const EdgeInsets.only(right: 4),
            decoration: BoxDecoration(
              color: i <= index ? color : Palette.line,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
    ],
  );
}

class _TaskBanner extends StatelessWidget {
  const _TaskBanner({
    required this.correct,
    required this.doneText,
    required this.color,
  });
  final bool? correct;
  final String? doneText;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final (icon, text, c) = switch (correct) {
      null => (Icons.touch_app_outlined, '在棋盤上走出你的答案。', color),
      true => (Icons.check_circle, doneText ?? '正確！', Palette.win),
      false => (Icons.close, '不是這步，再想想。', Palette.loss),
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: c, width: 3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(height: 1.5))),
        ],
      ),
    );
  }
}
