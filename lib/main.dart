import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'features/analysis/analysis_page.dart';
import 'features/games/games_page.dart';
import 'features/openings/openings_page.dart';
import 'features/puzzles/puzzles_page.dart';
import 'features/settings/settings_page.dart';
import 'features/stats/stats_page.dart';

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
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF3B6EA5),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF3B6EA5),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const HomeShell(),
    );
  }
}

class _Dest {
  const _Dest(this.label, this.icon, this.page);
  final String label;
  final IconData icon;
  final Widget page;
}

const _destinations = [
  _Dest('開局', Icons.menu_book, OpeningsPage()),
  _Dest('對局', Icons.history, GamesPage()),
  _Dest('戰術', Icons.extension, PuzzlesPage()),
  _Dest('數據', Icons.insights, StatsPage()),
  _Dest('分析', Icons.memory, AnalysisPage()),
  _Dest('設定', Icons.settings, SettingsPage()),
];

/// Navigation rail on desktop / tablets, bottom bar on phones.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 720;
    final body = IndexedStack(
      index: _index,
      children: [for (final d in _destinations) d.page],
    );
    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: (i) => setState(() => _index = i),
              destinations: [
                for (final d in _destinations)
                  NavigationRailDestination(
                    icon: Icon(d.icon),
                    label: Text(d.label),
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
          for (final d in _destinations)
            NavigationDestination(icon: Icon(d.icon), label: d.label),
        ],
      ),
    );
  }
}
