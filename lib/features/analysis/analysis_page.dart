import 'dart:io' as io;

import 'package:dartchess/dartchess.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_state.dart';
import '../../core/chess_utils.dart';
import '../../core/move_tree.dart';
import '../../core/openings/opening_book.dart';
import '../../ui/theme.dart';
import '../openings/opening_panel.dart';
import 'analysis_board.dart';
import 'board_editor_page.dart';

/// Free analysis board: play any moves, branch anywhere, engine on demand.
class AnalysisPage extends StatefulWidget {
  const AnalysisPage({
    super.key,
    this.initialSans = const [],
    this.embedded = false,
    this.orientation = Side.white,
    this.openingMode = false,
  });

  final List<String> initialSans;
  final Side orientation;

  /// Opened from the opening library: titled by the opening, back button.
  final bool openingMode;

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

  /// Draw the book moves as arrows on the board.
  bool _arrows = true;

  /// Bumped on every move, so the phone's opening sheet follows the board.
  final _rev = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _path = widget.initialSans;
  }

  @override
  void dispose() {
    _rev.dispose();
    super.dispose();
  }

  void _onPath(List<String> p) {
    setState(() => _path = p);
    _rev.value++;
  }

  Position get _position {
    final r = replaySan(_path, start: _tree.root.position);
    return r.isEmpty ? _tree.root.position : r.last.after;
  }

  BookLocation? _location(OpeningBook? book) {
    if (book == null || _customStart) return null;
    return book.locate(_path, _position);
  }

  Widget _openingPanel() {
    final book = context.read<AppState>().book;
    if (book == null) return const Center(child: CircularProgressIndicator());
    return OpeningPanel(
      book: book,
      location:
          _location(book) ??
          BookLocation(
            node: book.root,
            inBook: false,
            transposed: false,
            bookPlies: 0,
          ),
      boardPlies: _path.length,
      customStart: _customStart,
      onPlayLine: (sans) {
        final b = _boardKey.currentState;
        if (b == null) return;
        b.goToSans([..._path, ...sans]);
      },
      onGoTo: (sans) => _boardKey.currentState?.goToSans(sans),
    );
  }

  Widget _phoneBar(OpeningBook? book, BookLocation? loc) {
    final node = loc?.node;
    final o = node == null || node.isRoot ? null : book!.openingAt(node);
    final name = node?.name;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(
        children: [
          const Icon(Icons.account_tree_outlined, size: 18, color: bookBlue),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _customStart
                  ? '自訂局面'
                  : node == null || node.isRoot
                  ? '起始局面：走一步看看是什麼開局'
                  : [
                      o?.zh ?? name?.family ?? '開局',
                      if (name != null && name.name.contains(':'))
                        variationPart(name.name),
                      if (!loc!.inBook) '（已離開開局庫）',
                    ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (loc != null && loc.inBook && node!.children.isNotEmpty)
            Text(
              '${node.children.length} 種下一步',
              style: const TextStyle(color: Palette.muted, fontSize: 12),
            ),
          const Icon(Icons.expand_less, color: Palette.muted),
        ],
      ),
    );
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
    final book = context.watch<AppState>().book;
    final loc = _location(book);
    final node = loc?.node;
    final info = node == null || node.isRoot ? null : book!.openingAt(node);
    final name = node?.name;
    final title = _customStart
        ? '自訂局面'
        : name == null
        ? (widget.openingMode ? '開局探索' : '分析棋盤')
        : '${info?.zh ?? name.family}'
              '${name.name.contains(':') ? ' · ${variationPart(name.name)}' : ''}';
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(title),
        actions: [
          IconButton(
            tooltip: _arrows ? '隱藏開局箭頭' : '顯示開局箭頭',
            isSelected: _arrows,
            icon: const Icon(Icons.call_split),
            selectedIcon: const Icon(Icons.call_split, color: bookBlue),
            onPressed: () => setState(() => _arrows = !_arrows),
          ),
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
        orientation: widget.orientation,
        onPathChanged: _onPath,
        extraShapes: _arrows && loc != null && loc.inBook
            ? bookArrows(loc.node)
            : const {},
        sideTab: SideTab(
          label: '開局',
          icon: Icons.account_tree_outlined,
          builder: (_) => ValueListenableBuilder(
            valueListenable: _rev,
            builder: (_, _, _) => _openingPanel(),
          ),
          phoneBar: _phoneBar(book, loc),
        ),
      ),
    );
  }
}
