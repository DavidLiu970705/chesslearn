import 'dart:async';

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
  });

  final MoveTree tree;

  /// Engine review of the mainline (from the game analyser), if any.
  final GameAnalysis? analysis;
  final Side orientation;
  final String? whiteLabel;
  final String? blackLabel;
  final String? resultLabel;
  final bool startAtEnd;
  final void Function(List<String> sans)? onPathChanged;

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

  MoveNode get current => _current;

  @override
  void initState() {
    super.initState();
    _app = context.read<AppState>();
    _current = widget.startAtEnd && widget.tree.mainline.isNotEmpty
        ? widget.tree.mainline.last
        : widget.tree.root;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_engineOn) _app.runningEngine?.stop();
    _token++;
    _focus.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  void goTo(MoveNode n) {
    setState(() => _current = n);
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
    if (n != null) goTo(n);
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
          onMove: _onBoardMove,
          shapes: {if (best != null) bestMoveArrow(best)},
          maxSize: 900,
        ),
        if (onVariation)
          const Positioned.fill(
            child: IgnorePointer(child: ColoredBox(color: Color(0x47131A21))),
          ),
      ],
    );

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (node, e) {
        if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        switch (e.logicalKey) {
          case LogicalKeyboardKey.arrowLeft:
            _prev();
          case LogicalKeyboardKey.arrowRight:
            _next();
          case LogicalKeyboardKey.home:
            _first();
          case LogicalKeyboardKey.end:
            _last();
          default:
            return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth > 860;
          final panel = _panel(onVariation, wide: wide);
          if (wide) {
            final boardSize = (c.maxHeight - 72).clamp(240.0, c.maxWidth - 440);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: SizedBox(
                    width: boardSize,
                    child: Column(
                      children: [
                        _playerBar(top: true),
                        SizedBox(
                          width: boardSize,
                          height: boardSize,
                          child: board,
                        ),
                        _playerBar(top: false),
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
    return Container(
      color: Palette.slate,
      child: Column(
        children: [
          if (wide) _engineStrip(compact: false),
          if (widget.analysis != null && widget.analysis!.moves.isNotEmpty)
            SizedBox(
              height: 72,
              child: _EvalGraph(
                analysis: widget.analysis!,
                ply: _current.isMainline ? _current.ply : -1,
                onTap: _goToPly,
              ),
            ),
          _verdict(onVariation),
          const Divider(height: 1),
          Expanded(child: _moveTable()),
          if (widget.resultLabel != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8),
              color: Palette.raised,
              alignment: Alignment.center,
              child: Text(
                widget.resultLabel!,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          _navBar(onVariation),
        ],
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
  Widget _verdict(bool onVariation) {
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
      final better = c.isError && a.bestSan != null ? '，較佳是 ${a.bestSan}' : '';
      content = Row(
        children: [
          MoveClassDot(c, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${formatLine([a.san], startPly: a.ply)}  ',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: c.label,
                    style: TextStyle(
                      color: moveClassColor(c),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(
                    text: better,
                    style: const TextStyle(color: Palette.muted),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            a.evalAfter.format(),
            style: const TextStyle(color: Palette.muted),
          ),
        ],
      );
    } else {
      content = const SizedBox.shrink();
    }
    return SizedBox(
      height: 44,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: content,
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
                  (c.isError || c.isHighlight || c == MoveClass.book)) ...[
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
                      InkWell(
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
          b(
            Icons.delete_outline,
            '刪除這條分支',
            onVariation
                ? () {
                    final start = _current.variationStart!;
                    final back = start.parent!;
                    setState(() => widget.tree.delete(start));
                    goTo(back);
                  }
                : null,
          ),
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
