import 'package:dartchess/dartchess.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/analysis/accuracy.dart';
import '../../core/analysis/game_analysis.dart';
import '../../core/chess_utils.dart';
import '../../core/chesscom/chesscom_client.dart';
import '../../core/openings/repertoire.dart';
import '../analysis/analysis_page.dart';
import '../board/board_view.dart';

Color classColor(MoveClass c) => switch (c) {
  MoveClass.best => Colors.green,
  MoveClass.good => Colors.blueGrey,
  MoveClass.inaccuracy => Colors.amber.shade700,
  MoveClass.mistake => Colors.orange.shade800,
  MoveClass.blunder => Colors.red,
};

class GameReviewPage extends StatefulWidget {
  const GameReviewPage({super.key, required this.game});
  final ImportedGame game;

  @override
  State<GameReviewPage> createState() => _GameReviewPageState();
}

class _GameReviewPageState extends State<GameReviewPage> {
  late final List<ReplayedMove> _moves = replaySan(widget.game.sans);
  int _cursor = 0;

  Position get _pos => _cursor == 0 ? Chess.initial : _moves[_cursor - 1].after;

  AnalyzedMove? get _current {
    final a = widget.game.analysis;
    if (a == null || _cursor == 0 || _cursor > a.moves.length) return null;
    return a.moves[_cursor - 1];
  }

  /// Engine suggestion for the position on the board (= move about to be played).
  AnalyzedMove? get _next {
    final a = widget.game.analysis;
    if (a == null || _cursor >= a.moves.length) return null;
    return a.moves[_cursor];
  }

  Future<void> _saveOpening() async {
    final app = context.read<AppState>();
    final eco = app.eco;
    final id = eco?.identify(_moves);
    final plies = (id?.bookPlies ?? 0) > 0 ? id!.bookPlies : 10;
    final sans = widget.game.sans.take(plies).toList();
    await app.upsertLine(
      RepertoireLine(
        id: 'game-${DateTime.now().millisecondsSinceEpoch}',
        name: id?.opening?.name ?? '來自對局 vs ${widget.game.opponent}',
        side: widget.game.userColor,
        sans: sans,
        tags: {'來自我的對局'},
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已加入開局庫：${formatLine(sans)}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final g = widget.game;
    final a = g.analysis;
    final next = _next;
    final cur = _current;
    final analysing = app.analysingGameId == g.id;
    return Scaffold(
      appBar: AppBar(
        title: Text('${g.white} vs ${g.black}'),
        actions: [
          IconButton(
            tooltip: '存入開局庫',
            icon: const Icon(Icons.bookmark_add_outlined),
            onPressed: _saveOpening,
          ),
          IconButton(
            tooltip: '在分析棋盤打開',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    AnalysisPage(initialSans: g.sans.take(_cursor).toList()),
              ),
            ),
          ),
        ],
      ),
      body: splitLayout(
        board: BoardView(
          position: _pos,
          interactive: false,
          orientation: g.userColor,
          lastMove: _cursor == 0 ? null : Move.parse(_moves[_cursor - 1].uci),
          shapes: {if (next?.bestUci != null) bestMoveArrow(next!.bestUci!)},
        ),
        side: ListView(
          padding: const EdgeInsets.all(8),
          children: [
            if (a == null)
              Card(
                child: ListTile(
                  title: const Text('這盤還沒分析'),
                  subtitle: analysing
                      ? LinearProgressIndicator(value: app.analysisProgress)
                      : Text(
                          '用 Stockfish（深度 ${app.settings.analysisDepth}）逐步分析',
                        ),
                  trailing: analysing
                      ? null
                      : FilledButton(
                          onPressed: app.analysingGameId == null
                              ? () => app.analyseGame(g).catchError((Object e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('分析失敗：$e')),
                                    );
                                  }
                                })
                              : null,
                          child: const Text('開始分析'),
                        ),
                ),
              )
            else ...[
              _Summary(analysis: a, userColor: g.userColor),
              SizedBox(
                height: 140,
                child: _EvalChart(
                  analysis: a,
                  cursor: _cursor,
                  onTap: (i) => setState(() => _cursor = i),
                ),
              ),
              if (cur != null)
                Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: classColor(cur.classification),
                      foregroundColor: Colors.white,
                      child: Text(
                        cur.classification.glyph.isEmpty
                            ? '✓'
                            : cur.classification.glyph,
                      ),
                    ),
                    title: Text(
                      '${formatLine([cur.san], startPly: cur.ply)}：${cur.classification.label}',
                    ),
                    subtitle: Text(
                      '評估 ${cur.evalBefore.format()} → ${cur.evalAfter.format()}'
                      '${cur.bestSan != null && cur.classification.index >= MoveClass.inaccuracy.index ? '\n較佳：${cur.bestSan}' : ''}'
                      '\n階段：${cur.phase.label}',
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var i = 0; i < _moves.length; i++)
                  ChoiceChip(
                    label: Text(
                      formatLine([_moves[i].san], startPly: i + 1) +
                          (a != null && i < a.moves.length
                              ? a.moves[i].classification.glyph
                              : ''),
                      style: TextStyle(
                        color:
                            a != null &&
                                i < a.moves.length &&
                                a.moves[i].classification.index >= 2
                            ? classColor(a.moves[i].classification)
                            : null,
                      ),
                    ),
                    selected: _cursor == i + 1,
                    onSelected: (_) => setState(() => _cursor = i + 1),
                  ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  onPressed: () => setState(() => _cursor = 0),
                  icon: const Icon(Icons.first_page),
                ),
                IconButton(
                  onPressed: () => setState(
                    () => _cursor = (_cursor - 1).clamp(0, _moves.length),
                  ),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  onPressed: () => setState(
                    () => _cursor = (_cursor + 1).clamp(0, _moves.length),
                  ),
                  icon: const Icon(Icons.chevron_right),
                ),
                IconButton(
                  onPressed: () => setState(() => _cursor = _moves.length),
                  icon: const Icon(Icons.last_page),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.analysis, required this.userColor});
  final GameAnalysis analysis;
  final Side userColor;

  @override
  Widget build(BuildContext context) {
    Widget col(Side s) {
      final sum = analysis.side(s);
      String pa(GamePhase p) => sum.phaseAccuracy(p)?.toStringAsFixed(0) ?? '–';
      return Expanded(
        child: Column(
          children: [
            Text(
              s == Side.white ? '白方' : '黑方',
              style: TextStyle(
                fontWeight: s == userColor ? FontWeight.bold : null,
              ),
            ),
            Text(
              sum.accuracy.toStringAsFixed(1),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text('平均損失 ${sum.acpl.toStringAsFixed(0)} cp'),
            Text(
              '?! ${sum.count(MoveClass.inaccuracy)}  ? ${sum.count(MoveClass.mistake)}  ?? ${sum.count(MoveClass.blunder)}',
            ),
            Text(
              '開 ${pa(GamePhase.opening)} / 中 ${pa(GamePhase.middlegame)} / 殘 ${pa(GamePhase.endgame)}',
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(children: [col(Side.white), col(Side.black)]),
      ),
    );
  }
}

class _EvalChart extends StatelessWidget {
  const _EvalChart({
    required this.analysis,
    required this.cursor,
    required this.onTap,
  });
  final GameAnalysis analysis;
  final int cursor;
  final void Function(int) onTap;

  @override
  Widget build(BuildContext context) {
    final spots = [
      if (analysis.moves.isNotEmpty)
        FlSpot(0, winPercent(analysis.moves.first.evalBefore.centipawns)),
      for (final m in analysis.moves)
        FlSpot(m.ply.toDouble(), winPercent(m.evalAfter.centipawns)),
    ];
    return LineChart(
      LineChartData(
        minY: 0,
        maxY: 100,
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: false),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            HorizontalLine(y: 50, color: Colors.grey, strokeWidth: 0.5),
          ],
          verticalLines: [
            VerticalLine(
              x: cursor.toDouble(),
              color: Colors.blue,
              strokeWidth: 1,
            ),
          ],
        ),
        lineTouchData: LineTouchData(
          handleBuiltInTouches: false,
          touchCallback: (event, resp) {
            final spot = resp?.lineBarSpots?.firstOrNull;
            if (event is FlTapUpEvent && spot != null) onTap(spot.x.toInt());
          },
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: false,
            dotData: FlDotData(
              show: true,
              checkToShowDot: (s, _) {
                final i = s.x.toInt() - 1;
                return i >= 0 &&
                    analysis.moves[i].classification.index >=
                        MoveClass.mistake.index;
              },
            ),
            color: Colors.black54,
            barWidth: 1.5,
            belowBarData: BarAreaData(show: true, color: Colors.white),
            aboveBarData: BarAreaData(show: true, color: Colors.black12),
          ),
        ],
      ),
    );
  }
}
