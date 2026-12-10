import 'dart:io' as io;

import 'package:dartchess/dartchess.dart';
import 'package:file_picker/file_picker.dart';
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

  /// Loads a FEN (just a position) or a PGN (moves and side lines).
  /// Returns an error message, or null on success.
  String? _importText(String text) {
    final t = text.trim();
    if (t.isEmpty) return '請貼上 FEN 或 PGN';
    // A FEN is one line with the board's slashes and no move numbers.
    if (!t.contains('\n') && t.split('/').length >= 8 && !t.contains('1.')) {
      try {
        _reset(Chess.fromSetup(Setup.parseFen(t)));
        return null;
      } on PositionSetupException {
        return '這個 FEN 的局面不合法';
      } catch (_) {
        return '看不懂這個 FEN';
      }
    }
    try {
      final game = PgnGame.parsePgn(t);
      final start = PgnGame.startingPosition(game.headers);
      if (start is! Chess) return '只支援標準西洋棋';
      final tree = MoveTree(start);
      void add(MoveNode at, PgnNode<PgnNodeData> pgn) {
        for (final c in pgn.children) {
          final next = tree.playSan(at, c.data.san);
          if (next == null) return; // illegal move: drop the rest of this line
          add(next, c);
        }
      }

      add(tree.root, game.moves);
      if (tree.root.children.isEmpty && start.fen == kInitialFEN) {
        return '這份 PGN 裡沒有讀到任何走法';
      }
      setState(() {
        _tree = tree;
        _path = const [];
        _boardKey = GlobalKey<AnalysisBoardState>();
      });
      return null;
    } catch (_) {
      return '看不懂這份 PGN';
    }
  }

  Future<void> _openImport() async {
    final ctrl = TextEditingController();
    String? error;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void submit(String text) {
            final e = _importText(text);
            if (e == null) {
              Navigator.of(ctx).pop();
            } else {
              setLocal(() => error = e);
            }
          }

          return AlertDialog(
            title: const Text('匯入 FEN 或 PGN'),
            content: SizedBox(
              width: 520,
              child: TextField(
                controller: ctrl,
                autofocus: true,
                minLines: 6,
                maxLines: 14,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: '貼上 FEN（棋盤編號）或整份 PGN 棋譜',
                  errorText: error,
                ),
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () async {
                  final r = await FilePicker.pickFiles(
                    dialogTitle: '選擇 PGN 檔',
                    type: FileType.custom,
                    allowedExtensions: ['pgn', 'txt'],
                  );
                  final path = r.isEmpty ? null : r.single.path;
                  if (path == null) return;
                  try {
                    submit(await io.File(path).readAsString());
                  } catch (e) {
                    setLocal(() => error = '讀不了這個檔案：$e');
                  }
                },
                icon: const Icon(Icons.folder_open_outlined),
                label: const Text('開啟 PGN 檔'),
              ),
              TextButton(
                onPressed: () async {
                  final d = await Clipboard.getData(Clipboard.kTextPlain);
                  if (d?.text != null) ctrl.text = d!.text!;
                },
                child: const Text('從剪貼簿貼上'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => submit(ctrl.text),
                child: const Text('匯入'),
              ),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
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
            tooltip: '匯入 FEN 或 PGN',
            icon: const Icon(Icons.file_download_outlined),
            onPressed: _openImport,
          ),
          IconButton(
            tooltip: '匯出：複製目前局面的 FEN',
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
