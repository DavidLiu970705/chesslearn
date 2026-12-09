import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/puzzles/puzzles.dart';
import '../analysis/analysis_page.dart';
import '../analysis/engine_panel.dart';
import '../board/board_view.dart';

/// Tactics trainer: pick a theme, solve puzzles from Lichess (CC0) or the
/// small offline set.
class PuzzlesPage extends StatefulWidget {
  const PuzzlesPage({super.key, this.initialTheme = 'mix'});
  final String initialTheme;

  @override
  State<PuzzlesPage> createState() => _PuzzlesPageState();
}

class _PuzzlesPageState extends State<PuzzlesPage> {
  late String _theme = widget.initialTheme;
  PuzzleRun? _run;
  Move? _last;
  String _msg = '';
  bool _loading = false;
  int _offlineIndex = 0;
  int _streak = 0;

  @override
  void initState() {
    super.initState();
    _next();
  }

  Future<void> _next() async {
    setState(() {
      _loading = true;
      _msg = '';
    });
    final app = context.read<AppState>();
    Puzzle p;
    try {
      p = await app.puzzleClient.next(
        theme: _theme,
        token: app.settings.lichessToken,
      );
    } catch (_) {
      // Offline fallback.
      final pool = builtinPuzzles
          .where((b) => _theme == 'mix' || b.themes.contains(_theme))
          .toList();
      final list = pool.isEmpty ? builtinPuzzles : pool;
      p = list[_offlineIndex++ % list.length];
      _msg = '（離線題目）';
    }
    if (!mounted) return;
    setState(() {
      _run = PuzzleRun(p);
      _last = p.lastMoveUci == null ? null : Move.parse(p.lastMoveUci!);
      _loading = false;
      _msg = '${p.position.turn == Side.white ? '白' : '黑'}方走，找出最佳著法 $_msg';
    });
  }

  void _onMove(Move m) {
    final run = _run;
    if (run == null || run.solved) return;
    final ok = run.userMove(m);
    setState(() {
      if (!ok) {
        _msg = '不對喔，再試一次';
        _streak = 0;
        return;
      }
      _last = m;
      _msg = run.solved ? (run.failed ? '解開了（有錯過一次）' : '完美！') : '對了，繼續';
      if (run.solved) {
        context.read<AppState>().solvedPuzzles[run.puzzle.id] = !run.failed;
        if (!run.failed) _streak++;
      }
    });
    if (ok && !run.solved) {
      Timer(const Duration(milliseconds: 400), () {
        if (!mounted) return;
        final reply = run.opponentReply();
        setState(() {
          if (reply != null) _last = reply;
          if (run.solved) {
            _msg = run.failed ? '解開了（有錯過一次）' : '完美！';
            if (!run.failed) _streak++;
          }
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    return Scaffold(
      appBar: AppBar(
        title: const Text('戰術題'),
        actions: [Center(child: Text('連對 $_streak  '))],
      ),
      body: run == null
          ? const Center(child: CircularProgressIndicator())
          : splitLayout(
              board: BoardView(
                position: run.position,
                lastMove: _last,
                orientation: run.puzzle.position.turn,
                onlySide: run.puzzle.position.turn,
                interactive: !run.solved && !_loading && run.step.isEven,
                onMove: _onMove,
              ),
              side: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _theme,
                    decoration: const InputDecoration(
                      labelText: '主題',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      for (final e in puzzleThemes.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      _theme = v;
                      _next();
                    },
                  ),
                  const SizedBox(height: 12),
                  Text(_msg, style: const TextStyle(fontSize: 16)),
                  const SizedBox(height: 4),
                  Text(
                    '難度 ${run.puzzle.rating ?? '?'} · '
                    '${run.puzzle.themes.map((t) => puzzleThemes[t] ?? t).join('、')}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!run.solved)
                        OutlinedButton.icon(
                          onPressed: () {
                            final h = run.hint();
                            if (h == null) return;
                            run.failed = true;
                            setState(
                              () =>
                                  _msg = '提示：${uciToSan(run.position, h.uci)}',
                            );
                          },
                          icon: const Icon(Icons.lightbulb_outline),
                          label: const Text('提示'),
                        ),
                      FilledButton.icon(
                        onPressed: _loading ? null : _next,
                        icon: const Icon(Icons.skip_next),
                        label: Text(run.solved ? '下一題' : '跳過'),
                      ),
                      if (run.solved)
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => _FenAnalysis(fen: run.puzzle.fen),
                            ),
                          ),
                          child: const Text('用引擎研究'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    '題目來源：Lichess 題庫（CC0）',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
    );
  }
}

/// Engine view of a single FEN (puzzles don't start from the initial position).
class _FenAnalysis extends StatelessWidget {
  const _FenAnalysis({required this.fen});
  final String fen;

  @override
  Widget build(BuildContext context) {
    final pos = Chess.fromSetup(Setup.parseFen(fen));
    return Scaffold(
      appBar: AppBar(title: const Text('研究局面')),
      body: splitLayout(
        board: BoardView(
          position: pos,
          interactive: false,
          orientation: pos.turn,
        ),
        side: ListView(children: [EnginePanel(position: pos)]),
      ),
    );
  }
}
