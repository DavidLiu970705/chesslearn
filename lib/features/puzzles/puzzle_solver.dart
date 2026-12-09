import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/puzzles/puzzles.dart';
import '../../ui/theme.dart';
import '../board/board_view.dart';

/// Board that plays one puzzle. Reports once: solved cleanly, or failed.
///
/// In timed modes ([failFast]) the first wrong move ends the puzzle; otherwise
/// the user may retry, and the result counts as failed.
class PuzzleSolver extends StatefulWidget {
  const PuzzleSolver({
    super.key,
    required this.puzzle,
    required this.onDone,
    this.failFast = false,
    this.showHint = false,
  });

  final Puzzle puzzle;
  final void Function(bool solved) onDone;
  final bool failFast;
  final bool showHint;

  @override
  State<PuzzleSolver> createState() => PuzzleSolverState();
}

class PuzzleSolverState extends State<PuzzleSolver> {
  late PuzzleRun _run;
  Move? _last;
  bool _reported = false;
  Color? _flash;
  Timer? _flashTimer;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant PuzzleSolver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.puzzle.id != widget.puzzle.id) _reset();
  }

  void _reset() {
    _run = PuzzleRun(widget.puzzle);
    _last = widget.puzzle.lastMoveUci == null
        ? null
        : Move.parse(widget.puzzle.lastMoveUci!);
    _reported = false;
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }

  bool get solved => _run.solved;
  bool get failed => _run.failed;
  PuzzleRun get run => _run;

  /// Marks the puzzle failed and reveals the next correct move.
  Move? revealHint() {
    _run.failed = true;
    setState(() {});
    return _run.hint();
  }

  void _blink(Color c) {
    _flashTimer?.cancel();
    setState(() => _flash = c);
    _flashTimer = Timer(const Duration(milliseconds: 380), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  void _report(bool ok) {
    if (_reported) return;
    _reported = true;
    widget.onDone(ok);
  }

  void _onMove(Move m) {
    if (_run.solved || _reported && widget.failFast) return;
    final ok = _run.userMove(m);
    if (!ok) {
      _blink(Palette.loss);
      if (widget.failFast) _report(false);
      return;
    }
    setState(() => _last = m);
    if (_run.solved) {
      _blink(Palette.win);
      _report(!_run.failed);
      return;
    }
    _blink(Palette.win);
    Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final r = _run.opponentReply();
      setState(() {
        if (r != null) _last = r;
      });
      if (_run.solved) _report(!_run.failed);
    });
  }

  @override
  Widget build(BuildContext context) {
    final userSide = widget.puzzle.position.turn;
    final hint = widget.showHint && !_run.solved ? _run.hint() : null;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _flash?.withValues(alpha: 0.85) ?? Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: BoardView(
        position: _run.position,
        lastMove: _last,
        orientation: userSide,
        onlySide: userSide,
        interactive:
            !_run.solved && _run.step.isEven && !(_reported && widget.failFast),
        onMove: _onMove,
        shapes: {if (hint is NormalMove) bestMoveArrow(hint.uci)},
      ),
    );
  }
}
