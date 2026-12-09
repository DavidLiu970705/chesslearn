import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../board/board_view.dart';
import 'engine_panel.dart';

/// Free analysis board: play any moves, see Stockfish's top lines live.
class AnalysisPage extends StatefulWidget {
  const AnalysisPage({super.key, this.initialSans = const []});

  final List<String> initialSans;

  @override
  State<AnalysisPage> createState() => _AnalysisPageState();
}

class _AnalysisPageState extends State<AnalysisPage> {
  final _sans = <String>[];
  List<ReplayedMove> _moves = [];
  int _cursor = 0; // number of moves shown
  Side _orientation = Side.white;

  @override
  void initState() {
    super.initState();
    _sans.addAll(widget.initialSans);
    _rebuild();
    _cursor = _moves.length;
  }

  void _rebuild() => _moves = replaySan(_sans);

  Position get _position =>
      _cursor == 0 ? Chess.initial : _moves[_cursor - 1].after;

  void _onMove(Move m) {
    final (_, san) = _position.makeSan(m);
    setState(() {
      _sans
        ..removeRange(_cursor, _sans.length)
        ..add(san);
      _rebuild();
      _cursor = _moves.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<AppState>().eco;
    final opening = eco?.identify(_moves.take(_cursor).toList()).opening;
    return Scaffold(
      appBar: AppBar(
        title: const Text('分析棋盤'),
        actions: [
          IconButton(
            tooltip: '翻轉棋盤',
            icon: const Icon(Icons.swap_vert),
            onPressed: () =>
                setState(() => _orientation = _orientation.opposite),
          ),
          IconButton(
            tooltip: '重新開始',
            icon: const Icon(Icons.restart_alt),
            onPressed: () => setState(() {
              _sans.clear();
              _rebuild();
              _cursor = 0;
            }),
          ),
        ],
      ),
      body: _SplitLayout(
        board: BoardView(
          position: _position,
          lastMove: _cursor == 0 ? null : Move.parse(_moves[_cursor - 1].uci),
          orientation: _orientation,
          onMove: _onMove,
        ),
        side: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (opening != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  '${opening.eco} ${opening.name}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            EnginePanel(position: _position, onPlay: _onMove),
            const Divider(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(8),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < _moves.length; i++)
                      ChoiceChip(
                        label: Text(
                          formatLine([_moves[i].san], startPly: i + 1),
                        ),
                        selected: _cursor == i + 1,
                        onSelected: (_) => setState(() => _cursor = i + 1),
                      ),
                  ],
                ),
              ),
            ),
            _NavBar(
              onFirst: () => setState(() => _cursor = 0),
              onPrev: () => setState(
                () => _cursor = (_cursor - 1).clamp(0, _moves.length),
              ),
              onNext: () => setState(
                () => _cursor = (_cursor + 1).clamp(0, _moves.length),
              ),
              onLast: () => setState(() => _cursor = _moves.length),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({
    required this.onFirst,
    required this.onPrev,
    required this.onNext,
    required this.onLast,
  });
  final VoidCallback onFirst, onPrev, onNext, onLast;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
    children: [
      IconButton(onPressed: onFirst, icon: const Icon(Icons.first_page)),
      IconButton(onPressed: onPrev, icon: const Icon(Icons.chevron_left)),
      IconButton(onPressed: onNext, icon: const Icon(Icons.chevron_right)),
      IconButton(onPressed: onLast, icon: const Icon(Icons.last_page)),
    ],
  );
}

/// Board on the left and panel on the right on wide screens; stacked on phones.
class _SplitLayout extends StatelessWidget {
  const _SplitLayout({required this.board, required this.side});
  final Widget board;
  final Widget side;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth > 820) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: (c.maxHeight - 24).clamp(200, 640),
                  height: (c.maxHeight - 24).clamp(200, 640),
                  child: board,
                ),
              ),
              Expanded(child: side),
            ],
          );
        }
        return Column(
          children: [
            SizedBox(
              width: c.maxWidth,
              height: c.maxWidth.clamp(0, 560),
              child: board,
            ),
            Expanded(child: side),
          ],
        );
      },
    );
  }
}

/// Exported so other pages reuse the same responsive layout.
Widget splitLayout({required Widget board, required Widget side}) =>
    _SplitLayout(board: board, side: side);
