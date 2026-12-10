import 'package:dartchess/dartchess.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/move_tree.dart';
import '../../ui/theme.dart';
import 'analysis_board.dart';
import 'board_editor_page.dart';

/// Free analysis board: play any moves, branch anywhere, engine on demand.
class AnalysisPage extends StatefulWidget {
  const AnalysisPage({
    super.key,
    this.initialSans = const [],
    this.embedded = false,
  });

  final List<String> initialSans;

  /// True when shown as a top-level section (no back button).
  final bool embedded;

  @override
  State<AnalysisPage> createState() => _AnalysisPageState();
}

class _AnalysisPageState extends State<AnalysisPage> {
  late MoveTree _tree = MoveTree.fromSans(widget.initialSans);
  List<String> _path = const [];
  var _boardKey = GlobalKey<AnalysisBoardState>();

  /// True when the board starts from a set-up position (no opening names).
  bool get _customStart => _tree.root.position.fen != kInitialFEN;

  @override
  void initState() {
    super.initState();
    _path = widget.initialSans;
  }

  void _reset([Position start = Chess.initial]) {
    setState(() {
      _tree = MoveTree(start);
      _path = const [];
      _boardKey = GlobalKey<AnalysisBoardState>();
    });
  }

  Future<void> _openEditor() async {
    final fen =
        _boardKey.currentState?.current.position.fen ?? _tree.root.position.fen;
    final p = await Navigator.of(context).push<Position>(
      MaterialPageRoute(builder: (_) => BoardEditorPage(initialFen: fen)),
    );
    if (p != null && mounted) _reset(p);
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<AppState>().eco;
    final opening = _customStart
        ? null
        : eco?.identify(replaySan(_path)).opening;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(opening?.name ?? (_customStart ? '自訂局面' : '分析棋盤')),
        actions: [
          IconButton(
            tooltip: '複製目前局面的 FEN',
            icon: const Icon(Icons.copy),
            onPressed: () {
              final fen = _boardKey.currentState?.current.position.fen;
              if (fen == null) return;
              Clipboard.setData(ClipboardData(text: fen));
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text('已複製 FEN：$fen')));
            },
          ),
          IconButton(
            tooltip: '編輯棋盤（自訂擺子）',
            icon: const Icon(Icons.edit_outlined),
            onPressed: _openEditor,
          ),
          IconButton(
            tooltip: '清空棋盤',
            icon: const Icon(Icons.restart_alt),
            onPressed: _reset,
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: Palette.line),
        ),
      ),
      body: AnalysisBoard(
        key: _boardKey,
        tree: _tree,
        startAtEnd: true,
        onPathChanged: (p) => setState(() => _path = p),
      ),
    );
  }
}
