import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/analysis/accuracy.dart';
import '../../core/chess_utils.dart';
import '../../core/lessons/lessons.dart';
import '../../core/puzzles/puzzles.dart';
import '../../core/stats/player_stats.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../puzzles/puzzles_page.dart';
import 'lesson_page.dart';

/// Hub for one learning section (middlegame or endgame): lessons, related
/// puzzle themes, and how the user plays this phase in real games.
class SectionPage extends StatelessWidget {
  const SectionPage({super.key, required this.section});
  final LessonSection section;

  String get _title => section == LessonSection.middlegame ? '中局' : '殘局';
  String get _lede => section == LessonSection.middlegame
      ? '兵型決定計畫。先認得局面，再決定要攻擊、封鎖還是換子。'
      : '殘局有固定答案。把基本局面背熟，就能把優勢變成勝利。';
  GamePhase get _phase => section == LessonSection.middlegame
      ? GamePhase.middlegame
      : GamePhase.endgame;
  List<String> get _themes => section == LessonSection.middlegame
      ? const [
          'kingsideAttack',
          'sacrifice',
          'quietMove',
          'defensiveMove',
          'deflection',
          'attraction',
        ]
      : const [
          'endgame',
          'pawnEndgame',
          'rookEndgame',
          'zugzwang',
          'promotion',
          'advancedPawn',
        ];

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final color = sectionColor(section);
    final items = [
      for (final l in lessons)
        if (l.section == section) l,
    ];
    final done = items.where((l) => (app.lessonProgress[l.id] ?? 0) > 0).length;
    final stats = PlayerStats.compute(app.games);

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _title,
                style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  color: color,
                  height: 1,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    _lede,
                    style: const TextStyle(color: Palette.muted),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _PhaseStrip(
            stats: stats,
            phase: _phase,
            color: color,
            done: done,
            total: items.length,
          ),
          const SizedBox(height: 24),
          Text('課程', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth > 1100
                  ? 3
                  : c.maxWidth > 680
                  ? 2
                  : 1;
              final w = (c.maxWidth - (cols - 1) * 14) / cols;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (final l in items)
                    SizedBox(
                      width: w,
                      child: _LessonCard(
                        lesson: l,
                        progress: app.lessonProgress[l.id] ?? 0,
                        color: color,
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 28),
          Text('相關謎題', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in _themes)
                ActionChip(
                  avatar: Icon(
                    Icons.extension_outlined,
                    size: 16,
                    color: color,
                  ),
                  label: Text(puzzleThemes[t] ?? t),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RatedPuzzlePage(theme: t),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PhaseStrip extends StatelessWidget {
  const _PhaseStrip({
    required this.stats,
    required this.phase,
    required this.color,
    required this.done,
    required this.total,
  });
  final PlayerStats stats;
  final GamePhase phase;
  final Color color;
  final int done, total;

  @override
  Widget build(BuildContext context) {
    final acc = stats.phaseAvg[phase];
    final blunders = stats.errorsIn(phase, MoveClass.blunder);
    final mistakes = stats.errorsIn(phase, MoveClass.mistake);
    final per = stats.analysedGames == 0
        ? null
        : (blunders + mistakes) / stats.analysedGames;
    final weakest = stats.weakestPhase == phase;
    return Panel(
      child: Wrap(
        spacing: 40,
        runSpacing: 16,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          StatBlock(value: '$done/$total', caption: '已完成課程', color: color),
          StatBlock(
            value: acc == null ? '—' : acc.toStringAsFixed(1),
            caption: '實戰${phase.label}準確度',
          ),
          StatBlock(
            value: per == null ? '—' : per.toStringAsFixed(1),
            caption: '每盤${phase.label}失誤+漏著',
            color: per != null && per > 1 ? Palette.loss : null,
          ),
          if (weakest)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Tag('目前最弱的階段', color: Palette.loss),
            )
          else if (stats.analysedGames == 0)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text(
                '匯入並分析對局後，這裡會顯示你的實戰表現。',
                style: TextStyle(color: Palette.muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _LessonCard extends StatelessWidget {
  const _LessonCard({
    required this.lesson,
    required this.progress,
    required this.color,
  });
  final Lesson lesson;
  final int progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final first = lesson.steps.first;
    return Material(
      color: Palette.slate,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => LessonPage(lesson: lesson))),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MiniBoard(
                fen: first.position.fen,
                size: 112,
                lastMove: first.lastMove,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lesson.title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      lesson.summary,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Palette.muted, height: 1.4),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Tag(lesson.level, color: color),
                        Tag('${lesson.steps.length} 步'),
                        if (lesson.practice != null) const Tag('含實戰練習'),
                        if (progress == 1) const Tag('已讀', color: Palette.win),
                        if (progress >= 2)
                          const Tag('練習過關', color: Palette.win),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
