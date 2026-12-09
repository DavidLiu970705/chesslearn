import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/openings/courses.dart';
import '../../core/openings/opening_tree.dart';
import '../../core/openings/repertoire.dart';
import '../../ui/branch_tree.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'drill_page.dart';
import 'opening_tree_screen.dart';

/// Openings section: courses, the full explorer tree, your repertoire and
/// your own results.
class OpeningsPage extends StatelessWidget {
  const OpeningsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('開局'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: Palette.opening,
            tabs: [
              Tab(text: '課程'),
              Tab(text: '開局樹'),
              Tab(text: '我的開局庫'),
              Tab(text: '我的實戰'),
            ],
          ),
        ),
        body: const TabBarView(
          physics:
              NeverScrollableScrollPhysics(), // the tree needs drag gestures
          children: [
            _CoursesTab(),
            _ExplorerTab(),
            _RepertoireTab(),
            _PersonalTab(),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Courses

class _CoursesTab extends StatefulWidget {
  const _CoursesTab();
  @override
  State<_CoursesTab> createState() => _CoursesTabState();
}

class _CoursesTabState extends State<_CoursesTab> {
  CourseGroup? _group;
  CourseLevel? _level;
  final _styles = <CourseStyle>{};

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final list = [
      for (final c in courses)
        if ((_group == null || c.group == _group) &&
            (_level == null || c.level == _level) &&
            _styles.every(c.styles.contains))
          c,
    ];
    Widget chips<T>(
      List<T> values,
      String Function(T) label,
      bool Function(T) sel,
      void Function(T) tap,
    ) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final v in values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text(label(v)),
                selected: sel(v),
                onSelected: (_) => tap(v),
              ),
            ),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        chips<CourseGroup>(
          CourseGroup.values,
          (g) => g.label,
          (g) => _group == g,
          (g) => setState(() => _group = _group == g ? null : g),
        ),
        const SizedBox(height: 8),
        chips<CourseLevel>(
          CourseLevel.values,
          (l) => '${l.label}  ${l.eloRange}',
          (l) => _level == l,
          (l) => setState(() => _level = _level == l ? null : l),
        ),
        const SizedBox(height: 8),
        chips<CourseStyle>(
          CourseStyle.values,
          (s) => s.label,
          _styles.contains,
          (s) => setState(
            () => _styles.contains(s) ? _styles.remove(s) : _styles.add(s),
          ),
        ),
        const SizedBox(height: 20),
        if (list.isEmpty) const EmptyHint(text: '沒有符合條件的課程，試著取消一些篩選'),
        for (final g in CourseGroup.values)
          if (list.any((c) => c.group == g)) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12, top: 8),
              child: Text(
                g.label,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                for (final c in list.where((c) => c.group == g))
                  _CourseCard(course: c, progress: app.courseProgress(c)),
              ],
            ),
            const SizedBox(height: 16),
          ],
      ],
    );
  }
}

class _CourseCard extends StatelessWidget {
  const _CourseCard({required this.course, required this.progress});
  final OpeningCourse course;
  final ({int learned, int total}) progress;

  @override
  Widget build(BuildContext context) {
    final moves = replaySan(course.root);
    final pos = moves.isEmpty ? Chess.initial : moves.last.after;
    final color = familyColor(course.name.split(':').first);
    return SizedBox(
      width: 300,
      child: Material(
        color: Palette.slate,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => CoursePage(course: course)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MiniBoard(
                      fen: pos.fen,
                      size: 96,
                      orientation: course.side,
                      lastMove: moves.isEmpty
                          ? null
                          : Move.parse(moves.last.uci),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            course.name,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(color: color),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            formatLine(course.root),
                            style: const TextStyle(
                              color: Palette.muted,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: [
                              Tag(course.level.label, color: Palette.ivory),
                              for (final s in course.styles)
                                Tag(s.label, color: color),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  course.summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(height: 1.4),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: progress.total == 0
                              ? 0
                              : progress.learned / progress.total,
                          minHeight: 6,
                          backgroundColor: Palette.raised,
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${progress.learned}/${progress.total}',
                      style: const TextStyle(
                        color: Palette.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One course: its variation tree, with a button to add every line to the
/// repertoire and start spaced-repetition drills.
class CoursePage extends StatelessWidget {
  const CoursePage({super.key, required this.course});
  final OpeningCourse course;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final eco = app.eco;
    final lines = eco == null ? const [] : course.lines(eco);
    final tree = buildTree([
      for (final e in lines)
        (
          sans: e.sans.take(course.maxPlies).toList(),
          result: null,
          label: e.name,
        ),
    ], maxDepth: course.maxPlies);
    final mine = app.repertoire
        .where((l) => l.tags.contains(course.name))
        .toList();
    final due = mine.where((l) => l.isDue(DateTime.now())).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(course.name),
        actions: [
          if (mine.isEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                onPressed: eco == null
                    ? null
                    : () async {
                        final n = await app.enrolCourse(course);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('已加入 $n 條變化，可以開始練習了')),
                          );
                        }
                      },
                icon: const Icon(Icons.school_outlined, size: 18),
                label: const Text('開始學這門課'),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DrillPage(lines: due.isEmpty ? mine : due),
                  ),
                ),
                icon: const Icon(Icons.play_arrow, size: 18),
                label: Text(due.isEmpty ? '自由練習' : '複習 ${due.length} 條'),
              ),
            ),
        ],
      ),
      body: eco == null
          ? const Center(child: CircularProgressIndicator())
          : OpeningTreeScreen(
              root: tree,
              initialPath: course.root,
              orientation: course.side,
              expandDepth: 1,
              courseTag: course.name,
              sidebarTop: (_) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  course.summary,
                  style: const TextStyle(color: Palette.muted, height: 1.5),
                ),
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------- Explorer

class _ExplorerTab extends StatelessWidget {
  const _ExplorerTab();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final tree = app.ecoTree;
    if (tree == null) return const Center(child: CircularProgressIndicator());
    return OpeningTreeScreen(
      root: tree,
      expandDepth: 2,
      sidebarTop: (jump) => _OpeningChips(onJump: jump),
    );
  }
}

/// Quick jumps to well-known openings, grouped by first move.
class _OpeningChips extends StatelessWidget {
  const _OpeningChips({required this.onJump});
  final void Function(List<String>) onJump;

  @override
  Widget build(BuildContext context) {
    Widget group(String title, CourseGroup g, {bool white = false}) {
      final list = courses.where(
        (c) => white ? c.group == CourseGroup.white : c.group == g,
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(color: Palette.muted, fontSize: 12),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in list)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: CircleAvatar(
                      backgroundColor: familyColor(c.name.split(':').first),
                      radius: 5,
                    ),
                    label: Text(
                      c.name.replaceFirst('Sicilian Defense: ', 'Sicilian '),
                    ),
                    onPressed: () => onJump(c.root),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        group('White', CourseGroup.white, white: true),
        group('vs 1.e4', CourseGroup.blackVsE4),
        group('vs 1.d4', CourseGroup.blackVsD4),
        const Divider(),
        const SizedBox(height: 12),
      ],
    );
  }
}

// ---------------------------------------------------------------- Repertoire

class _RepertoireTab extends StatefulWidget {
  const _RepertoireTab();
  @override
  State<_RepertoireTab> createState() => _RepertoireTabState();
}

class _RepertoireTabState extends State<_RepertoireTab> {
  String? _tag;
  Side _side = Side.white;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final now = DateTime.now();
    final lines = [
      for (final l in app.repertoire)
        if (l.side == _side && (_tag == null || l.tags.contains(_tag))) l,
    ];
    final due = lines.where((l) => l.isDue(now)).toList();

    if (app.repertoire.isEmpty) {
      return const EmptyHint(
        icon: Icons.bookmark_border,
        text:
            '還沒有自己的開局庫。\n到「課程」按「開始學這門課」，或在開局樹上把變化加進來；\n自創的開局和棄兵也可以在開局樹上直接走出來存。',
      );
    }

    final tree = buildTree([
      for (final l in lines) (sans: l.sans, result: null, label: l.name),
    ]);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<Side>(
                segments: const [
                  ButtonSegment(value: Side.white, label: Text('White')),
                  ButtonSegment(value: Side.black, label: Text('Black')),
                ],
                selected: {_side},
                onSelectionChanged: (s) => setState(() => _side = s.first),
              ),
              DropdownButton<String?>(
                value: _tag,
                hint: const Text('全部課程'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('全部課程')),
                  for (final t in app.allTags)
                    DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: (v) => setState(() => _tag = v),
              ),
              FilledButton.icon(
                onPressed: due.isEmpty
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DrillPage(lines: due),
                        ),
                      ),
                icon: const Icon(Icons.school, size: 18),
                label: Text('複習到期 ${due.length} 條'),
              ),
              OutlinedButton(
                onPressed: lines.isEmpty
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DrillPage(lines: lines),
                        ),
                      ),
                child: Text('全部練習（${lines.length}）'),
              ),
            ],
          ),
        ),
        Expanded(
          child: lines.isEmpty
              ? const EmptyHint(text: '這一方還沒有變化')
              : OpeningTreeScreen(
                  key: ValueKey('$_side|$_tag|${lines.length}'),
                  root: tree,
                  orientation: _side,
                  expandDepth: 8,
                  badgeOf: (n) {
                    final ls = lines.where(
                      (l) =>
                          l.sans.length == n.depth && n.labels.contains(l.name),
                    );
                    if (ls.isEmpty) return null;
                    final l = ls.first;
                    return l.reps == 0 ? 'new' : '${l.intervalDays.round()}d';
                  },
                ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Personal

class _PersonalTab extends StatefulWidget {
  const _PersonalTab();
  @override
  State<_PersonalTab> createState() => _PersonalTabState();
}

class _PersonalTabState extends State<_PersonalTab> {
  bool _white = true;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.games.isEmpty) {
      return const EmptyHint(
        icon: Icons.history,
        text: '先到「對局」匯入 chess.com 對局，\n這裡會長出你自己的開局樹，每個分支顯示盤數和勝率',
      );
    }
    final tree = app.personalTree(asWhite: _white);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('As White')),
                  ButtonSegment(value: false, label: Text('As Black')),
                ],
                selected: {_white},
                onSelectionChanged: (s) => setState(() => _white = s.first),
              ),
              const SizedBox(width: 16),
              Text(
                '${tree.games} 盤 · 得分率 ${(tree.score * 100).toStringAsFixed(0)}%',
                style: const TextStyle(color: Palette.muted),
              ),
              const Spacer(),
              const Text(
                '節點顏色：綠＝得分高，紅＝得分低',
                style: TextStyle(color: Palette.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        Expanded(
          child: OpeningTreeScreen(
            key: ValueKey(_white),
            root: tree,
            orientation: _white ? Side.white : Side.black,
            expandDepth: 3,
            colorOf: (n) => n.games == 0
                ? Palette.muted
                : Color.lerp(Palette.loss, Palette.win, n.score)!,
            badgeOf: (n) => n.parent == null ? null : '${n.games}',
          ),
        ),
      ],
    );
  }
}

extension on RepertoireLine {
  // ignore: unused_element
  bool get learned => reps > 0;
}
