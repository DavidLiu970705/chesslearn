import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/analysis/accuracy.dart';
import '../../core/analysis/game_analysis.dart';
import '../../core/chess_utils.dart';
import '../../core/chesscom/chesscom_client.dart';
import '../../core/move_tree.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../analysis/analysis_board.dart';

/// Game review: summary report on top (accuracy, estimated rating, move
/// classes), then the analysis board with branching.
class GameReviewPage extends StatefulWidget {
  const GameReviewPage({super.key, required this.game});
  final ImportedGame game;

  @override
  State<GameReviewPage> createState() => _GameReviewPageState();
}

class _GameReviewPageState extends State<GameReviewPage> {
  late final MoveTree _tree = MoveTree.fromSans(widget.game.sans);
  bool _showReport = true;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final g = widget.game;
    final a = g.analysis;
    final analysing = app.analysingGameId == g.id;
    final result = switch (g.result) {
      GameResult.win => g.userColor == Side.white ? '1–0' : '0–1',
      GameResult.loss => g.userColor == Side.white ? '0–1' : '1–0',
      GameResult.draw => '½–½',
    };
    return Scaffold(
      appBar: AppBar(
        title: Text('${g.white} vs ${g.black}'),
        actions: [
          if (a != null)
            IconButton(
              tooltip: _showReport ? '收起報告' : '顯示報告',
              onPressed: () => setState(() => _showReport = !_showReport),
              icon: Icon(_showReport ? Icons.expand_less : Icons.insights),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (a == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Panel(
                child: Row(
                  children: [
                    const Icon(Icons.analytics_outlined, color: Palette.brass),
                    const SizedBox(width: 12),
                    Expanded(
                      child: analysing
                          ? LinearProgressIndicator(value: app.analysisProgress)
                          : Text(
                              '用 ${app.selectedEngine.name}（每步 ${(app.settings.analysisMs / 1000).toStringAsFixed(1)} 秒）逐步分析，找出 Brilliant、Blunder 和轉折點',
                            ),
                    ),
                    const SizedBox(width: 12),
                    if (analysing)
                      TextButton.icon(
                        onPressed: app.cancelAnalysis,
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: const Text('停止'),
                      )
                    else
                      FilledButton(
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
                  ],
                ),
              ),
            )
          else if (_showReport)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: _Report(game: g, analysis: a),
            ),
          Expanded(
            child: AnalysisBoard(
              key: ValueKey(a == null),
              tree: _tree,
              analysis: a,
              orientation: g.userColor,
              whiteLabel: '${g.white} (${g.whiteElo ?? '?'})',
              blackLabel: '${g.black} (${g.blackElo ?? '?'})',
              resultLabel: _endReason(g.endReason).isEmpty
                  ? result
                  : '$result  ·  ${_endReason(g.endReason)}',
            ),
          ),
        ],
      ),
    );
  }
}

String _endReason(String? r) => switch (r) {
  'checkmated' => '將死',
  'resigned' => '認輸',
  'timeout' => '超時',
  'abandoned' => '棄賽',
  'agreed' => '協議和棋',
  'repetition' => '三次重複',
  'stalemate' => '逼和',
  'insufficient' => '子力不足',
  '50move' => '50 步規則',
  'timevsinsufficient' => '超時（對方子力不足）',
  _ => '',
};

/// Report card: per-side accuracy, estimated game rating and counts per class.
class _Report extends StatelessWidget {
  const _Report({required this.game, required this.analysis});
  final ImportedGame game;
  final GameAnalysis analysis;

  static const _shown = [
    MoveClass.brilliant,
    MoveClass.great,
    MoveClass.best,
    MoveClass.excellent,
    MoveClass.good,
    MoveClass.book,
    MoveClass.inaccuracy,
    MoveClass.mistake,
    MoveClass.miss,
    MoveClass.blunder,
  ];

  @override
  Widget build(BuildContext context) {
    final w = analysis.side(Side.white);
    final b = analysis.side(Side.black);
    Widget sideHead(String name, SideSummary s, bool me) => Expanded(
      child: Column(
        children: [
          Text(
            name,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: me ? Palette.brass : Palette.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          StatBlock(
            value: s.accuracy.toStringAsFixed(1),
            caption: 'Accuracy',
            size: 34,
          ),
          const SizedBox(height: 6),
          Text(
            'Game rating ≈ ${s.estimatedRating}',
            style: const TextStyle(color: Palette.muted, fontSize: 12),
          ),
        ],
      ),
    );
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: LayoutBuilder(
        builder: (context, c) {
          final table = Column(
            children: [
              for (final cls in _shown)
                SizedBox(
                  height: 22,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 30,
                        child: Text(
                          '${w.count(cls)}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: moveClassColor(cls),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            MoveClassDot(cls, size: 14),
                            const SizedBox(width: 6),
                            Text(
                              cls.label,
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 30,
                        child: Text(
                          '${b.count(cls)}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: moveClassColor(cls),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
          // Everything about accuracy sits together: players and overall
          // accuracy, then the per-phase accuracy in the same two columns.
          final accuracy = Column(
            children: [
              Row(
                children: [
                  sideHead(game.white, w, game.userColor == Side.white),
                  const SizedBox(width: _PhaseRows.labelWidth),
                  sideHead(game.black, b, game.userColor == Side.black),
                ],
              ),
              const SizedBox(height: 8),
              _PhaseRows(w: w, b: b),
              if (analysis.engine != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${analysis.engine} · 平均深度 ${analysis.depth}',
                    style: const TextStyle(color: Palette.muted, fontSize: 11),
                  ),
                ),
            ],
          );
          if (c.maxWidth > 760) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 6, child: accuracy),
                const SizedBox(width: 24),
                Expanded(flex: 4, child: table),
              ],
            );
          }
          return Column(children: [accuracy, const Divider(height: 20), table]);
        },
      ),
    );
  }
}

class _PhaseRows extends StatelessWidget {
  const _PhaseRows({required this.w, required this.b});
  final SideSummary w, b;

  /// Width of the middle label column (shared with the player heads above).
  static const labelWidth = 72.0;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, double? x, double? y) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              x?.toStringAsFixed(0) ?? '–',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(
            width: labelWidth,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.muted),
            ),
          ),
          Expanded(
            child: Text(
              y?.toStringAsFixed(0) ?? '–',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    return Column(
      children: [
        row(
          '開局',
          w.phaseAccuracy(GamePhase.opening),
          b.phaseAccuracy(GamePhase.opening),
        ),
        row(
          '中局',
          w.phaseAccuracy(GamePhase.middlegame),
          b.phaseAccuracy(GamePhase.middlegame),
        ),
        row(
          '殘局',
          w.phaseAccuracy(GamePhase.endgame),
          b.phaseAccuracy(GamePhase.endgame),
        ),
      ],
    );
  }
}
