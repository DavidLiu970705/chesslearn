import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/puzzles/puzzle_modes.dart';
import '../../core/puzzles/puzzles.dart';
import '../../ui/layout.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'puzzle_solver.dart';

/// Tactics section: rated puzzles, timed modes and theme practice.
class PuzzlesPage extends StatelessWidget {
  const PuzzlesPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final bank = app.puzzleBank;
    void open(Widget page) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !embedded,
        title: const Text('戰術'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Panel(
            accent: Palette.tactics,
            title: '積分謎題',
            trailing: FilledButton.icon(
              onPressed: () => open(const RatedPuzzlePage()),
              icon: const Icon(Icons.play_arrow, size: 18),
              label: const Text('開始'),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                StatBlock(
                  value: '${app.puzzleRating}',
                  caption: '謎題等級分 · 已解 ${app.puzzleGames} 題',
                  size: 48,
                  color: Palette.tactics,
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: SizedBox(
                    height: 70,
                    child: _RatingSpark(
                      points: [
                        for (final h in app.puzzleRatingHistory) h.rating,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth > 760
                  ? (c.maxWidth - 36) / 4
                  : (c.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final m in TimedMode.values)
                    SizedBox(
                      width: w,
                      child: _ModeCard(
                        mode: m,
                        best: app.bestScore(m),
                        onTap: () => open(TimedPuzzlePage(mode: m)),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          Text('主題練習', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            bank == null
                ? '題庫尚未打包，主題練習會改用 Lichess 線上題目'
                : '離線題庫 ${bank.length} 題，難度 ${bank.minRating}–${bank.maxRating}',
            style: const TextStyle(color: Palette.muted),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in puzzleThemes.entries)
                if (e.key != 'mix')
                  ActionChip(
                    label: Text(e.value),
                    onPressed: () => open(RatedPuzzlePage(theme: e.key)),
                  ),
            ],
          ),
          if (app.timedSessions.isNotEmpty) ...[
            const SizedBox(height: 24),
            Panel(
              title: '最近的限時挑戰',
              child: Column(
                children: [
                  for (final t in app.timedSessions.reversed.take(8))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 120,
                            child: Text(
                              TimedMode.values
                                  .byName(t['mode'] as String)
                                  .title,
                            ),
                          ),
                          SizedBox(
                            width: 80,
                            child: Text(
                              '${t['solved']} 題',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '表現分 ${t['perf']} · 最難解到 ${t['high']}',
                              style: const TextStyle(color: Palette.muted),
                            ),
                          ),
                          Text(
                            DateTime.fromMillisecondsSinceEpoch(t['at'] as int)
                                .toLocal()
                                .toString()
                                .substring(5, 16),
                            style: const TextStyle(
                              color: Palette.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.mode,
    required this.best,
    required this.onTap,
  });
  final TimedMode mode;
  final int best;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final icon = switch (mode) {
      TimedMode.rush3 || TimedMode.rush5 => Icons.bolt,
      TimedMode.storm => Icons.thunderstorm_outlined,
      TimedMode.survival => Icons.favorite_border,
    };
    return Material(
      color: Palette.slate,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Palette.tactics),
              const SizedBox(height: 10),
              Text(mode.title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                mode.rules,
                style: const TextStyle(
                  color: Palette.muted,
                  fontSize: 12.5,
                  height: 1.4,
                ),
                maxLines: 3,
              ),
              const SizedBox(height: 10),
              Text(
                best == 0 ? '還沒挑戰過' : '最佳 $best 題',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RatingSpark extends StatelessWidget {
  const _RatingSpark({required this.points});
  final List<int> points;

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) return const SizedBox.shrink();
    final pts = points.length > 200
        ? points.sublist(points.length - 200)
        : points;
    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < pts.length; i++)
                FlSpot(i.toDouble(), pts[i].toDouble()),
            ],
            color: Palette.tactics,
            barWidth: 2,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: Palette.tactics.withValues(alpha: 0.15),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Rated

class RatedPuzzlePage extends StatefulWidget {
  const RatedPuzzlePage({super.key, this.theme = 'mix'});
  final String theme;

  @override
  State<RatedPuzzlePage> createState() => _RatedPuzzlePageState();
}

class _RatedPuzzlePageState extends State<RatedPuzzlePage> {
  final _solverKey = GlobalKey<PuzzleSolverState>();
  Puzzle? _puzzle;
  bool? _result;
  int? _delta;
  String _hintText = '';
  final _seen = <String>{};

  @override
  void initState() {
    super.initState();
    _next();
  }

  Future<void> _next() async {
    final app = context.read<AppState>();
    setState(() {
      _puzzle = null;
      _result = null;
      _delta = null;
      _hintText = '';
    });
    final p = await app.nextPuzzle(
      rating: app.puzzleRating,
      theme: widget.theme,
      exclude: _seen,
    );
    _seen.add(p.id);
    if (mounted) setState(() => _puzzle = p);
  }

  Future<void> _done(bool solved) async {
    final p = _puzzle!;
    final delta = await context.read<AppState>().recordRatedPuzzle(
      p.rating ?? 1500,
      solved,
    );
    if (mounted) {
      setState(() {
        _result = solved;
        _delta = delta;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final p = _puzzle;
    final themeName = puzzleThemes[widget.theme] ?? widget.theme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.theme == 'mix' ? '積分謎題' : themeName)),
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : splitLayout(
              board: PuzzleSolver(key: _solverKey, puzzle: p, onDone: _done),
              side: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  StatBlock(
                    value: '${app.puzzleRating}',
                    caption: _delta == null
                        ? '謎題等級分'
                        : '謎題等級分  ${_delta! >= 0 ? '+' : ''}$_delta',
                    color: _delta == null
                        ? Palette.ivory
                        : (_delta! >= 0 ? Palette.win : Palette.loss),
                    size: 44,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _result == null
                        ? '${p.position.turn.name == 'white' ? 'White' : 'Black'} to move'
                        : (_result! ? '解開了！' : '這題沒有一次解出'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Puzzle rating ${p.rating ?? '?'}',
                    style: const TextStyle(color: Palette.muted),
                  ),
                  if (_hintText.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      _hintText,
                      style: const TextStyle(color: Palette.brass),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (_result != null)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in p.themes)
                          Tag(puzzleThemes[t] ?? t, color: Palette.tactics),
                      ],
                    ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      if (_result == null)
                        OutlinedButton.icon(
                          onPressed: () {
                            final h = _solverKey.currentState?.revealHint();
                            final st = _solverKey.currentState;
                            if (h != null && st != null) {
                              setState(
                                () => _hintText =
                                    '提示：${uciToSan(st.run.position, h.uci)}（這題不計分為答對）',
                              );
                            }
                          },
                          icon: const Icon(Icons.lightbulb_outline, size: 18),
                          label: const Text('提示'),
                        ),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: _next,
                        icon: const Icon(Icons.skip_next, size: 18),
                        label: Text(_result == null ? '跳過' : '下一題'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------- Timed

class TimedPuzzlePage extends StatefulWidget {
  const TimedPuzzlePage({super.key, required this.mode});
  final TimedMode mode;

  @override
  State<TimedPuzzlePage> createState() => _TimedPuzzlePageState();
}

class _TimedPuzzlePageState extends State<TimedPuzzlePage> {
  TimedSession? _session;
  Puzzle? _puzzle;
  Timer? _ticker;
  DateTime? _lastTick;
  int _bonusFlash = 0;
  final _seen = <String>{};
  bool _saved = false;

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final s = TimedSession(widget.mode);
    setState(() {
      _session = s;
      _saved = false;
      _seen.clear();
    });
    await _load();
    _lastTick = DateTime.now();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final now = DateTime.now();
      s.tick(now.difference(_lastTick!));
      _lastTick = now;
      if (s.over) _finish();
      if (mounted) setState(() {});
    });
  }

  Future<void> _load() async {
    final s = _session!;
    final p = await context.read<AppState>().nextPuzzle(
      rating: s.targetRating(),
      exclude: _seen,
    );
    _seen.add(p.id);
    if (mounted) setState(() => _puzzle = p);
  }

  void _done(bool solved) {
    final s = _session!;
    final bonus = s.record(
      rating: _puzzle!.rating ?? s.targetRating(),
      solved: solved,
    );
    if (bonus > 0) setState(() => _bonusFlash = bonus);
    if (s.over) {
      _finish();
    } else {
      Future.delayed(Duration(milliseconds: solved ? 250 : 500), _load);
    }
  }

  void _finish() {
    _ticker?.cancel();
    final s = _session!;
    s.over = true;
    if (!_saved && s.results.isNotEmpty) {
      _saved = true;
      context.read<AppState>().recordTimedSession(s);
    }
    setState(() {});
  }

  String _clock(Duration d) {
    final m = d.inMinutes;
    final sec = d.inSeconds % 60;
    return '$m:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = _session;
    if (s == null) return _intro(context);
    if (s.over) return _summary(context, s);
    final p = _puzzle;
    return Scaffold(
      appBar: AppBar(title: Text(widget.mode.title)),
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : splitLayout(
              board: PuzzleSolver(puzzle: p, onDone: _done, failFast: true),
              side: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (widget.mode.duration != null)
                    StatBlock(
                      value: _clock(s.remaining),
                      caption: _bonusFlash > 0 ? '+$_bonusFlash 秒！' : '剩餘時間',
                      size: 64,
                      color: s.remaining.inSeconds < 20
                          ? Palette.loss
                          : Palette.ivory,
                    ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      StatBlock(
                        value: '${s.solved}',
                        caption: '已解',
                        color: Palette.win,
                      ),
                      const SizedBox(width: 32),
                      if (widget.mode.lives != null)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                for (var i = 0; i < widget.mode.lives!; i++)
                                  Icon(
                                    i < s.mistakes
                                        ? Icons.close
                                        : Icons.circle_outlined,
                                    color: i < s.mistakes
                                        ? Palette.loss
                                        : Palette.muted,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              '錯 3 題結束',
                              style: TextStyle(
                                color: Palette.muted,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        )
                      else
                        StatBlock(
                          value: '${s.combo}',
                          caption: '連擊',
                          color: Palette.tactics,
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Puzzle rating ${p.rating ?? '?'}',
                    style: const TextStyle(color: Palette.muted),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final r in s.results)
                        Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: (r.solved ? Palette.win : Palette.loss)
                                .withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Icon(
                            r.solved ? Icons.check : Icons.close,
                            size: 15,
                            color: r.solved ? Palette.win : Palette.loss,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  OutlinedButton(onPressed: _finish, child: const Text('結束挑戰')),
                ],
              ),
            ),
    );
  }

  Widget _intro(BuildContext context) {
    final best = context.watch<AppState>().bestScore(widget.mode);
    return Scaffold(
      appBar: AppBar(title: Text(widget.mode.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.bolt, size: 56, color: Palette.tactics),
              const SizedBox(height: 16),
              Text(
                widget.mode.title,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              Text(
                widget.mode.rules,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Palette.muted, height: 1.6),
              ),
              const SizedBox(height: 8),
              const Text(
                '從約 500 分的題目開始，答得越多題目越難；結束時會依你解開的題目估算表現分。',
                textAlign: TextAlign.center,
                style: TextStyle(color: Palette.muted, height: 1.6),
              ),
              if (best > 0) ...[
                const SizedBox(height: 16),
                Text(
                  '目前最佳：$best 題',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
              const SizedBox(height: 28),
              FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 48,
                    vertical: 18,
                  ),
                ),
                onPressed: _start,
                child: const Text('開始', style: TextStyle(fontSize: 18)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summary(BuildContext context, TimedSession s) {
    final best = context.watch<AppState>().bestScore(widget.mode);
    return Scaffold(
      appBar: AppBar(title: Text(widget.mode.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                s.solved >= best && s.solved > 0 ? '新紀錄！' : '挑戰結束',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  StatBlock(
                    value: '${s.solved}',
                    caption: '解開題數',
                    size: 56,
                    color: Palette.tactics,
                  ),
                  StatBlock(
                    value: '${s.performance}',
                    caption: '表現分（估算）',
                    size: 56,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  StatBlock(
                    value: '${s.highestSolved}',
                    caption: '解開的最難題',
                    size: 28,
                  ),
                  StatBlock(value: '${s.bestCombo}', caption: '最長連擊', size: 28),
                  StatBlock(
                    value: '${s.results.length}',
                    caption: '總題數',
                    size: 28,
                  ),
                ],
              ),
              const SizedBox(height: 32),
              FilledButton(onPressed: _start, child: const Text('再來一次')),
            ],
          ),
        ),
      ),
    );
  }
}
