import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'core/lessons/lessons.dart';
import 'features/analysis/analysis_page.dart';
import 'features/games/games_page.dart';
import 'features/home/home_page.dart';
import 'features/lessons/section_page.dart';
import 'features/openings/openings_page.dart';
import 'features/puzzles/puzzles_page.dart';
import 'features/settings/settings_page.dart';
import 'features/stats/stats_page.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  state.load();
  runApp(
    ChangeNotifierProvider.value(value: state, child: const ChessLearnApp()),
  );
}

class ChessLearnApp extends StatelessWidget {
  const ChessLearnApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'chesslearn',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const HomeShell(),
    );
  }
}

class _Dest {
  const _Dest(this.section, this.label, this.icon, this.color);
  final AppSection section;
  final String label;
  final IconData icon;
  final Color? color;
}

const _dests = [
  _Dest(AppSection.home, '首頁', Icons.home_outlined, null),
  _Dest(
    AppSection.openings,
    '開局',
    Icons.account_tree_outlined,
    Palette.opening,
  ),
  _Dest(
    AppSection.middlegame,
    '中局',
    Icons.grid_view_rounded,
    Palette.middlegame,
  ),
  _Dest(AppSection.endgame, '殘局', Icons.flag_outlined, Palette.endgame),
  _Dest(AppSection.tactics, '戰術', Icons.bolt_outlined, Palette.tactics),
  _Dest(AppSection.games, '對局', Icons.history, null),
  _Dest(AppSection.stats, '數據', Icons.insights_outlined, null),
  _Dest(AppSection.analysis, '分析', Icons.memory_outlined, null),
  _Dest(AppSection.settings, '設定', Icons.settings_outlined, null),
];

/// Phones show the four learning sections plus Home in the bottom bar; the
/// rest open from Home.
const _phoneCount = 5;

/// Navigation rail on desktop / tablets, bottom bar on phones.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  Widget _page(AppSection s) => switch (s) {
    AppSection.home => HomePage(onOpen: _open),
    AppSection.openings => const OpeningsPage(),
    AppSection.middlegame => const SectionPage(
      section: LessonSection.middlegame,
    ),
    AppSection.endgame => const SectionPage(section: LessonSection.endgame),
    AppSection.tactics => const PuzzlesPage(embedded: true),
    AppSection.games => const GamesPage(),
    AppSection.stats => const StatsPage(embedded: true),
    AppSection.analysis => const AnalysisPage(embedded: true),
    AppSection.settings => const SettingsPage(),
  };

  bool get _wide => MediaQuery.sizeOf(context).width > 720;

  void _open(AppSection s) {
    final i = _dests.indexWhere((d) => d.section == s);
    if (_wide || i < _phoneCount) {
      setState(() => _index = i);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => switch (s) {
            AppSection.stats => const StatsPage(),
            AppSection.analysis => const AnalysisPage(),
            _ => _page(s),
          },
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = _wide;
    final shown = wide ? _dests : _dests.take(_phoneCount).toList();
    if (_index >= shown.length) _index = 0;
    final body = IndexedStack(
      index: _index,
      children: [for (final d in shown) _page(d.section)],
    );
    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: (i) => setState(() => _index = i),
              leading: const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 12),
                child: Icon(Icons.extension, color: Palette.brass, size: 28),
              ),
              destinations: [
                for (final d in shown)
                  NavigationRailDestination(
                    icon: Icon(d.icon, color: d.color),
                    selectedIcon: Icon(d.icon, color: d.color ?? Palette.brass),
                    label: Text(d.label),
                    padding: d.section == AppSection.games
                        ? const EdgeInsets.only(top: 18)
                        : EdgeInsets.zero,
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final d in shown)
            NavigationDestination(
              icon: Icon(d.icon, color: d.color),
              label: d.label,
            ),
        ],
      ),
    );
  }
}
