import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:chessground/chessground.dart' show PieceWidget;
import 'package:dartchess/dartchess.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/analysis/accuracy.dart';
import '../../core/analysis/game_analysis.dart';
import '../../core/chess_utils.dart';
import '../../core/engine/engine.dart';
import '../../core/engine/uci.dart';
import '../../core/move_tree.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../board/board_view.dart';

/// Board + engine + move table with side lines. Layout is fixed: nothing moves
/// when the selected move changes.
///
/// Playing a move that isn't in the game creates a side line; while you are on
/// a side line the board is dimmed slightly.
class AnalysisBoard extends StatefulWidget {
  const AnalysisBoard({
    super.key,
    required this.tree,
    this.analysis,
    this.orientation = Side.white,
    this.whiteLabel,
    this.blackLabel,
    this.resultLabel,
    this.startAtEnd = false,
    this.onPathChanged,
    this.summary,
    this.lockMainline = false,
  });

  final MoveTree tree;

  /// The mainline is a recorded game: its moves cannot be deleted. Moves the
  /// user plays themselves can be taken back (Ctrl+Z) or deleted.
  final bool lockMainline;

  /// Engine review of the mainline (from the game analyser), if any.
  final GameAnalysis? analysis;
  final Side orientation;
  final String? whiteLabel;
  final String? blackLabel;
  final String? resultLabel;
  final bool startAtEnd;
  final void Function(List<String> sans)? onPathChanged;

  /// Game summary (accuracy, move counts) shown on its own tab of the side
  /// panel, before the move-by-move review.
  final Widget? summary;

  @override
  State<AnalysisBoard> createState() => AnalysisBoardState();
}

class AnalysisBoardState extends State<AnalysisBoard> {
  late MoveNode _current;
  late Side _orientation = widget.orientation;
  bool _engineOn = false;
  EngineEval? _eval;
  String? _engineMsg;
  Timer? _debounce;
  int _token = 0;
  final _focus = FocusNode();
  final _tableScroll = ScrollController();
  final _selectedKey = GlobalKey();
  late final AppState _app;
  late bool _showSummary = widget.summary != null;

  MoveNode get current => _current;

  @override
  void initState() {
    super.initState();
    _app = context.read<AppState>();
    _current = widget.startAtEnd && widget.tree.mainline.isNotEmpty
        ? widget.tree.mainline.last
        : widget.tree.root;
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _debounce?.cancel();
    if (_engineOn) _app.runningEngine?.stop();
    _token++;
    _focus.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  /// The piece the board is sliding right now (one step forward or back),
  /// for the motion-blur trail.
  ({Piece piece, Square from, Square to, int id})? _trail;
  int _trailId = 0;

  void goTo(MoveNode n, {bool trail = true}) {
    final old = _current;
    ({Piece piece, Square from, Square to, int id})? t;
    if (trail && n.parent == old && n.move is NormalMove) {
      final m = n.move! as NormalMove;
      final p = n.position.board.pieceAt(m.to);
      if (p != null) t = (piece: p, from: m.from, to: m.to, id: ++_trailId);
    } else if (trail && old.parent == n && old.move is NormalMove) {
      final m = old.move! as NormalMove;
      final p = n.position.board.pieceAt(m.from);
      if (p != null) t = (piece: p, from: m.to, to: m.from, id: ++_trailId);
    }
    // Castling moves two pieces; leave those to the board alone.
    if (t != null &&
        t.piece.role == Role.king &&
        (t.from.file.value - t.to.file.value).abs() > 1) {
      t = null;
    }
    setState(() {
      _current = n;
      _trail = t;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelected());
    widget.onPathChanged?.call(n.sanPath);
    _scheduleEngine();
  }

  /// Keeps the selected move visible in the move table.
  void _revealSelected({bool retried = false}) {
    if (!mounted || !_tableScroll.hasClients) return;
    final ctx = _selectedKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: const Duration(milliseconds: 150),
      );
      return;
    }
    if (retried || _current.isRoot) return;
    // Row not built yet (lazy list): jump near it, then align precisely.
    final rows = buildMoveRows(widget.tree);
    final i = rows.indexWhere(
      (r) => switch (r) {
        PairRow() => r.white == _current || r.black == _current,
        VariationRow() => r.moves.contains(_current),
      },
    );
    if (i < 0) return;
    final pos = _tableScroll.position;
    _tableScroll.jumpTo(
      (i * 30.0 - pos.viewportDimension / 2).clamp(0, pos.maxScrollExtent),
    );
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _revealSelected(retried: true),
    );
  }

  void _onBoardMove(Move m) {
    final n = widget.tree.play(_current, m);
    // A dragged piece is already where it belongs: no trail.
    if (n != null) goTo(n, trail: false);
  }

  /// A move of the recorded game (cannot be deleted or replaced).
  bool _isLocked(MoveNode n) => widget.lockMainline && n.isMainline;

  bool _canDelete(MoveNode n) => !n.isRoot && !_isLocked(n);

  /// Deletes [n] and everything after it.
  void _deleteFrom(MoveNode n) {
    if (!_canDelete(n)) return;
    final back = n.parent!;
    final onPath = _current == n || _current.pathFromRoot.contains(n);
    setState(() => widget.tree.delete(n));
    if (onPath) goTo(back);
  }

  /// Takes back the move on the board if it is the user's own last move,
  /// otherwise just steps back.
  void _undo() {
    if (_current.isRoot) return;
    if (_canDelete(_current)) {
      _deleteFrom(_current);
    } else {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('這是對局的原始走法，不能撤銷（自己走的棋才可以）'),
            duration: Duration(seconds: 2),
          ),
        );
    }
  }

  /// Keyboard shortcuts work wherever focus is on this page (the move list,
  /// a button...), except while typing in a text field or under a dialog.
  bool _onKey(KeyEvent e) {
    if (!mounted || (e is! KeyDownEvent && e is! KeyRepeatEvent)) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    if (!TickerMode.valuesOf(context).enabled) return false; // hidden tab
    final focused = FocusManager.instance.primaryFocus?.context?.widget;
    if (focused is EditableText) return false;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _prev();
      case LogicalKeyboardKey.arrowRight:
        _next();
      case LogicalKeyboardKey.home:
        _first();
      case LogicalKeyboardKey.end:
        _last();
      case LogicalKeyboardKey.keyZ
          when HardwareKeyboard.instance.isControlPressed:
        _undo();
      case LogicalKeyboardKey.backspace || LogicalKeyboardKey.delete:
        _undo();
      default:
        return false;
    }
    return true;
  }

  Future<void> _moveMenu(MoveNode n, Offset at) async {
    final canPromote = !n.isMainline;
    final canDelete = _canDelete(n);
    if (!canPromote && !canDelete) return;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: [
        if (canPromote)
          const PopupMenuItem(
            value: 'promote',
            child: ListTile(
              dense: true,
              leading: Icon(Icons.vertical_align_top),
              title: Text('設為主線'),
            ),
          ),
        if (canDelete)
          const PopupMenuItem(
            value: 'delete',
            child: ListTile(
              dense: true,
              leading: Icon(Icons.delete_outline),
              title: Text('從這步刪除（含之後的棋）'),
            ),
          ),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'promote':
        setState(() => widget.tree.promote(n));
      case 'delete':
        _deleteFrom(n);
    }
  }

  void _prev() {
    if (_current.parent != null) goTo(_current.parent!);
  }

  void _next() {
    if (_current.children.isNotEmpty) goTo(_current.children.first);
  }

  void _first() => goTo(widget.tree.root);

  void _last() {
    var n = _current;
    while (n.children.isNotEmpty) {
      n = n.children.first;
    }
    goTo(n);
  }

  // ---- engine

  void _scheduleEngine() {
    if (!_engineOn) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), _runEngine);
  }

  Future<void> _runEngine() async {
    final pos = _current.position;
    final my = ++_token;
    setState(() => _eval = null);
    if (pos.isGameOver) return;
    final app = context.read<AppState>();
    if (app.analysingGameId != null) {
      setState(() => _engineMsg = '正在背景分析對局，完成後即可開啟');
      return;
    }
    try {
      final engine = await app.engine();
      engine.cancelPending();
      engine.stop();
      await engine.analyse(
        pos.fen,
        depth: null, // until the position changes
        multiPv: 3,
        onProgress: (e) {
          if (mounted && my == _token) setState(() => _eval = e);
        },
      );
    } on StateError {
      // superseded
    } catch (e) {
      if (mounted && my == _token) setState(() => _engineMsg = '引擎無法啟動：$e');
    }
  }

  void _toggleEngine(bool on) {
    setState(() {
      _engineOn = on;
      _engineMsg = null;
      _eval = null;
    });
    if (on) {
      _scheduleEngine();
    } else {
      _token++;
      _app.runningEngine?.stop();
    }
  }

  AnalyzedMove? _annotation(MoveNode n) {
    final a = widget.analysis;
    if (a == null || n.isRoot || !n.isMainline || n.ply > a.moves.length) {
      return null;
    }
    return a.moves[n.ply - 1];
  }

  /// Engine suggestion for the position on the board, from the stored review.
  AnalyzedMove? get _nextAnnotation {
    final a = widget.analysis;
    if (a == null || !_current.isMainline || _current.ply >= a.moves.length) {
      return null;
    }
    return a.moves[_current.ply];
  }

  @override
  Widget build(BuildContext context) {
    final onVariation = !_current.isMainline;
    final best = _engineOn ? _eval?.bestMove : _nextAnnotation?.bestUci;
    final board = Stack(
      children: [
        BoardView(
          position: _current.position,
          orientation: _orientation,
          lastMove: _current.move,
          lastMoveColor: _annotation(_current) == null
              ? null
              : moveClassColor(_annotation(_current)!.classification),
          onMove: _onBoardMove,
          shapes: {if (best != null) bestMoveArrow(best)},
          maxSize: 900,
        ),
        if (onVariation)
          const Positioned.fill(
            child: IgnorePointer(child: ColoredBox(color: Color(0x47131A21))),
          ),
        ?_trailOverlay(),
        ?_classBadge(),
      ],
    );

    return Focus(
      focusNode: _focus,
      autofocus: true,
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth > 860;
          final panel = _panel(onVariation, wide: wide);
          if (wide) {
            final boardSize = (c.maxHeight - 72).clamp(240.0, c.maxWidth - 470);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
                  child: SizedBox(
                    width: boardSize + 30,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 30),
                          child: _playerBar(top: true),
                        ),
                        Row(
                          children: [
                            _EvalBar(
                              score: _shownScore,
                              orientation: _orientation,
                              height: boardSize,
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: boardSize,
                              height: boardSize,
                              child: board,
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 30),
                          child: _playerBar(top: false),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(child: panel),
              ],
            );
          }
          final boardSize = c.maxWidth.clamp(0.0, c.maxHeight * 0.55);
          return Column(
            children: [
              _engineStrip(compact: true),
              SizedBox(width: boardSize, height: boardSize, child: board),
              Expanded(child: panel),
            ],
          );
        },
      ),
    );
  }

  Widget _playerBar({required bool top}) {
    final whiteOnBottom = _orientation == Side.white;
    final showWhite = top ? !whiteOnBottom : whiteOnBottom;
    final label = showWhite ? widget.whiteLabel : widget.blackLabel;
    if (label == null) return const SizedBox(height: 8);
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: showWhite ? Palette.ivory : Palette.ink,
              border: Border.all(color: Palette.muted),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _panel(bool onVariation, {required bool wide}) {
    final summary = widget.summary;
    final hasReview =
        widget.analysis != null && widget.analysis!.moves.isNotEmpty;
    final showSummary = summary != null && _showSummary;
    return Container(
      color: Palette.slate,
      child: Column(
        children: [
          if (summary != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.insights, size: 18),
                      label: Text('總結'),
                    ),
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.format_list_numbered, size: 18),
                      label: Text('逐步複盤'),
                    ),
                  ],
                  selected: {_showSummary},
                  onSelectionChanged: (v) =>
                      setState(() => _showSummary = v.first),
                ),
              ),
            ),
          if (showSummary) ...[
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: summary,
              ),
            ),
            if (hasReview)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton.icon(
                    onPressed: () {
                      setState(() => _showSummary = false);
                      _goToPly(1);
                    },
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('開始逐步複盤'),
                  ),
                ),
              ),
          ] else ...[
            if (wide) _engineStrip(compact: false),
            _coach(onVariation),
            if (hasReview && !onVariation)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: SizedBox(
                  width: double.infinity,
                  height: 42,
                  child: FilledButton.icon(
                    onPressed: _current.children.isEmpty ? null : _next,
                    icon: const Icon(Icons.skip_next_rounded),
                    label: const Text('下一步'),
                  ),
                ),
              ),
            const Divider(height: 1),
            Expanded(child: _moveTable()),
            if (hasReview)
              SizedBox(
                height: 72,
                child: _EvalGraph(
                  analysis: widget.analysis!,
                  ply: _current.isMainline ? _current.ply : -1,
                  onTap: _goToPly,
                ),
              ),
            if (widget.resultLabel != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 6),
                color: Palette.raised,
                alignment: Alignment.center,
                child: Text(
                  widget.resultLabel!,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
          ],
          _navBar(onVariation),
        ],
      ),
    );
  }

  /// Score shown on the eval bar: the live engine when it is on, else the
  /// stored review of the move just played.
  EngineScore? get _shownScore {
    if (_engineOn && _eval?.score != null) return _eval!.score;
    final a = _annotation(_current);
    if (a != null) return a.evalAfter;
    if (_current.isRoot) return widget.analysis?.moves.firstOrNull?.evalBefore;
    return null;
  }

  /// Classification badge on the destination square of the last move.
  Widget? _trailOverlay() {
    final t = _trail;
    if (t == null) return null;
    return Positioned.fill(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, box) {
            final sq = box.biggest.shortestSide / 8;
            final white = _orientation == Side.white;
            Rect rect(Square s) {
              final f = s.file.value, r = s.rank.value;
              return Rect.fromLTWH(
                (white ? f : 7 - f) * sq,
                (white ? 7 - r : r) * sq,
                sq,
                sq,
              );
            }

            return Stack(
              children: [
                _MotionTrail(
                  key: ValueKey(t.id),
                  piece: t.piece,
                  from: rect(t.from),
                  to: rect(t.to),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget? _classBadge() {
    final a = _annotation(_current);
    final m = _current.move;
    if (a == null || m is! NormalMove) return null;
    final c = a.classification;
    if (c == MoveClass.forced) return null;
    return Positioned.fill(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, box) {
            final sq = box.biggest.shortestSide / 8;
            final f = m.to.file.value;
            final r = m.to.rank.value;
            final white = _orientation == Side.white;
            final x = (white ? f : 7 - f) * sq;
            final y = (white ? 7 - r : r) * sq;
            // Like the reference: about 0.37 of a square, centred just inside
            // the top-right corner, overlapping the square above a little.
            final size = (sq * 0.37).clamp(16.0, 36.0);
            final corner = Rect.fromLTWH(
              (x + sq - size * 0.65).clamp(0.0, sq * 8 - size),
              (y - size * 0.42).clamp(0.0, sq * 8 - size),
              size,
              size,
            );
            return _AnimatedBadge(
              // A new move restarts the animation.
              key: ObjectKey(_current),
              cls: c,
              square: Rect.fromLTWH(x, y, sq, sq),
              corner: corner,
            );
          },
        ),
      ),
    );
  }

  void _goToPly(int ply) {
    final main = widget.tree.mainline;
    goTo(
      ply <= 0 ? widget.tree.root : main[(ply - 1).clamp(0, main.length - 1)],
    );
  }

  Widget _engineStrip({required bool compact}) {
    final e = _eval;
    final score = e?.score;
    return Container(
      color: Palette.raised,
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Switch(value: _engineOn, onChanged: _toggleEngine),
              const SizedBox(width: 8),
              SizedBox(
                width: 76,
                child: Text(
                  score?.format() ?? (_engineOn ? '…' : '–'),
                  style: const TextStyle(
                    fontFamily: AppFonts.numerals,
                    fontWeight: FontWeight.w800,
                    fontSize: 24,
                  ),
                ),
              ),
              Expanded(
                child: _EnginePicker(
                  status:
                      _engineMsg ??
                      (_engineOn ? 'depth ${e?.depth ?? 0}' : '引擎關閉'),
                  onSelect: (id) async {
                    _token++;
                    setState(() {
                      _eval = null;
                      _engineMsg = null;
                    });
                    await _app.selectEngine(id);
                    _scheduleEngine();
                  },
                ),
              ),
              IconButton(
                tooltip: '翻轉棋盤',
                onPressed: () =>
                    setState(() => _orientation = _orientation.opposite),
                icon: const Icon(Icons.swap_vert, size: 20),
              ),
            ],
          ),
          // Always reserve the bar's height so nothing below moves.
          SizedBox(
            height: 4,
            child: score == null
                ? null
                : ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: winPercent(score.centipawns) / 100,
                      minHeight: 4,
                      backgroundColor: const Color(0xFF0B0F13),
                      color: Palette.ivory,
                    ),
                  ),
          ),
          if (!compact)
            // Fixed height: three lines whether or not the engine is running.
            SizedBox(
              height: 72,
              child: Column(
                children: [
                  for (var i = 0; i < 3; i++)
                    SizedBox(
                      height: 24,
                      child: _engineOn && e != null && i < e.lines.length
                          ? InkWell(
                              onTap: () {
                                final pv = e.lines[i].pv;
                                if (pv.isEmpty) return;
                                final m = parseUci(pv.first);
                                if (m != null) _onBoardMove(m);
                              },
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 52,
                                    child: Text(
                                      e.lines[i].score.format(),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      formatLine(
                                        uciLineToSan(
                                          _current.position,
                                          e.lines[i].pv,
                                          max: 10,
                                        ),
                                        startPly: _current.ply + 1,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : null,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// One fixed-height line describing the current move.
  Widget _coach(bool onVariation) {
    final a = _annotation(_current);
    Widget content;
    if (onVariation) {
      content = Row(
        children: [
          const Icon(Icons.call_split, size: 16, color: Palette.brass),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '分支：這步不在原本的棋譜裡',
              style: TextStyle(color: Palette.muted),
            ),
          ),
          TextButton(
            onPressed: () {
              final start = _current.variationStart;
              if (start?.parent != null) goTo(start!.parent!.children.first);
            },
            child: const Text('回到主線'),
          ),
        ],
      );
    } else if (a != null) {
      final c = a.classification;
      final better = c.isError && a.bestSan != null && a.bestSan != a.san
          ? '最佳是 ${a.bestSan}'
          : null;
      final white = a.evalAfter.centipawns >= 0;
      content = Row(
        children: [
          MoveClassDot(c, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${a.san} ',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const TextSpan(text: '是 '),
                      TextSpan(
                        text: c.label,
                        style: TextStyle(
                          color: moveClassColor(c),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15),
                ),
                if (better != null)
                  Text(
                    better,
                    style: const TextStyle(
                      color: Palette.muted,
                      fontSize: 12.5,
                    ),
                  ),
              ],
            ),
          ),
          // Eval chip: light when White is better, dark when Black is.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: white ? Palette.ivory : const Color(0xFF0B0F13),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: Palette.line),
            ),
            child: Text(
              a.evalAfter.format(),
              style: TextStyle(
                color: white ? Palette.ink : Palette.ivory,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      );
    } else if (widget.analysis != null && _current.isRoot) {
      content = const Text(
        '按「下一步」逐步看這盤的每一手評價',
        style: TextStyle(color: Palette.muted),
      );
    } else {
      return const SizedBox(height: 8);
    }
    // A speech bubble, like a coach commenting on the move.
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              color: Palette.raised,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.school_outlined,
              size: 20,
              color: Palette.brass,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
              decoration: BoxDecoration(
                color: Palette.raised,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(2),
                  topRight: Radius.circular(12),
                  bottomLeft: Radius.circular(12),
                  bottomRight: Radius.circular(12),
                ),
              ),
              alignment: Alignment.centerLeft,
              child: content,
            ),
          ),
        ],
      ),
    );
  }

  Widget _moveCell(MoveNode? n) {
    if (n == null) {
      return const Expanded(
        child: Padding(
          padding: EdgeInsets.only(left: 8),
          child: Text('…', style: TextStyle(color: Palette.muted)),
        ),
      );
    }
    final a = _annotation(n);
    final selected = n == _current;
    final c = a?.classification;
    return Expanded(
      child: GestureDetector(
        onSecondaryTapUp: (d) => _moveMenu(n, d.globalPosition),
        onLongPressStart: (d) => _moveMenu(n, d.globalPosition),
        child: _moveCellBody(n, a, selected, c),
      ),
    );
  }

  Widget _moveCellBody(
    MoveNode n,
    AnalyzedMove? a,
    bool selected,
    MoveClass? c,
  ) {
    return SizedBox(
      child: InkWell(
        key: selected ? _selectedKey : null,
        onTap: () => goTo(n),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF3A3222) : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            children: [
              if (c != null &&
                  (c.isError ||
                      c.isHighlight ||
                      c == MoveClass.best ||
                      c == MoveClass.book)) ...[
                MoveClassDot(c, size: 14),
                const SizedBox(width: 6),
              ],
              Text(
                n.san,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: c != null && (c.isError || c.isHighlight)
                      ? moveClassColor(c)
                      : Palette.ivory,
                ),
              ),
              const Spacer(),
              if (selected && a != null)
                Text(
                  a.evalAfter.format(),
                  style: const TextStyle(color: Palette.muted, fontSize: 11),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _moveTable() {
    final rows = buildMoveRows(widget.tree);
    if (rows.isEmpty) {
      return const Center(
        child: Text('在棋盤上走棋開始分析', style: TextStyle(color: Palette.muted)),
      );
    }
    return ListView.builder(
      controller: _tableScroll,
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final r = rows[i];
        switch (r) {
          case PairRow():
            return Row(
              children: [
                SizedBox(
                  width: 36,
                  child: Text(
                    '${r.number}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Palette.muted),
                  ),
                ),
                _moveCell(r.white),
                _moveCell(r.black),
              ],
            );
          case VariationRow():
            return Padding(
              padding: EdgeInsets.fromLTRB(36.0 + (r.depth - 1) * 14, 2, 8, 2),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: const BoxDecoration(
                  border: Border(
                    left: BorderSide(color: Palette.brass, width: 2),
                  ),
                ),
                child: Wrap(
                  spacing: 2,
                  runSpacing: 2,
                  children: [
                    for (var j = 0; j < r.moves.length; j++)
                      GestureDetector(
                        onSecondaryTapUp: (d) =>
                            _moveMenu(r.moves[j], d.globalPosition),
                        onLongPressStart: (d) =>
                            _moveMenu(r.moves[j], d.globalPosition),
                        child: InkWell(
                          key: r.moves[j] == _current ? _selectedKey : null,
                          onTap: () => goTo(r.moves[j]),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: r.moves[j] == _current
                                  ? const Color(0xFF3A3222)
                                  : null,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              j == 0 || r.moves[j].mover == Side.white
                                  ? formatLine([
                                      r.moves[j].san,
                                    ], startPly: r.moves[j].ply)
                                  : r.moves[j].san,
                              style: const TextStyle(
                                color: Palette.muted,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
        }
      },
    );
  }

  Widget _navBar(bool onVariation) {
    Widget b(IconData i, String tip, VoidCallback? f) => Expanded(
      child: IconButton(tooltip: tip, onPressed: f, icon: Icon(i)),
    );
    return Container(
      height: 52,
      color: Palette.raised,
      child: Row(
        children: [
          b(Icons.first_page, '開頭', _first),
          b(Icons.chevron_left, '上一步', _current.parent == null ? null : _prev),
          b(
            Icons.chevron_right,
            '下一步',
            _current.children.isEmpty ? null : _next,
          ),
          b(Icons.last_page, '最後', _last),
          b(Icons.undo, '撤銷這步（Ctrl+Z）', _canDelete(_current) ? _undo : null),
        ],
      ),
    );
  }
}

class _EvalGraph extends StatelessWidget {
  const _EvalGraph({
    required this.analysis,
    required this.ply,
    required this.onTap,
  });
  final GameAnalysis analysis;
  final int ply;
  final void Function(int) onTap;

  @override
  Widget build(BuildContext context) {
    final spots = [
      FlSpot(0, winPercent(analysis.moves.first.evalBefore.centipawns)),
      for (final m in analysis.moves)
        FlSpot(m.ply.toDouble(), winPercent(m.evalAfter.centipawns)),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: 100,
          minX: 0,
          maxX: spots.last.x,
          gridData: const FlGridData(show: false),
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(show: false),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              HorizontalLine(y: 50, color: Palette.line, strokeWidth: 1),
            ],
            verticalLines: [
              if (ply >= 0)
                VerticalLine(
                  x: ply.toDouble(),
                  color: Palette.brass,
                  strokeWidth: 1.5,
                ),
            ],
          ),
          lineTouchData: LineTouchData(
            handleBuiltInTouches: false,
            touchCallback: (event, resp) {
              final s = resp?.lineBarSpots?.firstOrNull;
              if (event is FlTapUpEvent && s != null) onTap(s.x.toInt());
            },
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              barWidth: 1.2,
              color: Palette.muted,
              dotData: FlDotData(
                show: true,
                checkToShowDot: (s, _) {
                  final i = s.x.toInt() - 1;
                  return i >= 0 &&
                      (analysis.moves[i].classification.isSerious ||
                          analysis.moves[i].classification.isHighlight);
                },
                getDotPainter: (s, _, _, _) => FlDotCirclePainter(
                  radius: 3,
                  color: moveClassColor(
                    analysis.moves[s.x.toInt() - 1].classification,
                  ),
                  strokeWidth: 0,
                ),
              ),
              belowBarData: BarAreaData(
                show: true,
                color: Palette.ivory.withValues(alpha: 0.85),
              ),
              aboveBarData: BarAreaData(
                show: true,
                color: const Color(0xFF0B0F13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the current engine; tap to switch to another installed engine.
class _EnginePicker extends StatelessWidget {
  const _EnginePicker({required this.status, required this.onSelect});
  final String status;
  final Future<void> Function(String id) onSelect;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final current = app.selectedEngine;
    return PopupMenuButton<String>(
      tooltip: '切換引擎',
      initialValue: current.id,
      onSelected: onSelect,
      itemBuilder: (_) => [
        for (final e in app.engines)
          PopupMenuItem(value: e.id, child: Text(e.name)),
      ],
      child: Row(
        children: [
          Flexible(
            child: Text(
              current.name,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Icon(Icons.arrow_drop_down, size: 18),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              status,
              style: const TextStyle(color: Palette.muted, fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Vertical evaluation bar beside the board: White's share fills from
/// White's side of the board.
class _EvalBar extends StatelessWidget {
  const _EvalBar({
    required this.score,
    required this.orientation,
    required this.height,
  });
  final EngineScore? score;
  final Side orientation;
  final double height;

  @override
  Widget build(BuildContext context) {
    final s = score;
    // A forced mate fills the bar completely for the mating side.
    final white = s == null
        ? 50.0
        : s.isMate && s.mate != 0
        ? (s.centipawns >= 0 ? 100.0 : 0.0)
        : winPercent(s.centipawns);
    final whiteBottom = orientation == Side.white;
    final label = s == null
        ? ''
        : s.isMate
        ? 'M${s.mate!.abs()}'
        : (s.cp!.abs() / 100).toStringAsFixed(1);
    final whiteAhead = s == null || s.centipawns >= 0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        width: 22,
        height: height,
        child: Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: Color(0xFF0B0F13))),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
              left: 0,
              right: 0,
              top: whiteBottom ? height * (1 - white / 100) : 0,
              bottom: whiteBottom ? 0 : height * (1 - white / 100),
              child: const ColoredBox(color: Palette.ivory),
            ),
            // The number sits at the end of whoever is ahead.
            Positioned(
              left: 0,
              right: 0,
              top: whiteAhead == whiteBottom ? null : 4,
              bottom: whiteAhead == whiteBottom ? 4 : null,
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: whiteAhead ? Palette.ink : Palette.ivory,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The review badge of the last move. Brilliant and Great moves get an
/// entrance: the badge first fills the whole square, then flies up to the
/// square's corner and shrinks to its normal size. Other moves just pop in.
class _AnimatedBadge extends StatefulWidget {
  const _AnimatedBadge({
    super.key,
    required this.cls,
    required this.square,
    required this.corner,
  });
  final MoveClass cls;
  final Rect square;
  final Rect corner;

  @override
  State<_AnimatedBadge> createState() => _AnimatedBadgeState();
}

class _AnimatedBadgeState extends State<_AnimatedBadge> {
  @override
  Widget build(BuildContext context) {
    // Wait for the piece to land (board move animation) before appearing.
    const land = Duration(milliseconds: 230);
    final corner = widget.corner;
    if (!widget.cls.isHighlight) {
      return Stack(
        children: [
          Positioned.fromRect(
            rect: corner,
            // Ordinary moves: no animation, the badge just appears once the
            // piece has landed.
            child: MoveClassDot(
              widget.cls,
              size: corner.width,
            ).animate().fadeIn(delay: land, duration: 1.ms),
          ),
        ],
      );
    }
    // Brilliant / Great: a bare, light glyph ("!!" / "!") springs in over
    // the whole square with no badge around it. While it flies up to the
    // corner and shrinks, it darkens and turns into the normal badge.
    final big = widget.square.deflate(widget.square.width * 0.04);
    final fly = corner.center - big.center;
    final shrink = corner.width / big.width;
    const hold = Duration(milliseconds: 1250);
    const flight = Duration(milliseconds: 520);
    final color = moveClassColor(widget.cls);
    final dark = Color.lerp(color, Colors.black, 0.3)!;
    final glyph = widget.cls == MoveClass.brilliant ? '!!' : '!';
    final bare = Center(
      child: FittedBox(
        child: Text(
          glyph,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.92),
            fontFamily: AppFonts.numerals,
            fontSize: big.width * (glyph.length > 1 ? 0.62 : 0.7),
            fontWeight: FontWeight.w900,
            letterSpacing: -big.width * 0.02,
            height: 1,
            shadows: [
              Shadow(
                color: dark.withValues(alpha: 0.8),
                offset: Offset(big.width * 0.02, big.width * 0.035),
              ),
            ],
          ),
        ),
      ),
    );
    final sq = widget.square;
    // Name tag ("Brilliant" / "Great") that pops up over the square's top
    // edge while the big glyph is shown.
    final tagH = (sq.height * 0.3).clamp(16.0, 30.0);
    final tag = Rect.fromCenter(
      // Kept inside the board on the top rank.
      center: Offset(sq.center.dx, math.max(sq.top + tagH * 0.15, tagH * 0.55)),
      width: sq.width * 1.3,
      height: tagH,
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // The square glows in the class colour, then settles back to the
        // normal last-move tint.
        Positioned.fromRect(
          rect: sq,
          child: ColoredBox(color: color.withValues(alpha: 0.55))
              .animate()
              .fadeIn(delay: land, duration: 150.ms)
              .fadeOut(delay: hold, duration: flight),
        ),
        Positioned.fromRect(
          rect: tag,
          child: Center(
            child:
                Container(
                      padding: EdgeInsets.symmetric(horizontal: tagH * 0.45),
                      height: tagH,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(tagH / 2),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x55000000),
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Text(
                        widget.cls.label,
                        maxLines: 1,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: tagH * 0.58,
                          height: 1,
                          shadows: [
                            Shadow(color: dark, offset: const Offset(0, 1)),
                          ],
                        ),
                      ),
                    )
                    .animate()
                    .fadeIn(delay: land + 80.ms, duration: 120.ms)
                    .scaleXY(
                      begin: 0.4,
                      end: 1,
                      delay: land + 80.ms,
                      duration: 450.ms,
                      curve: Curves.easeOutBack,
                    )
                    .moveY(
                      begin: tagH * 0.5,
                      end: 0,
                      delay: land + 80.ms,
                      duration: 450.ms,
                      curve: Curves.easeOutBack,
                    )
                    .fadeOut(delay: hold, duration: flight * 0.5),
          ),
        ),
        Positioned.fromRect(
          rect: big,
          child:
              Stack(
                    fit: StackFit.expand,
                    children: [
                      // Bare glyph: visible while it covers the square,
                      // fades out as the flight begins.
                      bare
                          .animate()
                          .shimmer(
                            delay: land + 250.ms,
                            duration: 650.ms,
                            color: Colors.white.withValues(alpha: 0.7),
                          )
                          .fadeOut(
                            delay: hold,
                            duration: flight * 0.6,
                            curve: Curves.easeIn,
                          ),
                      // The badge appears (deeper colour, circle and border)
                      // during the flight.
                      MoveClassDot(
                        widget.cls,
                        size: big.width,
                      ).animate().fadeIn(
                        delay: hold + flight * 0.15,
                        duration: flight * 0.55,
                        curve: Curves.easeOut,
                      ),
                    ],
                  )
                  .animate()
                  .fadeIn(delay: land, duration: 120.ms)
                  .scaleXY(
                    begin: 0.3,
                    end: 1,
                    delay: land,
                    duration: 700.ms,
                    curve: Curves.elasticOut,
                  )
                  .scaleXY(
                    begin: 1,
                    end: shrink,
                    delay: hold,
                    duration: flight,
                    curve: Curves.easeInOutBack,
                  )
                  .move(
                    begin: Offset.zero,
                    end: fly,
                    delay: hold,
                    duration: flight,
                    curve: Curves.easeInOutCubic,
                  ),
        ),
      ],
    );
  }
}

/// A piece sliding between two squares, drawn as streaked, fading copies
/// over the board's own move animation so moves look motion-blurred.
class _MotionTrail extends StatefulWidget {
  const _MotionTrail({
    super.key,
    required this.piece,
    required this.from,
    required this.to,
  });
  final Piece piece;
  final Rect from;
  final Rect to;

  @override
  State<_MotionTrail> createState() => _MotionTrailState();
}

class _MotionTrailState extends State<_MotionTrail>
    with SingleTickerProviderStateMixin {
  // Same length and curve as the board's piece animation.
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.to.center - widget.from.center;
    final angle = math.atan2(d.dy, d.dx);
    final sq = widget.from.width;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        if (t >= 1) return const SizedBox.shrink();
        Widget ghost(double lag, double opacity) {
          final p = Curves.easeInOutCubic.transform((t - lag).clamp(0.0, 1.0));
          // Fastest in the middle of the move, so blur the most there.
          final speed = math.sin(math.pi * p);
          final rect = Rect.lerp(widget.from, widget.to, p)!;
          return Positioned.fromRect(
            rect: rect,
            child: Opacity(
              opacity: (opacity * speed).clamp(0.0, 1.0),
              child: Transform.rotate(
                angle: angle,
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(
                    sigmaX: 0.5 + sq * 0.16 * speed,
                    sigmaY: 0.01,
                    tileMode: TileMode.decal,
                  ),
                  child: Transform.rotate(
                    angle: -angle,
                    child: PieceWidget(
                      piece: widget.piece,
                      size: sq,
                      pieceAssets: boardSettings.pieceAssets,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Stack(
          children: [
            ghost(0.16, 0.22),
            ghost(0.10, 0.32),
            ghost(0.05, 0.45),
            ghost(0.0, 0.55),
          ],
        );
      },
    );
  }
}
