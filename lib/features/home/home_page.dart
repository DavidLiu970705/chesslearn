import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/analysis/game_analysis.dart';
import '../../core/chess_utils.dart';
import '../../core/chesscom/chesscom_client.dart';
import '../../core/lessons/lessons.dart';
import '../../core/openings/repertoire.dart';
import '../../core/stats/player_stats.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../games/game_review_page.dart';
import '../openings/drill_page.dart';

/// Where the app's sections live in the shell, so Home can link to them.
enum AppSection {
  home,
  openings,
  middlegame,
  endgame,
  tactics,
  games,
  stats,
  analysis,
  settings,
}

/// Start screen: one thing to do next on a big board, the four learning
/// sections, and a glance at recent form.
class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.onOpen});
  final void Function(AppSection s) onOpen;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final stats = PlayerStats.compute(app.games);
    final now = DateTime.now();
    final due = [
      for (final l in app.repertoire)
        if (l.isDue(now)) l,
    ];
    final turning = _turningPoint(app.games);

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth > 900;
          final hero = _Hero(due: due, turning: turning, onOpen: onOpen);
          final sections = _SectionGrid(
            app: app,
            due: due.length,
            onOpen: onOpen,
            columns: c.maxWidth > 560 ? 2 : 1,
          );
          return ListView(
            padding: EdgeInsets.fromLTRB(
              wide ? 28 : 16,
              24,
              wide ? 28 : 16,
              32,
            ),
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: hero),
                    const SizedBox(width: 18),
                    Expanded(flex: 4, child: sections),
                  ],
                )
              else ...[
                hero,
                const SizedBox(height: 16),
                sections,
              ],
              const SizedBox(height: 18),
              _FormStrip(
                stats: stats,
                puzzleRating: app.puzzleRating,
                onOpen: onOpen,
              ),
            ],
          );
        },
      ),
    );
  }

  /// The user's costliest serious error in the most recent analysed game
  /// that has one.
  static ({ImportedGame game, AnalyzedMove move})? _turningPoint(
    List<ImportedGame> games,
  ) {
    final sorted = [
      for (final g in games)
        if (g.analysis != null) g,
    ]..sort((a, b) => b.endTime.compareTo(a.endTime));
    for (final g in sorted.take(5)) {
      AnalyzedMove? worst;
      var worstLoss = 0.0;
      final sign = g.userColor == Side.white ? 1.0 : -1.0;
      for (final m in g.analysis!.side(g.userColor).moves) {
        if (!m.classification.isSerious) continue;
        final loss = (m.evalBefore.centipawns - m.evalAfter.centipawns) * sign;
        if (worst == null || loss > worstLoss) {
          worst = m;
          worstLoss = loss;
        }
      }
      if (worst != null) return (game: g, move: worst);
    }
    return null;
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.due, required this.turning, required this.onOpen});
  final List<RepertoireLine> due;
  final ({ImportedGame game, AnalyzedMove move})? turning;
  final void Function(AppSection) onOpen;

  @override
  Widget build(BuildContext context) {
    final String fen;
    final Side orientation;
    final String title;
    final String body;
    final String action;
    final VoidCallback onTap;
    Move? last;

    if (due.isNotEmpty) {
      final l = due.first;
      final moves = replaySan(l.sans);
      fen = moves.isEmpty ? Chess.initial.fen : moves.last.after.fen;
      last = moves.isEmpty ? null : Move.parse(moves.last.uci);
      orientation = l.side;
      title = '今天有 ${due.length} 條開局要複習';
      body = '${l.name}\n${formatLine(l.sans)}';
      action = '開始複習';
      onTap = () =>
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => DrillPage(lines: due)));
    } else if (turning != null) {
      final t = turning!;
      fen = t.move.fenBefore;
      orientation = t.game.userColor;
      title = '上一盤的轉折點';
      final n = (t.move.ply + 1) ~/ 2;
      body =
          '對 ${t.game.opponent}，第 $n 步你走了 ${t.move.san}'
          '${t.move.bestSan == null ? '' : '，更好的是 ${t.move.bestSan}'}。'
          '\n輪到你：這個局面你會怎麼下？';
      action = '打開這盤分析';
      onTap = () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => GameReviewPage(game: t.game)));
    } else {
      fen = Chess.initial.fen;
      orientation = Side.white;
      title = '從一個開局開始';
      body = '挑一門開局課程，加進你的開局庫，之後每天複習幾條。也可以到設定填 chess.com 帳號，匯入對局讓引擎幫你找弱點。';
      action = '瀏覽開局課程';
      onTap = () => onOpen(AppSection.openings);
    }

    return Container(
      decoration: BoxDecoration(
        color: Palette.slate,
        borderRadius: BorderRadius.circular(18),
      ),
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(
        builder: (context, c) {
          final boardSize = (c.maxWidth * 0.5).clamp(180.0, 360.0);
          final text = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                body,
                style: const TextStyle(color: Palette.muted, height: 1.6),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onTap,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(action),
              ),
            ],
          );
          final board = MiniBoard(
            fen: fen,
            size: boardSize,
            orientation: orientation,
            lastMove: last,
          );
          if (c.maxWidth < 520) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: board),
                const SizedBox(height: 16),
                text,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              board,
              const SizedBox(width: 22),
              Expanded(child: text),
            ],
          );
        },
      ),
    );
  }
}

class _SectionGrid extends StatelessWidget {
  const _SectionGrid({
    required this.app,
    required this.due,
    required this.onOpen,
    required this.columns,
  });
  final AppState app;
  final int due;
  final void Function(AppSection) onOpen;
  final int columns;

  int _done(LessonSection s) => lessons
      .where((l) => l.section == s && (app.lessonProgress[l.id] ?? 0) > 0)
      .length;
  int _total(LessonSection s) => lessons.where((l) => l.section == s).length;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      _SectionTile(
        name: '開局',
        color: Palette.opening,
        icon: Icons.account_tree_outlined,
        value: '${app.repertoire.length}',
        caption: due > 0 ? '條開局，$due 條待複習' : '條開局在你的庫裡',
        onTap: () => onOpen(AppSection.openings),
      ),
      _SectionTile(
        name: '中局',
        color: Palette.middlegame,
        icon: Icons.grid_view_rounded,
        value:
            '${_done(LessonSection.middlegame)}/${_total(LessonSection.middlegame)}',
        caption: '兵型與計畫課程',
        onTap: () => onOpen(AppSection.middlegame),
      ),
      _SectionTile(
        name: '殘局',
        color: Palette.endgame,
        icon: Icons.flag_outlined,
        value:
            '${_done(LessonSection.endgame)}/${_total(LessonSection.endgame)}',
        caption: '基本殘局課程',
        onTap: () => onOpen(AppSection.endgame),
      ),
      _SectionTile(
        name: '戰術',
        color: Palette.tactics,
        icon: Icons.bolt_outlined,
        value: '${app.puzzleRating}',
        caption: '謎題等級分',
        onTap: () => onOpen(AppSection.tactics),
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final w = (c.maxWidth - (columns - 1) * 12) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final t in tiles) SizedBox(width: w, child: t)],
        );
      },
    );
  }
}

class _SectionTile extends StatelessWidget {
  const _SectionTile({
    required this.name,
    required this.color,
    required this.icon,
    required this.value,
    required this.caption,
    required this.onTap,
  });
  final String name;
  final Color color;
  final IconData icon;
  final String value;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Palette.slate,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: color, width: 3)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    name,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              StatBlock(value: value, caption: caption, size: 34),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormStrip extends StatelessWidget {
  const _FormStrip({
    required this.stats,
    required this.puzzleRating,
    required this.onOpen,
  });
  final PlayerStats stats;
  final int puzzleRating;
  final void Function(AppSection) onOpen;

  @override
  Widget build(BuildContext context) {
    final all = stats.all;
    return Panel(
      title: '最近狀態',
      trailing: Wrap(
        spacing: 6,
        children: [
          TextButton(
            onPressed: () => onOpen(AppSection.games),
            child: const Text('對局'),
          ),
          TextButton(
            onPressed: () => onOpen(AppSection.stats),
            child: const Text('數據'),
          ),
          TextButton(
            onPressed: () => onOpen(AppSection.settings),
            child: const Text('設定'),
          ),
        ],
      ),
      child: all.games == 0
          ? const EmptyHint(text: '還沒有匯入對局。到「對局」輸入 chess.com 帳號就能開始。')
          : Wrap(
              spacing: 40,
              runSpacing: 16,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatBlock(value: '${all.games}', caption: '盤對局'),
                StatBlock(
                  value: stats.avgAccuracy?.toStringAsFixed(1) ?? '—',
                  caption: '平均準確度',
                ),
                StatBlock(
                  value: stats.avgEstimatedRating?.toString() ?? '—',
                  caption: '對局表現分',
                ),
                SizedBox(
                  width: 260,
                  child: WdlBar(
                    w: all.wins,
                    d: all.draws,
                    l: all.losses,
                    height: 18,
                  ),
                ),
              ],
            ),
    );
  }
}
