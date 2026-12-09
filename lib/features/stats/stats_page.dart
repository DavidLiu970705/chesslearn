import 'package:dartchess/dartchess.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/analysis/accuracy.dart';
import '../../core/chess_utils.dart';
import '../../core/stats/player_stats.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../games/game_review_page.dart';
import '../puzzles/puzzles_page.dart';

const _phaseColors = {
  GamePhase.opening: Palette.opening,
  GamePhase.middlegame: Palette.middlegame,
  GamePhase.endgame: Palette.endgame,
};

String _phaseName(GamePhase p) => switch (p) {
  GamePhase.opening => 'Opening',
  GamePhase.middlegame => 'Middlegame',
  GamePhase.endgame => 'Endgame',
};

enum Period {
  d30('30 days', 30),
  d90('90 days', 90),
  d365('1 year', 365),
  all('All time', null);

  const Period(this.label, this.days);
  final String label;
  final int? days;
}

/// Progress tracking: rating, move quality, phases, time and weaknesses.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  String? _timeClass;
  Period _period = Period.d90;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.games.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.embedded,
          title: const Text('數據'),
        ),
        body: const EmptyHint(
          icon: Icons.insights,
          text: '先到「對局」匯入並分析你的 chess.com 對局，\n這裡就會出現等級分走勢、走法品質和弱點分析',
        ),
      );
    }
    final classes = {for (final g in app.games) g.timeClass}.toList()..sort();
    final tc = _timeClass != null && classes.contains(_timeClass)
        ? _timeClass!
        : _mostPlayed(app, classes);
    final since = _period.days == null
        ? null
        : DateTime.now().subtract(Duration(days: _period.days!));
    final s = PlayerStats.compute(
      app.games,
      openingOf: app.openingFamilyOf,
      timeClass: tc,
      since: since,
    );
    final allTime = PlayerStats.compute(app.games, timeClass: tc);
    final pts = s.ratings[tc] ?? const <RatingPoint>[];
    final allPts = allTime.ratings[tc] ?? const <RatingPoint>[];

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: const Text('數據'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
        children: [
          Row(
            children: [
              _Picker<String>(
                icon: Icons.timer_outlined,
                value: tc,
                items: {for (final c in classes) c: _tcLabel(c)},
                onChanged: (v) => setState(() => _timeClass = v),
              ),
              const SizedBox(width: 12),
              _Picker<Period>(
                icon: Icons.calendar_month_outlined,
                value: _period,
                items: {for (final p in Period.values) p: p.label},
                onChanged: (v) => setState(() => _period = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _RatingHeader(points: pts, allPoints: allPts),
          const SizedBox(height: 16),
          _ResponsiveRow(
            children: [
              Panel(
                title: 'Results',
                child: _Results(s: s),
              ),
              Panel(
                title: 'Accuracy by phase',
                child: _Phases(s: s),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (s.analysedGames == 0)
            Panel(
              child: Row(
                children: [
                  const Icon(Icons.analytics_outlined, color: Palette.brass),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('這段期間還沒有分析過的對局。分析後會出現走法分類、各階段準確率趨勢與時間管理。'),
                  ),
                  FilledButton(
                    onPressed: app.analysingGameId == null
                        ? app.analyseAll
                        : null,
                    child: const Text('全部分析'),
                  ),
                ],
              ),
            )
          else ...[
            Panel(
              title: 'Move quality · ${s.analysedGames} analysed games',
              child: _MoveQuality(s: s),
            ),
            const SizedBox(height: 16),
            Panel(
              title: 'Accuracy trend',
              child: SizedBox(
                height: 200,
                child: _PhaseTrend(points: s.phaseTrend),
              ),
            ),
            const SizedBox(height: 16),
            _ResponsiveRow(
              children: [
                Panel(
                  title: 'Time management',
                  child: _Time(s: s),
                ),
                Panel(
                  title: 'Weaknesses',
                  child: _Weakness(stats: s),
                ),
              ],
            ),
            if (s.highlights.isNotEmpty) ...[
              const SizedBox(height: 16),
              Panel(
                title: 'Your best moves',
                child: _Highlights(items: s.highlights.take(8).toList()),
              ),
            ],
          ],
          const SizedBox(height: 16),
          Panel(
            title: 'Openings',
            child: Column(
              children: [
                for (final e
                    in (s.byOpening.entries.toList()..sort(
                          (a, b) => b.value.games.compareTo(a.value.games),
                        ))
                        .take(10))
                  _wdlRow(e.key, e.value, labelWidth: 200),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _mostPlayed(AppState app, List<String> classes) {
    final counts = <String, int>{};
    for (final g in app.games) {
      counts[g.timeClass] = (counts[g.timeClass] ?? 0) + 1;
    }
    return classes.reduce(
      (a, b) => (counts[a] ?? 0) >= (counts[b] ?? 0) ? a : b,
    );
  }
}

String _tcLabel(String c) =>
    c.isEmpty ? c : c[0].toUpperCase() + c.substring(1);

Widget _wdlRow(String label, Wdl w, {double labelWidth = 80}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 4),
  child: Row(
    children: [
      SizedBox(
        width: labelWidth,
        child: Text(label, overflow: TextOverflow.ellipsis),
      ),
      SizedBox(
        width: 56,
        child: Text('${w.games}', style: const TextStyle(color: Palette.muted)),
      ),
      SizedBox(
        width: 48,
        child: Text(
          '${(w.score * 100).toStringAsFixed(0)}%',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      Expanded(
        child: WdlBar(w: w.wins, d: w.draws, l: w.losses),
      ),
    ],
  ),
);

class _Picker<T> extends StatelessWidget {
  const _Picker({
    required this.icon,
    required this.value,
    required this.items,
    required this.onChanged,
  });
  final IconData icon;
  final T value;
  final Map<T, String> items;
  final void Function(T) onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.only(left: 12, right: 4),
    decoration: BoxDecoration(
      color: Palette.slate,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: Palette.brass),
        const SizedBox(width: 8),
        DropdownButton<T>(
          value: value,
          underline: const SizedBox.shrink(),
          dropdownColor: Palette.raised,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: Palette.ivory,
            fontFamily: AppFonts.family,
          ),
          items: [
            for (final e in items.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    ),
  );
}

class _ResponsiveRow extends StatelessWidget {
  const _ResponsiveRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      if (c.maxWidth < 760) {
        return Column(
          children: [
            for (final w in children)
              Padding(padding: const EdgeInsets.only(bottom: 16), child: w),
          ],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: 16),
              Expanded(child: children[i]),
            ],
          ],
        ),
      );
    },
  );
}

class _RatingHeader extends StatelessWidget {
  const _RatingHeader({required this.points, required this.allPoints});
  final List<RatingPoint> points;
  final List<RatingPoint> allPoints;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const Panel(
        child: Text('這段期間沒有這個時限的對局', style: TextStyle(color: Palette.muted)),
      );
    }
    final current = points.last.rating;
    final delta = current - points.first.rating;
    final highest = allPoints.fold(0, (m, p) => p.rating > m ? p.rating : m);
    final up = delta >= 0;
    return Container(
      decoration: BoxDecoration(
        color: Palette.slate,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$current',
                style: const TextStyle(
                  fontFamily: AppFonts.numerals,
                  fontWeight: FontWeight.w800,
                  fontSize: 72,
                  height: 0.95,
                ),
              ),
              const SizedBox(width: 14),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Rating',
                      style: TextStyle(color: Palette.muted),
                    ),
                    Row(
                      children: [
                        Icon(
                          up ? Icons.arrow_upward : Icons.arrow_downward,
                          size: 20,
                          color: up ? Palette.win : Palette.loss,
                        ),
                        Text(
                          '${delta.abs()}',
                          style: TextStyle(
                            fontFamily: AppFonts.numerals,
                            fontWeight: FontWeight.w800,
                            fontSize: 26,
                            color: up ? Palette.win : Palette.loss,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Spacer(),
              StatBlock(value: '$highest', caption: 'Highest rating', size: 34),
              const SizedBox(width: 24),
              StatBlock(value: '${points.length}', caption: 'Games', size: 34),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(height: 220, child: _RatingChart(points: points)),
        ],
      ),
    );
  }
}

class _RatingChart extends StatelessWidget {
  const _RatingChart({required this.points});
  final List<RatingPoint> points;

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) {
      return const Center(
        child: Text('至少要兩盤才畫得出走勢', style: TextStyle(color: Palette.muted)),
      );
    }
    final t0 = points.first.time.millisecondsSinceEpoch.toDouble();
    final t1 = points.last.time.millisecondsSinceEpoch.toDouble();
    final ys = points.map((p) => p.rating);
    final lo = ((ys.reduce((a, b) => a < b ? a : b) - 40) / 50).floor() * 50.0;
    final hi = ((ys.reduce((a, b) => a > b ? a : b) + 40) / 50).ceil() * 50.0;
    final span = (t1 - t0).clamp(1, double.infinity);
    return LineChart(
      LineChartData(
        minY: lo,
        maxY: hi,
        minX: t0,
        maxX: t1,
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: ((hi - lo) / 4).clamp(25, 400).toDouble(),
          getDrawingHorizontalLine: (_) =>
              const FlLine(color: Palette.line, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              interval: ((hi - lo) / 4).clamp(25, 400).toDouble(),
              getTitlesWidget: (v, m) => Text(
                v.toInt().toString(),
                style: const TextStyle(color: Palette.muted, fontSize: 11),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              interval: span / 4,
              getTitlesWidget: (v, m) {
                final d = DateTime.fromMillisecondsSinceEpoch(v.toInt());
                const months = [
                  'Jan',
                  'Feb',
                  'Mar',
                  'Apr',
                  'May',
                  'Jun',
                  'Jul',
                  'Aug',
                  'Sep',
                  'Oct',
                  'Nov',
                  'Dec',
                ];
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${months[d.month - 1]} ${d.day}',
                    style: const TextStyle(color: Palette.muted, fontSize: 11),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => Palette.raised,
            getTooltipItems: (spots) => [
              for (final s in spots)
                LineTooltipItem(
                  '${s.y.toInt()}',
                  const TextStyle(
                    color: Palette.ivory,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (final p in points)
                FlSpot(
                  p.time.millisecondsSinceEpoch.toDouble(),
                  p.rating.toDouble(),
                ),
            ],
            color: const Color(0xFF8EC5E8),
            barWidth: 2.5,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF8EC5E8).withValues(alpha: 0.45),
                  const Color(0xFF8EC5E8).withValues(alpha: 0.05),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.s});
  final PlayerStats s;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          StatBlock(
            value: '${s.all.wins}',
            caption: 'Won',
            color: Palette.win,
            size: 34,
          ),
          const SizedBox(width: 24),
          StatBlock(
            value: '${s.all.draws}',
            caption: 'Drawn',
            color: Palette.draw,
            size: 34,
          ),
          const SizedBox(width: 24),
          StatBlock(
            value: '${s.all.losses}',
            caption: 'Lost',
            color: Palette.loss,
            size: 34,
          ),
        ],
      ),
      const SizedBox(height: 14),
      _wdlRow('As White', s.byColor[Side.white]!),
      _wdlRow('As Black', s.byColor[Side.black]!),
      const SizedBox(height: 8),
      Text(
        '優勢轉換率 ${_pct(s.conversionRate)}（${s.advantageGames} 盤曾領先 +2）\n'
        '劣勢抵抗力 ${_pct(s.resilienceRate)}（${s.deficitGames} 盤曾落後 −2）',
        style: const TextStyle(color: Palette.muted, height: 1.6),
      ),
    ],
  );
}

String _pct(double? v) => v == null ? '–' : '${(v * 100).toStringAsFixed(0)}%';

class _Phases extends StatelessWidget {
  const _Phases({required this.s});
  final PlayerStats s;

  @override
  Widget build(BuildContext context) {
    if (s.analysedGames == 0) {
      return const Text('分析對局後顯示', style: TextStyle(color: Palette.muted));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            StatBlock(
              value: s.avgAccuracy?.toStringAsFixed(1) ?? '–',
              caption: 'Avg accuracy',
              size: 34,
            ),
            const SizedBox(width: 24),
            StatBlock(
              value: '${s.avgEstimatedRating ?? '–'}',
              caption: 'Avg game rating (est.)',
              size: 34,
            ),
          ],
        ),
        const SizedBox(height: 16),
        for (final p in GamePhase.values)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 100,
                  child: Text(
                    _phaseName(p),
                    style: TextStyle(
                      color: _phaseColors[p],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (s.phaseAvg[p] ?? 0) / 100,
                      minHeight: 10,
                      backgroundColor: Palette.raised,
                      color: _phaseColors[p],
                    ),
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    s.phaseAvg[p]?.toStringAsFixed(0) ?? '–',
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MoveQuality extends StatelessWidget {
  const _MoveQuality({required this.s});
  final PlayerStats s;

  static const _order = [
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
    final total = s.userMoves == 0 ? 1 : s.userMoves;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Proportion strip.
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: SizedBox(
            height: 14,
            child: Row(
              children: [
                for (final c in _order)
                  if (s.classCounts[c]! > 0)
                    Expanded(
                      flex: s.classCounts[c]!,
                      child: Container(color: moveClassColor(c)),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final c in _order)
              SizedBox(
                width: 132,
                child: Row(
                  children: [
                    MoveClassDot(c, size: 26),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${s.classCounts[c]}',
                          style: TextStyle(
                            fontFamily: AppFonts.numerals,
                            fontWeight: FontWeight.w800,
                            fontSize: 22,
                            color: moveClassColor(c),
                            height: 1,
                          ),
                        ),
                        Text(
                          '${c.label} · ${s.perGame(c).toStringAsFixed(1)}/g',
                          style: const TextStyle(
                            color: Palette.muted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '${s.userMoves} 步中，${((s.classCounts[MoveClass.best]! + s.classCounts[MoveClass.excellent]! + s.classCounts[MoveClass.brilliant]! + s.classCounts[MoveClass.great]!) * 100 / total).toStringAsFixed(0)}% 是最佳或接近最佳的著法',
          style: const TextStyle(color: Palette.muted),
        ),
      ],
    );
  }
}

class _PhaseTrend extends StatelessWidget {
  const _PhaseTrend({required this.points});
  final List<PhasePoint> points;

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) {
      return const Center(
        child: Text('至少分析兩盤才看得到趨勢', style: TextStyle(color: Palette.muted)),
      );
    }
    return Column(
      children: [
        Row(
          children: [
            for (final p in GamePhase.values) ...[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: _phaseColors[p],
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _phaseName(p),
                style: const TextStyle(color: Palette.muted, fontSize: 12),
              ),
              const SizedBox(width: 16),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: LineChart(
            LineChartData(
              minY: 0,
              maxY: 100,
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: 25,
                getDrawingHorizontalLine: (_) =>
                    const FlLine(color: Palette.line, strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                bottomTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 32,
                    interval: 25,
                    getTitlesWidget: (v, m) => Text(
                      '${v.toInt()}',
                      style: const TextStyle(
                        color: Palette.muted,
                        fontSize: 11,
                      ),
                    ),
                  ),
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
                    isCurved: true,
                    curveSmoothness: 0.2,
                    dotData: const FlDotData(show: false),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Time extends StatelessWidget {
  const _Time({required this.s});
  final PlayerStats s;

  @override
  Widget build(BuildContext context) {
    final t = s.time;
    if (t.gamesWithClock == 0) {
      return const Text(
        '分析過的對局裡沒有時鐘紀錄（chess.com 的線上對局通常會有）',
        style: TextStyle(color: Palette.muted),
      );
    }
    String sec(double? v) => v == null ? '–' : '${v.toStringAsFixed(1)}s';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final p in GamePhase.values) ...[
              Expanded(
                child: StatBlock(
                  value: sec(t.avgSeconds(p)),
                  caption: '${_phaseName(p)} / move',
                  size: 26,
                  color: _phaseColors[p],
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        Text(
          '時間緊迫時的嚴重失誤率 ${_pct(t.troubleErrorRate)}（${t.troubleMoves} 步）\n'
          '時間充裕時的嚴重失誤率 ${_pct(t.normalErrorRate)}（${t.normalMoves} 步）\n'
          '超時輸掉 ${t.lostOnTime} 盤',
          style: const TextStyle(height: 1.7),
        ),
        if ((t.troubleErrorRate ?? 0) > (t.normalErrorRate ?? 0) * 2 &&
            t.troubleMoves >= 10)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              '時間不夠時失誤明顯變多：開局可以下快一點，把時間留給中局的關鍵局面。',
              style: TextStyle(color: Palette.brass),
            ),
          ),
      ],
    );
  }
}

class _Weakness extends StatelessWidget {
  const _Weakness({required this.stats});
  final PlayerStats stats;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final weakest = s.weakestPhase;
    final recs = <(String, String)>[];
    if (weakest == GamePhase.endgame) {
      recs.add(('Endgame 準確率最低：練殘局題', 'endgame'));
    }
    if (weakest == GamePhase.opening) {
      recs.add(('Opening 準確率最低：複習開局庫，練開局陷阱', 'opening'));
    }
    if (weakest == GamePhase.middlegame) {
      recs.add(('Middlegame 失誤最多：練捉雙與牽制', 'fork'));
    }
    if ((s.conversionRate ?? 1) < 0.7) {
      recs.add(('領先時常常沒贏下來：練把優勢轉成勝利', 'endgame'));
    }
    if (s.perGame(MoveClass.blunder) > 1) {
      recs.add(('平均每盤超過一次 Blunder：練「吃掉沒保護的子」', 'hangingPiece'));
    }
    if (s.perGame(MoveClass.miss) > 0.7) {
      recs.add(('常錯過對手的失誤（Miss）：多練戰術題，找出懲罰著法', 'mix'));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Table(
          columnWidths: const {0: FlexColumnWidth(1.4)},
          children: [
            TableRow(
              children: [
                const SizedBox(),
                for (final c in [
                  MoveClass.inaccuracy,
                  MoveClass.mistake,
                  MoveClass.miss,
                  MoveClass.blunder,
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Center(child: MoveClassDot(c, size: 18)),
                  ),
              ],
            ),
            for (final p in GamePhase.values)
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      _phaseName(p),
                      style: TextStyle(color: _phaseColors[p]),
                    ),
                  ),
                  for (final c in [
                    MoveClass.inaccuracy,
                    MoveClass.mistake,
                    MoveClass.miss,
                    MoveClass.blunder,
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        (s.errorsIn(p, c) /
                                (s.analysedGames == 0 ? 1 : s.analysedGames))
                            .toStringAsFixed(1),
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
          ],
        ),
        const Text(
          '每盤平均次數',
          style: TextStyle(color: Palette.muted, fontSize: 11.5),
        ),
        const SizedBox(height: 12),
        for (final (text, theme) in recs)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: Palette.raised,
              borderRadius: BorderRadius.circular(10),
              child: ListTile(
                dense: true,
                leading: const Icon(
                  Icons.tips_and_updates_outlined,
                  color: Palette.brass,
                ),
                title: Text(text),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => RatedPuzzlePage(theme: theme),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Highlights extends StatelessWidget {
  const _Highlights({required this.items});
  final List<Highlight> items;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 10,
    children: [
      for (final h in items)
        ActionChip(
          avatar: MoveClassDot(h.kind, size: 18),
          label: Text(
            '${formatLine([h.san], startPly: h.ply)}  vs ${h.game.opponent}',
          ),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => GameReviewPage(game: h.game),
            ),
          ),
        ),
    ],
  );
}
