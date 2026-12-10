import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme.dart';

/// Board that shows [position] and reports legal moves through [onMove].
/// The parent owns the game logic; this widget only renders and collects input.
class BoardView extends StatefulWidget {
  const BoardView({
    super.key,
    required this.position,
    this.lastMove,
    this.orientation = Side.white,
    this.interactive = true,
    this.onlySide,
    this.onMove,
    this.shapes = const {},
    this.maxSize = 560,
    this.lastMoveColor,
  });

  final Position position;
  final Move? lastMove;
  final Side orientation;
  final bool interactive;

  /// If set, only this side may move (e.g. the user's side in a drill).
  final Side? onlySide;
  final void Function(Move move)? onMove;
  final Set<Shape> shapes;
  final double maxSize;

  /// Tint for the from/to squares of [lastMove] (e.g. the move's review
  /// class colour); defaults to the theme's highlight.
  final Color? lastMoveColor;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> {
  late ChessboardController _controller;

  GameData _game() {
    final p = widget.position;
    final PlayerSide player;
    if (!widget.interactive || p.isGameOver) {
      player = PlayerSide.none;
    } else if (widget.onlySide != null) {
      player = widget.onlySide == Side.white
          ? PlayerSide.white
          : PlayerSide.black;
    } else {
      player = PlayerSide.both;
    }
    return GameData(
      fen: p.fen,
      lastMove: widget.lastMove,
      playerSide: player,
      sideToMove: p.turn,
      kingSquareInCheck: p.isCheck ? p.board.kingOf(p.turn) : null,
      validMoves: player == PlayerSide.none ? const {} : makeLegalMoves(p),
    );
  }

  @override
  void initState() {
    super.initState();
    _controller = ChessboardController(game: _game());
  }

  @override
  void didUpdateWidget(covariant BoardView old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position ||
        old.interactive != widget.interactive ||
        old.onlySide != widget.onlySide ||
        old.lastMove != widget.lastMove) {
      _controller.updatePosition(_game());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = [
          c.maxWidth,
          c.maxHeight,
          widget.maxSize,
        ].where((v) => v.isFinite).reduce((a, b) => a < b ? a : b);
        return Chessboard(
          size: size,
          controller: _controller,
          orientation: widget.orientation,
          shapes: widget.shapes,
          settings: widget.lastMoveColor == null
              ? boardSettings
              : boardSettings.copyWith(
                  colorScheme: boardColors.copyWith(
                    lastMove: HighlightDetails(
                      solidColor: widget.lastMoveColor!.withValues(alpha: 0.55),
                    ),
                  ),
                ),
          onMove: (move, {viaDragAndDrop}) => widget.onMove?.call(move),
        );
      },
    );
  }
}

final boardSettings = ChessboardSettings(
  enablePremoves: false,
  animationDuration: const Duration(milliseconds: 260),
  colorScheme: boardColors,
  borderRadius: const BorderRadius.all(Radius.circular(6)),
);

/// Arrow helper for engine best moves.
Shape bestMoveArrow(String uci, {Color color = const Color(0xC0D2A84E)}) {
  final m = Move.parse(uci);
  if (m is NormalMove) return Arrow(color: color, orig: m.from, dest: m.to);
  return Circle(color: color, orig: Square.e4);
}
