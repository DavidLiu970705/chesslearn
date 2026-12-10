import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme.dart';
import '../board/board_view.dart';

/// Set up any position: place and remove pieces, choose who moves, castling
/// rights and the en-passant square, or paste a FEN. Pops with the resulting
/// [Position] when the user taps "analyse".
class BoardEditorPage extends StatefulWidget {
  const BoardEditorPage({super.key, this.initialFen});

  final String? initialFen;

  @override
  State<BoardEditorPage> createState() => _BoardEditorPageState();
}

/// The tool under the pointer: a piece to drop, the eraser, or null for
/// dragging pieces around.
sealed class _Tool {
  const _Tool();
}

class _PieceTool extends _Tool {
  const _PieceTool(this.piece);
  final Piece piece;
  @override
  bool operator ==(Object other) => other is _PieceTool && other.piece == piece;
  @override
  int get hashCode => piece.hashCode;
}

class _Eraser extends _Tool {
  const _Eraser();
}

const _emptyFen = '8/8/8/8/8/8/8/8';

class _BoardEditorPageState extends State<BoardEditorPage> {
  Pieces _pieces = {};
  Side _turn = Side.white;
  // Castling rights: white king side, white queen side, black king, black queen.
  bool _wk = true, _wq = true, _bk = true, _bq = true;
  Square? _ep;
  Side _orientation = Side.white;
  _Tool? _tool;
  final _fenCtrl = TextEditingController();
  String? _fenError;

  @override
  void initState() {
    super.initState();
    _loadFen(widget.initialFen ?? kInitialFEN);
  }

  @override
  void dispose() {
    _fenCtrl.dispose();
    super.dispose();
  }

  /// Applies [fen] (a full FEN or just the piece placement). Returns false if
  /// it cannot be read.
  bool _loadFen(String fen) {
    try {
      final s = Setup.parseFen(fen.trim());
      final rights = s.castlingRights;
      setState(() {
        _pieces = readFen(s.board.fen);
        _turn = s.turn;
        _wk = rights.has(Square.h1);
        _wq = rights.has(Square.a1);
        _bk = rights.has(Square.h8);
        _bq = rights.has(Square.a8);
        _ep = s.epSquare;
        _fenError = null;
      });
      _syncFenField();
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---- derived state

  bool _has(Square sq, Role role, Side side) {
    final p = _pieces[sq];
    return p != null && p.role == role && p.color == side;
  }

  bool get _canWk =>
      _has(Square.e1, Role.king, Side.white) &&
      _has(Square.h1, Role.rook, Side.white);
  bool get _canWq =>
      _has(Square.e1, Role.king, Side.white) &&
      _has(Square.a1, Role.rook, Side.white);
  bool get _canBk =>
      _has(Square.e8, Role.king, Side.black) &&
      _has(Square.h8, Role.rook, Side.black);
  bool get _canBq =>
      _has(Square.e8, Role.king, Side.black) &&
      _has(Square.a8, Role.rook, Side.black);

  /// En-passant squares that make sense here: a pawn of the side that just
  /// moved stands on its 4th rank with the two squares behind it empty.
  List<Square> get _epOptions {
    final out = <Square>[];
    final moved = _turn.opposite;
    final pawnRank = moved == Side.white ? 3 : 4; // 0-based rank index
    final epRank = moved == Side.white ? 2 : 5;
    final startRank = moved == Side.white ? 1 : 6;
    for (var f = 0; f < 8; f++) {
      final pawn = Square.fromCoords(File(f), Rank(pawnRank));
      final ep = Square.fromCoords(File(f), Rank(epRank));
      final start = Square.fromCoords(File(f), Rank(startRank));
      if (_has(pawn, Role.pawn, moved) &&
          _pieces[ep] == null &&
          _pieces[start] == null) {
        out.add(ep);
      }
    }
    return out;
  }

  String get _castlingField {
    final s = [
      if (_wk && _canWk) 'K',
      if (_wq && _canWq) 'Q',
      if (_bk && _canBk) 'k',
      if (_bq && _canBq) 'q',
    ].join();
    return s.isEmpty ? '-' : s;
  }

  String get _fen {
    final ep = _ep != null && _epOptions.contains(_ep) ? _ep!.name : '-';
    final turn = _turn == Side.white ? 'w' : 'b';
    final board = _pieces.isEmpty ? _emptyFen : writeFen(_pieces);
    return '$board $turn $_castlingField $ep 0 1';
  }

  void _syncFenField() {
    final f = _fen;
    if (_fenCtrl.text != f) _fenCtrl.text = f;
  }

  void _edit(void Function() f) {
    setState(f);
    _syncFenField();
  }

  /// Why this position cannot be analysed, or null if it can.
  String? get _problem {
    try {
      Chess.fromSetup(Setup.parseFen(_fen));
      return null;
    } on PositionSetupException catch (e) {
      return switch (e.cause) {
        IllegalSetupCause.kings => '雙方都必須剛好有一個國王',
        IllegalSetupCause.oppositeCheck => '不該走的一方正被將軍，請換成另一方先走',
        IllegalSetupCause.impossibleCheck => '這個將軍局面不可能出現',
        IllegalSetupCause.pawnsOnBackrank => '兵不能放在第 1 或第 8 排',
        IllegalSetupCause.empty => '棋盤是空的',
        _ => '這個局面不合法',
      };
    } catch (_) {
      return '這個局面不合法';
    }
  }

  // ---- board callbacks

  void _onEditedSquare(Square sq) {
    final t = _tool;
    _edit(() {
      if (t is _PieceTool) {
        _pieces = {..._pieces, sq: t.piece};
      } else if (t is _Eraser) {
        _pieces = {..._pieces}..remove(sq);
      }
    });
  }

  void _onDropped(Square? origin, Square dest, Piece piece) {
    _edit(() {
      final next = {..._pieces};
      if (origin != null) next.remove(origin);
      next[dest] = piece;
      _pieces = next;
    });
  }

  void _onDiscarded(Square sq) {
    _edit(() => _pieces = {..._pieces}..remove(sq));
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Scaffold(
      appBar: AppBar(
        title: const Text('編輯棋盤'),
        actions: [
          IconButton(
            tooltip: '翻轉棋盤',
            icon: const Icon(Icons.swap_vert),
            onPressed: () =>
                setState(() => _orientation = _orientation.opposite),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth > 860;
          final side = _sidePanel(problem);
          if (wide) {
            final boardSize = (c.maxHeight - 140).clamp(
              240.0,
              c.maxWidth - 470,
            );
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Column(
                    children: [
                      _palette(_orientation.opposite, boardSize),
                      _board(boardSize),
                      _palette(_orientation, boardSize),
                    ],
                  ),
                ),
                Expanded(child: side),
              ],
            );
          }
          final boardSize = c.maxWidth.clamp(0.0, c.maxHeight * 0.5) - 16;
          return ListView(
            padding: const EdgeInsets.all(8),
            children: [
              Center(
                child: Column(
                  children: [
                    _palette(_orientation.opposite, boardSize),
                    _board(boardSize),
                    _palette(_orientation, boardSize),
                  ],
                ),
              ),
              side,
            ],
          );
        },
      ),
    );
  }

  Widget _board(double size) {
    return ChessboardEditor(
      size: size,
      orientation: _orientation,
      pieces: _pieces,
      settings: boardSettings,
      pointerMode: _tool == null
          ? EditorPointerMode.drag
          : EditorPointerMode.edit,
      onEditedSquare: _onEditedSquare,
      onDroppedPiece: _onDropped,
      onDiscardedPiece: _onDiscarded,
    );
  }

  /// One row of pieces of [side] to place, plus the hand / eraser tools.
  Widget _palette(Side side, double width) {
    final cell = (width / 8).clamp(28.0, 64.0);
    Widget tool(_Tool? t, Widget child, String tip) {
      final selected = _tool == t;
      return Tooltip(
        message: tip,
        child: InkWell(
          onTap: () => setState(() => _tool = t),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            width: cell,
            height: cell,
            margin: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: selected ? Palette.brass.withValues(alpha: 0.35) : null,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: selected ? Palette.brass : Colors.transparent,
                width: 2,
              ),
            ),
            alignment: Alignment.center,
            child: child,
          ),
        ),
      );
    }

    const roles = [
      Role.king,
      Role.queen,
      Role.rook,
      Role.bishop,
      Role.knight,
      Role.pawn,
    ];
    return SizedBox(
      width: width,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final r in roles)
            tool(
              _PieceTool(Piece(color: side, role: r)),
              // Pieces can also be dragged straight onto the board.
              Draggable<Piece>(
                data: Piece(color: side, role: r),
                feedback: PieceWidget(
                  piece: Piece(color: side, role: r),
                  size: width / 8,
                  pieceAssets: boardSettings.pieceAssets,
                ),
                child: PieceWidget(
                  piece: Piece(color: side, role: r),
                  size: cell - 8,
                  pieceAssets: boardSettings.pieceAssets,
                ),
              ),
              '點選後在棋盤上點格子放置（也可以直接拖曳）',
            ),
          if (side == _orientation) ...[
            const SizedBox(width: 8),
            tool(
              null,
              const Icon(Icons.pan_tool_alt_outlined),
              '拖曳移動棋子（拖出棋盤即刪除）',
            ),
            tool(
              const _Eraser(),
              const Icon(Icons.backspace_outlined),
              '點格子刪除棋子',
            ),
          ],
        ],
      ),
    );
  }

  Widget _sidePanel(String? problem) {
    final epOptions = _epOptions;
    Widget castle(
      String label,
      bool value,
      bool enabled,
      void Function(bool) f,
    ) {
      return CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(label),
        value: value && enabled,
        onChanged: enabled ? (v) => _edit(() => f(v ?? false)) : null,
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Label('輪到'),
            SegmentedButton<Side>(
              segments: const [
                ButtonSegment(value: Side.white, label: Text('白方先走')),
                ButtonSegment(value: Side.black, label: Text('黑方先走')),
              ],
              selected: {_turn},
              onSelectionChanged: (s) => _edit(() => _turn = s.first),
            ),
            const SizedBox(height: 12),
            const _Label('易位權'),
            Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      castle('白 O-O', _wk, _canWk, (v) => _wk = v),
                      castle('白 O-O-O', _wq, _canWq, (v) => _wq = v),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      castle('黑 O-O', _bk, _canBk, (v) => _bk = v),
                      castle('黑 O-O-O', _bq, _canBq, (v) => _bq = v),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const _Label('吃過路兵'),
                const SizedBox(width: 12),
                DropdownButton<Square?>(
                  value: epOptions.contains(_ep) ? _ep : null,
                  items: [
                    const DropdownMenuItem(value: null, child: Text('無')),
                    for (final s in epOptions)
                      DropdownMenuItem(value: s, child: Text(s.name)),
                  ],
                  onChanged: epOptions.isEmpty
                      ? null
                      : (v) => _edit(() => _ep = v),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const _Label('FEN（棋盤編號）'),
            TextField(
              controller: _fenCtrl,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                errorText: _fenError,
                hintText: '貼上 FEN 後按 Enter',
                suffixIcon: IconButton(
                  tooltip: '複製 FEN',
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _fen));
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('已複製 FEN')));
                  },
                ),
              ),
              onSubmitted: (v) {
                if (!_loadFen(v)) setState(() => _fenError = '看不懂這個 FEN');
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _loadFen(kInitialFEN),
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('初始局面'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _edit(() {
                    _pieces = {};
                    _ep = null;
                  }),
                  icon: const Icon(Icons.layers_clear_outlined),
                  label: const Text('清空棋盤'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  problem,
                  style: const TextStyle(color: Palette.loss),
                ),
              ),
            FilledButton.icon(
              onPressed: problem != null
                  ? null
                  : () =>
                        Navigator.of(context)
                            .pop(Chess.fromSetup(Setup.parseFen(_fen))),
              icon: const Icon(Icons.biotech_outlined),
              label: const Text('分析這個局面'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(color: Palette.muted, fontWeight: FontWeight.w600),
    ),
  );
}
