import 'package:dartchess/dartchess.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/stats/player_stats.dart';
import '../openings/tree_view.dart';
import '../puzzles/puzzles_page.dart';

const _phaseColors = {
  GamePhase.opening: Color(0xFF2E7DD7),
  GamePhase.middlegame: Color(0xFFE08A1E),
  GamePhase.endgame: Color(0xFF7B4FC9),
};

/// "My data": results, rating trend, accuracy per phase and weaknesses.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});
  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  String? _timeClass;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.games.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('我的數據')),
        body: const Center(child: Text('先到「對局」匯入並分析對局，這裡會顯示你的棋力數據')),
      );
    }
    final s = PlayerStats.compute(app.games, openingOf: app.openingFamilyOf);
    final classes = s.ratings.keys.toList()..sort();
    final tc = _timeClass != null && classes.contains(_timeClass)
        ? _timeClass!
        : classes.firstOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('我的數據')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _card(
            context,
            '成績',
            Column(
              children: [
                for (final side in [Side.white, Side.black])
                  _wdlRow(side == Side.white ? '執白' : '執黑', s.byColor[side]!),
                for (final e in s.byTimeClass.entries) _wdlRow(e.key, e.value),
              ],
            ),
          ),
          if (tc != null)
            _card(
              context,
              '等級分走勢',
              SizedBox(
                height: 180,
                child: _RatingChart(points: s.ratings[tc]!),
              ),
              trailing: DropdownButton<String>(
                value: tc,
                items: [
                  for (final c in classes)
                    DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (v) => setState(() => _timeClass = v),
              ),
            ),
          if (s.analysedGames == 0)
            _card(
              context,
              '各階段表現',
              const Text('還沒有分析過的對局。到「對局」按「全部分析」後，這裡會出現開局／中局／殘局準確率與弱點分析。'),
            )
          else ...[
            _card(
              context,
              '各階段準確率（已分析 ${s.analysedGames} 盤）',
              Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      for (final p in GamePhase.values)
                        Column(
                          children: [
                            Text(
                              p.label,
                              style: TextStyle(color: _phaseColors[p]),
                            ),
                            Text(
                              s.phaseAvg[p]?.toStringAsFixed(1) ?? '–',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 180,
                    child: _PhaseChart(points: s.phaseTrend),
                  ),
                ],
              ),
            ),
            _card(context, '弱點分析', _Weakness(stats: s)),
          ],
          _card(
            context,
            '開局成績（依開局家族）',
            Column(
              children: [
                for (final e
                    in (s.byOpening.entries.toList()..sort(
                          (a, b) => b.value.games.compareTo(a.value.games),
                        ))
                        .take(12))
                  _wdlRow(e.key, e.value, labelWidth: 180),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(
    BuildContext context,
    String title,
    Widget child, {
    Widget? trailing,
  }) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    ),
  );

  Widget _wdlRow(String label, Wdl w, {double labelWidth = 80}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: labelWidth,
          child: Text(label, overflow: TextOverflow.ellipsis),
        ),
        SizedBox(width: 56, child: Text('${w.games} 盤')),
        SizedBox(
          width: 52,
          child: Text('${(w.score * 100).toStringAsFixed(0)}%'),
        ),
        Expanded(
          child: WdlBar(
            w: w.wins,
            d: w.draws,
            l: w.losses,
            colors: const [Colors.green, Colors.grey, Colors.redAccent],
          ),
        ),
      ],
    ),
  );
}

class _RatingChart extends StatelessWidget {
  const _RatingChart({required this.points});
  final List<RatingPoint> points;

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) return const Center(child: Text('資料不足'));
    final ys = points.map((p) => p.rating);
    final minY = ys.reduce((a, b) => a < b ? a : b) - 30.0;
    final maxY = ys.reduce((a, b) => a > b ? a : b) + 30.0;
    return LineChart(
      LineChartData(
        minY: minY,
        maxY: maxY,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: const FlTitlesData(
          topTitles: AxisTitles(),
          rightTitles: AxisTitles(),
          bottomTitles: AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(showTitles: true, reservedSize: 44),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < points.length; i++)
                FlSpot(i.toDouble(), points[i].rating.toDouble()),
            ],
            dotData: const FlDotData(show: false),
            color: const Color(0xFF2E7DD7),
            barWidth: 2,
          ),
        ],
      ),
    );
  }
}

class _PhaseChart extends StatelessWidget {
  const _PhaseChart({required this.points});
  final List<PhasePoint> points;

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) return const Center(child: Text('至少分析兩盤才看得到趨勢'));
    return LineChart(
      LineChartData(
        minY: 0,
        maxY: 100,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: const FlTitlesData(
          topTitles: AxisTitles(),
          rightTitles: AxisTitles(),
          bottomTitles: AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(showTitles: true, reservedSize: 32),
          ),
        ),
        lineBarsData: [
          for (final p in GamePhase.values)
            LineChartBarData(
              spots: [
                for (var i = 0; i < points.length; i++)
                  if (points[i].byPhase[p] != null)
                    FlSpot(i.toDouble(), points[i].byPhase[p]!),
              ],
              color: _phaseColors[p],
              barWidth: 2,
              dotData: const FlDotData(show: false),
            ),
        ],
      ),
    );
  }
}

class _Weakness extends StatelessWidget {
  const _Weakness({required this.stats});
  final PlayerStats stats;

  String _pct(double? v) =>
      v == null ? '–' : '${(v * 100).toStringAsFixed(0)}%';

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final weakest = s.weakestPhase;
    final perGame = s.analysedGames == 0 ? 1 : s.analysedGames;
    final recs = <(String, String)>[];
    if (weakest == GamePhase.endgame) recs.add(('殘局準確率最低，練殘局題', 'endgame'));
    if (weakest == GamePhase.opening) {
      recs.add(('開局準確率最低，複習你的開局課程與開局陷阱', 'opening'));
    }
    if (weakest == GamePhase.middlegame) recs.add(('中局失誤最多，練捉雙與牽制', 'fork'));
    if ((s.conversionRate ?? 1) < 0.7) {
      recs.add(('優勢常常沒贏下來，練「把優勢變勝利」的技巧', 'endgame'));
    }
    if (s.blundersByPhase.values.fold(0, (a, b) => a + b) / perGame > 1) {
      recs.add(('平均每盤超過一次漏著，練「吃掉沒保護的子」', 'hangingPiece'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Table(
          columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(1)},
          children: [
            _row(
              '優勢轉換率（曾領先 +2 後獲勝）',
              '${_pct(s.conversionRate)}（${s.advantageGames} 盤）',
            ),
            _row(
              '劣勢抵抗力（曾落後 −2 後不輸）',
              '${_pct(s.resilienceRate)}（${s.deficitGames} 盤）',
            ),
            for (final p in GamePhase.values)
              _row(
                '${p.label}每盤漏著／錯誤',
                '${(s.blundersByPhase[p]! / perGame).toStringAsFixed(2)} / ${(s.mistakesByPhase[p]! / perGame).toStringAsFixed(2)}',
              ),
          ],
        ),
        const SizedBox(height: 12),
        for (final (text, theme) in recs)
          Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: ListTile(
              leading: const Icon(Icons.tips_and_updates_outlined),
              title: Text(text),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PuzzlesPage(initialTheme: theme),
                ),
              ),
            ),
          ),
      ],
    );
  }

  TableRow _row(String k, String v) => TableRow(
    children: [
      Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(k)),
      Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(v)),
    ],
  );
}
