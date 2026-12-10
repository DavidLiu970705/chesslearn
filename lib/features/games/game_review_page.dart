import 'dart:math' as math;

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
import '../../ui/player_avatar.dart';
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

  @override
  void initState() {
    super.initState();
    // A review made with older classification rules is redone right away.
    final app = context.read<AppState>();
    if ((widget.game.analysis?.isStale ?? false) &&
        app.analysingGameId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) app.analyseGame(widget.game).catchError((Object _) {});
      });
    }
  }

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
          if (a != null && !analysing)
            IconButton(
              tooltip: '用 ${app.selectedEngine.name} 重新分析',
              icon: const Icon(Icons.refresh),
              onPressed: app.analysingGameId == null
                  ? () => app.analyseGame(g).catchError((Object e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('分析失敗：$e')));
                      }
                    })
                  : null,
            ),
        ],
      ),
      body: Column(
        children: [
          if (a == null || analysing)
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
            ),
          Expanded(
            child: AnalysisBoard(
              key: ValueKey(a == null),
              tree: _tree,
              analysis: a,
              summary: a == null ? null : _Report(game: g, analysis: a),
              lockMainline: true,
              whiteName: g.white,
              whiteElo: g.whiteElo,
              blackElo: g.blackElo,
              blackName: g.black,
              clocks: g.clocks,
              timeSpent: g.timeSpent,
              clockBase: parseTimeControl(g.timeControl)?.base.toDouble(),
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

  /// A time row in the phone summary: label on the left (may wrap), the
  /// values under each player.
  Widget _phoneTimeRow(
    String label,
    String a,
    String b,
    double lw,
    Color? color,
  ) {
    final style = TextStyle(
      fontFamily: AppFonts.numerals,
      fontSize: 22,
      fontWeight: FontWeight.w800,
      color: color,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: lw,
            child: Text(
              label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ),
          Expanded(
            child: Center(child: Text(a, style: style)),
          ),
          const SizedBox(width: 44),
          Expanded(
            child: Center(child: Text(b, style: style)),
          ),
        ],
      ),
    );
  }

  /// Average think per move, and mistakes made while short of time (under
  /// 15% of the starting clock, or 10 seconds).
  List<Widget> _timeRows(double lw, {bool phone = false}) {
    final spent = game.timeSpent;
    final clocks = game.clocks;
    final base = parseTimeControl(game.timeControl)?.base.toDouble();
    if (spent.isEmpty || clocks.isEmpty || base == null) return const [];
    final limit = math.max(10.0, base * 0.15);
    double avg(Side s) {
      final xs = [
        for (var i = 0; i < spent.length; i++)
          if ((i.isEven ? Side.white : Side.black) == s && spent[i] != null)
            spent[i]!,
      ];
      return xs.isEmpty ? 0 : xs.reduce((a, b) => a + b) / xs.length;
    }

    int pressured(Side s) {
      var n = 0;
      for (final m in analysis.moves) {
        if (m.mover != s || !m.classification.isError) continue;
        // Own clock before this move.
        final before = m.ply >= 3 && m.ply - 3 < clocks.length
            ? clocks[m.ply - 3]
            : base;
        if (before != null && before < limit) n++;
      }
      return n;
    }

    Widget row(String label, String a, String b, {Color? color}) => phone
        ? _phoneTimeRow(label, a, b, lw, color)
        : SizedBox(
            height: 28,
            child: Row(
              children: [
                for (final (i, v) in [a, label, b].indexed)
                  i == 1
                      ? SizedBox(
                          width: lw,
                          child: Text(
                            v,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 13),
                          ),
                        )
                      : Expanded(
                          child: Text(
                            v,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: color,
                            ),
                          ),
                        ),
              ],
            ),
          );
    final pw = pressured(Side.white), pb = pressured(Side.black);
    return [
      const Divider(height: 22),
      row('平均每步用時', formatSpent(avg(Side.white)), formatSpent(avg(Side.black))),
      row(
        '時間壓力下的失誤',
        '$pw',
        '$pb',
        color: pw + pb > 0 ? Palette.loss : Palette.muted,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) =>
        c.maxWidth < 560 ? _phone(context) : _desktop(context),
  );

  /// Phone summary: a coach line, then players, accuracy and the move
  /// classes as rows with the white count left and black count right.
  Widget _phone(BuildContext context) {
    final w = analysis.side(Side.white);
    final b = analysis.side(Side.black);
    final winner = switch (game.result) {
      GameResult.win => game.userColor,
      GameResult.loss => game.userColor.opposite,
      GameResult.draw => null,
    };
    final line = switch (winner) {
      Side.white => '白方這盤贏得漂亮。',
      Side.black => '黑方這盤贏得漂亮。',
      null => '雙方戰成和棋。',
    };
    const labelW = 76.0;
    Widget row(String label, Widget a, Widget mid, Widget z, {double h = 54}) =>
        SizedBox(
          height: h,
          child: Row(
            children: [
              SizedBox(
                width: labelW,
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Expanded(child: Center(child: a)),
              SizedBox(width: 44, child: Center(child: mid)),
              Expanded(child: Center(child: z)),
            ],
          ),
        );
    Widget avatar(String name, Side s) => Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: winner == s ? const Color(0xFF81B64C) : Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: PlayerAvatar(name, size: 64),
    );
    Widget acc(SideSummary s, bool light) => Container(
      width: 104,
      height: 50,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: light ? const Color(0xFFEFEFEF) : const Color(0xFF4A4846),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        s.accuracy.toStringAsFixed(1),
        style: TextStyle(
          fontFamily: AppFonts.numerals,
          fontSize: 28,
          fontWeight: FontWeight.w800,
          color: light ? const Color(0xFF262421) : Colors.white,
        ),
      ),
    );
    Widget count(SideSummary s, MoveClass cls) => Text(
      '${s.count(cls)}',
      style: TextStyle(
        fontFamily: AppFonts.numerals,
        fontSize: 26,
        fontWeight: FontWeight.w800,
        color: moveClassColor(cls),
      ),
    );
    Widget name(String n) => Text(
      n,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            line,
            style: const TextStyle(color: Color(0xFF262421), fontSize: 16),
          ),
        ),
        const SizedBox(height: 14),
        row('', name(game.white), const SizedBox(), name(game.black), h: 26),
        row(
          '棋手',
          avatar(game.white, Side.white),
          const SizedBox(),
          avatar(game.black, Side.black),
          h: 84,
        ),
        row('精度', acc(w, true), const SizedBox(), acc(b, false), h: 66),
        row(
          '評分',
          Text('${w.estimatedRating}', style: const TextStyle(fontSize: 16)),
          const SizedBox(),
          Text('${b.estimatedRating}', style: const TextStyle(fontSize: 16)),
          h: 34,
        ),
        const Divider(height: 18),
        for (final cls in _shown)
          row(
            cls.label,
            count(w, cls),
            MoveClassDot(cls, size: 34),
            count(b, cls),
          ),
        ..._timeRows(labelW),
      ],
    );
  }

  Widget _desktop(BuildContext context) {
    final w = analysis.side(Side.white);
    final b = analysis.side(Side.black);
    Widget sideHead(String name, SideSummary s, bool me) => Expanded(
      child: Column(
        children: [
          PlayerAvatar(name, size: 44),
          const SizedBox(height: 6),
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
    const lw = _PhaseRows.labelWidth;
    Widget count(SideSummary s, MoveClass cls) => Expanded(
      child: Text(
        '${s.count(cls)}',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: s.count(cls) == 0 ? Palette.muted : moveClassColor(cls),
          fontWeight: FontWeight.w800,
          fontSize: 15,
        ),
      ),
    );
    // One column per player with the labels between them, from the names
    // and accuracy down through the phases and every move class.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            sideHead(game.white, w, game.userColor == Side.white),
            const SizedBox(width: lw),
            sideHead(game.black, b, game.userColor == Side.black),
          ],
        ),
        const SizedBox(height: 10),
        _PhaseRows(w: w, b: b),
        const Divider(height: 22),
        for (final cls in _shown)
          SizedBox(
            height: 30,
            child: Row(
              children: [
                count(w, cls),
                SizedBox(
                  width: lw,
                  child: Row(
                    children: [
                      MoveClassDot(cls, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          cls.label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
                count(b, cls),
              ],
            ),
          ),
        ..._timeRows(lw),
        if (analysis.engine != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '${analysis.engine} · 平均深度 ${analysis.depth}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.muted, fontSize: 11),
            ),
          ),
      ],
    );
  }
}

class _PhaseRows extends StatelessWidget {
  const _PhaseRows({required this.w, required this.b});
  final SideSummary w, b;

  /// Width of the middle label column (shared with the player heads above).
  static const labelWidth = 120.0;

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
