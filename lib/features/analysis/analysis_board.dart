import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:chessground/chessground.dart' show PieceWidget, Shape;
import 'package:dartchess/dartchess.dart';
import 'package:fl_chart/fl_chart.dart';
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
import '../../ui/player_avatar.dart';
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
    this.clocks = const [],
    this.timeSpent = const [],
    this.clockBase,
    this.whiteName,
    this.blackName,
    this.whiteElo,
    this.blackElo,
    this.sideTab,
    this.extraShapes = const {},
  });

  /// An extra tab in the side panel (on phones: a bar that opens a sheet).
  final SideTab? sideTab;

  /// Arrows and circles drawn on top of the board (besides the engine's).
  final Set<Shape> extraShapes;

  final int? whiteElo;
  final int? blackElo;

  /// chess.com usernames, for avatars next to the player labels.
  final String? whiteName;
  final String? blackName;

  final MoveTree tree;

  /// Remaining seconds after each mainline ply, and seconds spent on it
  /// (from the game's clock data; empty when unknown).
  final List<double?> clocks;
  final List<double?> timeSpent;

  /// Starting time per side in seconds.
  final double? clockBase;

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

/// A page-supplied panel shown next to the board.
class SideTab {
  const SideTab({
    required this.label,
    required this.icon,
    required this.builder,
    this.phoneBar,
  });

  final String label;
  final IconData icon;

  /// Builds the panel; called again whenever the board's page rebuilds.
  final WidgetBuilder builder;

  /// Compact summary above the board on phones; tapping it opens [builder]
  /// in a sheet.
  final Widget? phoneBar;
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
  late bool _showSide = widget.sideTab != null;

  MoveNode get current => _current;

  /// Goes to the line [sans] from the start, adding moves that are not in
  /// the tree yet. Stops at the first illegal move.
  void goToSans(List<String> sans) {
    var n = widget.tree.root;
    for (final s in sans) {
      final next = widget.tree.playSan(n, s);
      if (next == null) break;
      n = next;
    }
    goTo(n);
  }

  /// Plays [san] from the current position.
  void playSan(String san) {
    final n = widget.tree.playSan(_current, san);
    if (n != null) goTo(n);
  }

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
    _rapidEnd?.cancel();
    _holdTimer?.cancel();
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

  /// True while moves are being stepped through quickly (a held arrow key
  /// or nav button); animations are skipped then.
  bool _rapid = false;
  Timer? _rapidEnd;
  Timer? _holdTimer;
  bool _held = false;

  void _markRapid() {
    _rapid = true;
    _rapidEnd?.cancel();
    _rapidEnd = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _rapid = false);
    });
  }

  /// Starts repeating [step] while a nav button is held down.
  void _startHold(VoidCallback step) {
    _held = false;
    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(milliseconds: 350), () {
      _holdTimer = Timer.periodic(const Duration(milliseconds: 70), (_) {
        if (!mounted) return;
        _held = true;
        _markRapid();
        step();
      });
    });
  }

  void _stopHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
  }

  void goTo(MoveNode n, {bool trail = true}) {
    if (_rapid) trail = false;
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
    if (e is KeyRepeatEvent) _markRapid();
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
          shapes: {
            ...widget.extraShapes,
            if (best != null) bestMoveArrow(best),
          },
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
            // Room for both player rows (taller with avatars) and padding.
            final barH =
                (widget.whiteName != null || widget.blackName != null) &&
                    widget.whiteLabel != null
                ? _playerBarHeight
                : 28.0;
            final boardSize = (c.maxHeight - 2 * barH - 20)
                .clamp(200.0, math.max(200.0, c.maxWidth - 470))
                .toDouble();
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
          return _phoneLayout(board, onVariation);
        },
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Phone layout: coach bubble over the board, a strip of moves under it
  // and big actions at the bottom; the game summary is its own screen.

  final _stripKey = GlobalKey();

  Widget _phoneLayout(Widget board, bool onVariation) {
    final hasReview =
        widget.analysis != null && widget.analysis!.moves.isNotEmpty;
    if (widget.summary != null && _showSummary) {
      return Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasReview)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(
                        height: 96,
                        child: _EvalGraph(
                          analysis: widget.analysis!,
                          ply: -1,
                          onTap: (p) {
                            setState(() => _showSummary = false);
                            _goToPly(p);
                          },
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  widget.summary!,
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: _bigGreen(
                _current.isRoot ? '開始回顧' : '繼續回顧',
                hasReview
                    ? () {
                        setState(() => _showSummary = false);
                        if (_current.isRoot) _goToPly(1);
                      }
                    : null,
              ),
            ),
          ),
        ],
      );
    }
    final side = widget.sideTab;
    return Column(
      children: [
        if (!hasReview) _engineStrip(compact: true),
        if (side?.phoneBar != null)
          Material(
            color: Palette.slate,
            child: InkWell(
              onTap: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                backgroundColor: Palette.slate,
                showDragHandle: true,
                builder: (ctx) => SizedBox(
                  height: MediaQuery.sizeOf(ctx).height * 0.62,
                  child: side.builder(ctx),
                ),
              ),
              child: side!.phoneBar,
            ),
          ),
        // Fixed height, so a longer comment never pushes the board down.
        if (hasReview || onVariation)
          SizedBox(
            height: 84,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                maxHeight: double.infinity,
                child: _coach(onVariation),
              ),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final size = math.min(c.maxWidth, c.maxHeight - 52);
              return Column(
                children: [
                  SizedBox(width: size, height: size, child: board),
                  _moveStrip(),
                ],
              );
            },
          ),
        ),
        ColoredBox(
          color: Palette.raised,
          child: SafeArea(
            top: false,
            child: _navBar(onVariation, summaryButton: true),
          ),
        ),
      ],
    );
  }

  Widget _bigGreen(String label, VoidCallback? onPressed, {bool hold = false}) {
    final button = SizedBox(
      width: double.infinity,
      height: 50,
      child: FilledButton(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        onPressed: onPressed == null
            ? null
            : () {
                if (!_held) onPressed();
                _held = false;
              },
        child: Text(label),
      ),
    );
    if (!hold || onPressed == null) return button;
    return Listener(
      onPointerDown: (_) => _startHold(onPressed),
      onPointerUp: (_) => _stopHold(),
      onPointerCancel: (_) => _stopHold(),
      child: button,
    );
  }

  /// The current line as a sideways strip of moves, with arrows to step.
  Widget _moveStrip() {
    final line = <MoveNode>[];
    for (MoveNode? n = _current; n != null && !n.isRoot; n = n.parent) {
      line.insert(0, n);
    }
    for (var n = _current; n.children.isNotEmpty;) {
      n = n.children.first;
      line.add(n);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _stripKey.currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 150),
        );
      }
    });
    Widget arrow(IconData i, VoidCallback? f) => Listener(
      onPointerDown: f == null ? null : (_) => _startHold(f),
      onPointerUp: (_) => _stopHold(),
      onPointerCancel: (_) => _stopHold(),
      child: IconButton(
        icon: Icon(i, size: 30),
        onPressed: f == null
            ? null
            : () {
                if (!_held) f();
                _held = false;
              },
      ),
    );
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          arrow(Icons.chevron_left, _current.parent == null ? null : _prev),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final n in line) ...[
                    if (n.mover == Side.white || n == line.first)
                      Padding(
                        padding: const EdgeInsets.only(left: 10, right: 4),
                        child: Text(
                          n.mover == Side.white
                              ? '${(n.ply + 1) ~/ 2}.'
                              : '${(n.ply + 1) ~/ 2}...',
                          style: const TextStyle(
                            color: Palette.muted,
                            fontSize: 17,
                          ),
                        ),
                      ),
                    InkWell(
                      key: n == _current ? _stripKey : null,
                      onTap: () => goTo(n),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        decoration: n == _current
                            ? BoxDecoration(
                                color: Palette.raised,
                                borderRadius: BorderRadius.circular(4),
                                border: const Border(
                                  bottom: BorderSide(
                                    color: Palette.muted,
                                    width: 2,
                                  ),
                                ),
                              )
                            : null,
                        child: Text(
                          n.san,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: n == _current ? null : Palette.muted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          arrow(Icons.chevron_right, _current.children.isEmpty ? null : _next),
        ],
      ),
    );
  }

  Widget _playerBar({required bool top}) {
    final whiteOnBottom = _orientation == Side.white;
    final showWhite = top ? !whiteOnBottom : whiteOnBottom;
    final side = showWhite ? Side.white : Side.black;
    final label = showWhite ? widget.whiteLabel : widget.blackLabel;
    if (label == null) return const SizedBox(height: 8);
    final name = showWhite ? widget.whiteName : widget.blackName;
    if (name == null) {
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
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            ?_clockBox(side),
          ],
        ),
      );
    }
    // chess.com style: avatar, bold name, (rating) in grey and the flag;
    // below it the pieces this player has captured and the material lead.
    final elo = showWhite ? widget.whiteElo : widget.blackElo;
    return SizedBox(
      height: _playerBarHeight,
      child: Row(
        children: [
          PlayerAvatar(name, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    if (elo != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        '($elo)',
                        style: const TextStyle(
                          color: Palette.muted,
                          fontSize: 15,
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    CountryFlag(username: name, height: 14),
                  ],
                ),
                const SizedBox(height: 2),
                _capturedRow(side),
              ],
            ),
          ),
          ?_clockBox(side),
        ],
      ),
    );
  }

  static const _playerBarHeight = 48.0;

  /// A small piece for the captured row. Black pieces get a light outline
  /// so they stay visible on the dark background.
  Widget _outlinedPiece(Piece p, double s) {
    final piece = PieceWidget(
      piece: p,
      size: s,
      pieceAssets: boardSettings.pieceAssets,
    );
    if (p.color == Side.white) return piece;
    const d = 1.0;
    final halo = ColorFiltered(
      colorFilter: const ColorFilter.mode(Color(0xFFCFD3D6), BlendMode.srcIn),
      child: piece,
    );
    return SizedBox.square(
      dimension: s,
      child: Stack(
        children: [
          for (final o in const [
            Offset(-d, 0),
            Offset(d, 0),
            Offset(0, -d),
            Offset(0, d),
          ])
            Positioned(left: o.dx, top: o.dy, child: halo),
          piece,
        ],
      ),
    );
  }

  /// Pieces [side] has taken (grouped by kind, overlapping like a hand of
  /// cards) and its material lead, for the position on the board.
  Widget _capturedRow(Side side) {
    final board = _current.position.board;
    const start = {
      Role.queen: 1,
      Role.rook: 2,
      Role.bishop: 2,
      Role.knight: 2,
      Role.pawn: 8,
    };
    final enemy = side.opposite;
    final groups = <List<Piece>>[];
    for (final role in [
      Role.pawn,
      Role.bishop,
      Role.knight,
      Role.rook,
      Role.queen,
    ]) {
      final left = board.piecesOf(enemy, role).size;
      final taken = math.max(0, start[role]! - left);
      if (taken > 0) {
        groups.add(List.filled(taken, Piece(color: enemy, role: role)));
      }
    }
    final balance = materialBalance(board) * (side == Side.white ? 1 : -1);
    const s = 18.0;
    return SizedBox(
      height: s,
      child: Row(
        children: [
          for (final g in groups)
            Padding(
              padding: const EdgeInsets.only(right: 3),
              child: SizedBox(
                width: s + (g.length - 1) * s * 0.4,
                height: s,
                child: Stack(
                  children: [
                    for (var i = 0; i < g.length; i++)
                      Positioned(
                        left: i * s * 0.4,
                        child: _outlinedPiece(g[i], s),
                      ),
                  ],
                ),
              ),
            ),
          if (balance > 0)
            Text(
              '+$balance',
              style: const TextStyle(color: Palette.muted, fontSize: 13),
            ),
        ],
      ),
    );
  }

  /// Time spent on a game move, with a small bar scaled to the longest
  /// think of the game, like a move-time column.
  Widget? _spentLabel(MoveNode n) {
    final spent = widget.timeSpent;
    if (!n.isMainline || n.ply < 1 || n.ply > spent.length) return null;
    final t = spent[n.ply - 1];
    if (t == null) return null;
    final longest = spent.fold<double>(1, (a, b) => math.max(a, b ?? 0));
    final white = n.mover == Side.white;
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatSpent(t),
            style: const TextStyle(color: Palette.muted, fontSize: 11),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 28,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 2 + 26 * (t / longest),
                height: 6,
                decoration: BoxDecoration(
                  color: white ? Palette.ivory : const Color(0xFF5B6670),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Ply on the game's mainline that the board corresponds to (for a side
  /// line: where it branched off).
  int get _mainPly {
    if (_current.isMainline) return _current.ply;
    return _current.variationStart?.parent?.ply ?? 0;
  }

  /// Remaining time of [side] at the shown position, like a game clock.
  double? _clockOf(Side side) {
    final clocks = widget.clocks;
    if (clocks.isEmpty) return null;
    for (var p = math.min(_mainPly, clocks.length); p >= 1; p--) {
      final mover = p.isOdd ? Side.white : Side.black;
      if (mover == side) return clocks[p - 1] ?? widget.clockBase;
    }
    return widget.clockBase;
  }

  Widget? _clockBox(Side side) {
    final t = _clockOf(side);
    if (t == null) return null;
    final white = side == Side.white;
    final base = widget.clockBase;
    final low = base != null && t < base * 0.1;
    final toMove = _current.position.turn == side;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: white ? Palette.ivory : const Color(0xFF0B0F13),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: toMove ? Palette.brass : Palette.line,
          width: toMove ? 1.5 : 1,
        ),
      ),
      child: Text(
        formatClock(t),
        style: TextStyle(
          fontFamily: AppFonts.numerals,
          fontWeight: FontWeight.w800,
          fontSize: 15,
          color: low
              ? Palette.loss
              : white
              ? Palette.ink
              : Palette.ivory,
        ),
      ),
    );
  }

  Widget _panel(bool onVariation, {required bool wide}) {
    final summary = widget.summary;
    final hasReview =
        widget.analysis != null && widget.analysis!.moves.isNotEmpty;
    final showSummary = summary != null && _showSummary;
    // On phones the panel sits in a scroll view: no flexible parts.
    Widget fill(Widget w, double h) =>
        wide ? Expanded(child: w) : SizedBox(height: h, child: w);
    return Container(
      color: Palette.slate,
      child: Column(
        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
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
          if (summary == null && widget.sideTab != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: true,
                      icon: Icon(widget.sideTab!.icon, size: 18),
                      label: Text(widget.sideTab!.label),
                    ),
                    const ButtonSegment(
                      value: false,
                      icon: Icon(Icons.format_list_numbered, size: 18),
                      label: Text('棋譜'),
                    ),
                  ],
                  selected: {_showSide},
                  onSelectionChanged: (v) =>
                      setState(() => _showSide = v.first),
                ),
              ),
            ),
          if (summary == null && widget.sideTab != null && _showSide) ...[
            if (wide) _engineStrip(compact: false),
            fill(widget.sideTab!.builder(context), 480),
          ] else if (showSummary) ...[
            if (wide)
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  child: summary,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: summary,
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
            if (wide && hasReview && !onVariation)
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
            fill(_moveTable(), 320),
            if (hasReview)
              SizedBox(
                height: 72,
                child: _EvalGraph(
                  analysis: widget.analysis!,
                  ply: _current.isMainline ? _current.ply : -1,
                  onTap: _goToPly,
                ),
              ),
            if (widget.timeSpent.any((t) => t != null))
              SizedBox(
                height: 56,
                child: _TimeGraph(
                  spent: widget.timeSpent,
                  analysis: widget.analysis,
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
          if (wide) _navBar(onVariation),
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
            return ReviewBadge(
              // A new move restarts the animation.
              key: ObjectKey(_current),
              cls: c,
              animate: !_rapid,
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
              ?_spentLabel(n),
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

  Widget _navBar(bool onVariation, {bool summaryButton = false}) {
    Widget b(IconData i, String tip, VoidCallback? f) => Expanded(
      child: IconButton(tooltip: tip, onPressed: f, icon: Icon(i)),
    );
    // Hold to step on and on.
    Widget held(IconData i, String tip, VoidCallback? f) => Expanded(
      child: Listener(
        onPointerDown: f == null ? null : (_) => _startHold(f),
        onPointerUp: (_) => _stopHold(),
        onPointerCancel: (_) => _stopHold(),
        child: IconButton(
          tooltip: tip,
          onPressed: f == null
              ? null
              : () {
                  if (!_held) f();
                  _held = false;
                },
          icon: Icon(i),
        ),
      ),
    );
    return Container(
      height: 52,
      color: Palette.raised,
      child: Row(
        children: [
          if (summaryButton && widget.summary != null)
            b(Icons.insights, '總結', () => setState(() => _showSummary = true)),
          b(Icons.first_page, '開頭', _first),
          held(
            Icons.chevron_left,
            '上一步（按住連續）',
            _current.parent == null ? null : _prev,
          ),
          held(
            Icons.chevron_right,
            '下一步（按住連續）',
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
class ReviewBadge extends StatefulWidget {
  const ReviewBadge({
    super.key,
    required this.cls,
    required this.square,
    required this.corner,
    this.animate = true,
  });
  final bool animate;
  final MoveClass cls;
  final Rect square;
  final Rect corner;

  @override
  State<ReviewBadge> createState() => ReviewBadgeState();
}

class ReviewBadgeState extends State<ReviewBadge>
    with SingleTickerProviderStateMixin {
  // Timeline: the filled square with its big glyph and name tag is held,
  // then the fill morphs into the tag's pill, then into the corner circle.
  static const _hold = 560, _toTag = 150, _toDot = 150, _settle = 60;
  static const _total = _hold + _toTag + _toDot + _settle;
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _total),
  );

  @override
  void initState() {
    super.initState();
    if (widget.cls.isHighlight && widget.animate) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Progress of the stretch [from]..[from+len] ms, 0..1.
  double _seg(int from, int len) =>
      ((_c.value * _total - from) / len).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final corner = widget.corner;
    final dot = Positioned.fromRect(
      rect: corner,
      child: MoveClassDot(widget.cls, size: corner.width),
    );
    // Ordinary moves: the badge is simply there, no animation.
    if (!widget.cls.isHighlight || !widget.animate) {
      return Stack(children: [dot]);
    }
    return AnimatedBuilder(animation: _c, builder: (context, _) => _frame(dot));
  }

  Widget _frame(Widget dot) {
    final sq = widget.square;
    final corner = widget.corner;
    final cls = widget.cls;
    // White pill with the name, over the top edge and reaching past the
    // square's right side; kept on the board.
    final tagH = (sq.height * 0.46).clamp(18.0, 44.0);
    final tagW = sq.width * 1.36;
    final boardW = sq.width * 8;
    final tag = Rect.fromLTWH(
      (sq.left + sq.width * 0.26).clamp(0.0, boardW - tagW),
      (sq.top - tagH * 0.3).clamp(0.0, boardW - tagH),
      tagW,
      tagH,
    );
    final enter = Curves.easeOutBack.transform(_seg(0, 220));
    // One morph after the hold: the white tag shrinks into the corner
    // circle and fills with the class colour, the glyph flies into it and
    // the square's fill fades.
    final m = Curves.easeInOutCubic.transform(_seg(_hold, _toTag + _toDot));
    final fillIn = Curves.easeOut.transform(_seg(_hold, _toTag));
    final done = _seg(_hold + _toTag + _toDot, _settle);

    final pill = Rect.lerp(tag, corner, m)!;
    final radius = ui.lerpDouble(tagH / 2, corner.height / 2, m)!;
    final pillColor = Color.lerp(Colors.white, moveClassColor(cls), fillIn)!;

    final big = Rect.fromCenter(
      center: sq.center.translate(0, sq.height * 0.06),
      width: sq.width * 0.46,
      height: sq.height * 0.46,
    );
    final inDot = Rect.fromCenter(
      center: corner.center,
      width: corner.width * 0.62,
      height: corner.height * 0.62,
    );
    // The glyph gets there a little ahead of the shrinking tag.
    final g = Curves.easeOutCubic.transform(_seg(_hold, _toTag + _toDot));
    var glyph = Rect.lerp(big, inDot, g)!;
    if (m == 0) {
      glyph = Rect.fromCenter(
        center: glyph.center,
        width: glyph.width * (0.5 + 0.5 * enter),
        height: glyph.height * (0.5 + 0.5 * enter),
      );
    }
    final appear = _seg(0, 90);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // The square's fill: there at once, fading as the badge forms.
        Positioned.fromRect(
          rect: sq,
          child: ColoredBox(
            color: moveClassTint(cls)
                .withValues(alpha: 0.72 * appear * (1 - m)),
          ),
        ),
        // The name tag, turning into the badge.
        Positioned.fromRect(
          rect: pill,
          child: Opacity(
            opacity: appear * (1 - done),
            child: Transform.scale(
              scale: m > 0 ? 1 : 0.6 + 0.4 * enter,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: pillColor,
                  borderRadius: BorderRadius.circular(radius),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x40000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Opacity(
                  opacity: (1 - fillIn * 1.6).clamp(0.0, 1.0),
                  child: _tagLabel(tagH),
                ),
              ),
            ),
          ),
        ),
        Positioned.fromRect(
          rect: glyph,
          child: Opacity(
            opacity: 1 - done,
            child: CustomPaint(
              painter: _BangPainter(cls == MoveClass.brilliant ? 2 : 1),
            ),
          ),
        ),
        if (done > 0)
          Opacity(
            opacity: done,
            child: Stack(children: [dot]),
          ),
      ],
    );
  }

  Widget _tagLabel(double tagH) => Center(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: tagH * 0.35),
        child: Text(
          widget.cls.label,
          maxLines: 1,
          style: TextStyle(
            color: moveClassLabelColor(widget.cls),
            fontWeight: FontWeight.w900,
            fontSize: tagH * 0.62,
            height: 1,
          ),
        ),
      ),
    ),
  );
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

/// Seconds spent on each move: White's thinks go up, Black's go down.
/// Mistakes are drawn in their class colour so time-trouble errors stand out.
class _TimeGraph extends StatelessWidget {
  const _TimeGraph({
    required this.spent,
    required this.analysis,
    required this.ply,
    required this.onTap,
  });
  final List<double?> spent;
  final GameAnalysis? analysis;
  final int ply;
  final void Function(int) onTap;

  @override
  Widget build(BuildContext context) {
    final longest = spent.fold<double>(1, (a, b) => math.max(a, b ?? 0));
    final moves = analysis?.moves ?? const <AnalyzedMove>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Stack(
        children: [
          BarChart(
            BarChartData(
              minY: -longest,
              maxY: longest,
              alignment: BarChartAlignment.spaceBetween,
              gridData: const FlGridData(show: false),
              titlesData: const FlTitlesData(show: false),
              borderData: FlBorderData(show: false),
              extraLinesData: ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(y: 0, color: Palette.line, strokeWidth: 1),
                ],
              ),
              barTouchData: BarTouchData(
                handleBuiltInTouches: false,
                touchCallback: (event, resp) {
                  final s = resp?.spot;
                  if (event is FlTapUpEvent && s != null) {
                    onTap(s.touchedBarGroup.x);
                  }
                },
              ),
              barGroups: [
                for (var i = 0; i < spent.length; i++)
                  BarChartGroupData(
                    x: i + 1,
                    barRods: [
                      () {
                        final t = spent[i] ?? 0;
                        final white = i.isEven;
                        final cls = i < moves.length
                            ? moves[i].classification
                            : null;
                        final err = cls != null && cls.isError;
                        final color = i + 1 == ply
                            ? Palette.brass
                            : err
                            ? moveClassColor(cls)
                            : white
                            ? Palette.ivory.withValues(alpha: 0.8)
                            : const Color(0xFF5B6670);
                        return BarChartRodData(
                          fromY: 0,
                          toY: white ? t : -t,
                          color: color,
                          width: math
                              .max(1.5, 300 / math.max(spent.length, 1))
                              .clamp(1.5, 6.0),
                          borderRadius: BorderRadius.zero,
                        );
                      }(),
                    ],
                  ),
              ],
            ),
          ),
          const Positioned(
            left: 2,
            top: 0,
            child: Text(
              '用時',
              style: TextStyle(color: Palette.muted, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }
}

/// Big white exclamation marks for the highlight animation: thick bars with
/// rounded corners over a square dot, with a soft dark shadow.
class _BangPainter extends CustomPainter {
  const _BangPainter(this.count);
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height * 0.92;
    final w = h * 0.24;
    final gap = h * 0.1;
    final total = count * w + (count - 1) * gap;
    var x = (size.width - total) / 2;
    final top = (size.height - h) / 2;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final r = Radius.circular(w * 0.28);
      path.addRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, top, w, h * 0.66), r),
      );
      path.addRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, top + h - w, w, w), r),
      );
      x += w + gap;
    }
    canvas.drawPath(
      path.shift(Offset(w * 0.06, w * 0.12)),
      Paint()
        ..color = const Color(0x55000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.12),
    );
    canvas.drawPath(path, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_BangPainter old) => old.count != count;
}
