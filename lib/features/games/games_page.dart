import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chesscom/chesscom_client.dart';
import 'game_review_page.dart';

/// Import games from chess.com and run engine analysis on them.
class GamesPage extends StatefulWidget {
  const GamesPage({super.key});

  @override
  State<GamesPage> createState() => _GamesPageState();
}

class _GamesPageState extends State<GamesPage> {
  final _user = TextEditingController();
  bool _loading = false;
  int _count = 30;

  @override
  void initState() {
    super.initState();
    _user.text = context.read<AppState>().settings.chessComUser;
  }

  Future<void> _import() async {
    final name = _user.text.trim();
    if (name.isEmpty) return;
    setState(() => _loading = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final n = await context.read<AppState>().importChessCom(
        name,
        max: _count,
      );
      messenger.showSnackBar(SnackBar(content: Text('匯入 $n 盤新對局')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('匯入失敗：$e')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final unanalysed = app.games
        .where((g) => g.analysis == null || g.analysis!.isStale)
        .length;
    return Scaffold(
      appBar: AppBar(title: const Text('我的對局')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _user,
                    decoration: const InputDecoration(
                      labelText: 'chess.com 帳號名稱',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _import(),
                  ),
                ),
                const SizedBox(width: 8),
                DropdownButton<int>(
                  value: _count,
                  items: const [
                    DropdownMenuItem(value: 10, child: Text('10 盤')),
                    DropdownMenuItem(value: 30, child: Text('30 盤')),
                    DropdownMenuItem(value: 100, child: Text('100 盤')),
                  ],
                  onChanged: (v) => setState(() => _count = v ?? 30),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _loading ? null : _import,
                  icon: _loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download),
                  label: const Text('匯入'),
                ),
              ],
            ),
          ),
          if (app.games.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Text('共 ${app.games.length} 盤，未分析 $unanalysed 盤'),
                  const Spacer(),
                  if (app.analysingGameId != null || app.analysingAll) ...[
                    SizedBox(
                      width: 120,
                      child: LinearProgressIndicator(
                        value: app.analysisProgress,
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: app.cancelAnalysis,
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text('停止分析'),
                    ),
                  ] else if (unanalysed > 0)
                    TextButton.icon(
                      onPressed: () => app.analyseAll(),
                      icon: const Icon(Icons.analytics_outlined),
                      label: const Text('全部分析'),
                    ),
                ],
              ),
            ),
          Expanded(
            child: app.games.isEmpty
                ? const Center(child: Text('輸入 chess.com 帳號，匯入你最近的對局'))
                : ListView.builder(
                    itemCount: app.games.length,
                    itemBuilder: (context, i) => _GameTile(game: app.games[i]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _GameTile extends StatelessWidget {
  const _GameTile({required this.game});
  final ImportedGame game;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final g = game;
    final (color, label) = switch (g.result) {
      GameResult.win => (Colors.green, '勝'),
      GameResult.draw => (Colors.grey, '和'),
      GameResult.loss => (Colors.red, '負'),
    };
    final acc = g.analysis?.side(g.userColor).accuracy;
    final analysing = app.analysingGameId == g.id;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color,
        foregroundColor: Colors.white,
        child: Text(label),
      ),
      title: Text(
        'vs ${g.opponent} (${g.opponentElo ?? '?'})  ·  執${g.userColor.name == 'white' ? '白' : '黑'}',
      ),
      subtitle: Text(
        '${app.openingFamilyOf(g)} · ${g.timeClass} · ${g.endTime.toLocal().toString().substring(0, 16)}',
      ),
      trailing: analysing
          ? SizedBox(
              width: 48,
              child: LinearProgressIndicator(value: app.analysisProgress),
            )
          : acc != null
          ? Text('準確率\n${acc.toStringAsFixed(1)}', textAlign: TextAlign.center)
          : const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => GameReviewPage(game: g))),
    );
  }
}
