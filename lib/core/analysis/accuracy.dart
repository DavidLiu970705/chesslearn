import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

/// Formulas published by Lichess (https://lichess.org/page/accuracy).

/// Winning chance in percent (0..100) for White, given a centipawn eval.
double winPercent(int cp) {
  final c = cp.clamp(-1000, 1000);
  return 50 + 50 * (2 / (1 + math.exp(-0.00368208 * c)) - 1);
}

/// Accuracy of a single move (0..100) from the mover's win% before/after.
double moveAccuracy(double winBefore, double winAfter) {
  final drop = math.max(0.0, winBefore - winAfter);
  final a = 103.1668 * math.exp(-0.04354 * drop) - 3.1669;
  return a.clamp(0, 100).toDouble();
}

/// Game accuracy: average of the arithmetic and harmonic mean of the move
/// accuracies. (Lichess additionally weights by position volatility; this
/// simpler version is close enough for trend charts.)
double gameAccuracy(List<double> moveAccuracies) {
  if (moveAccuracies.isEmpty) return 0;
  final arith = moveAccuracies.reduce((a, b) => a + b) / moveAccuracies.length;
  final harm =
      moveAccuracies.length /
      moveAccuracies.map((a) => 1 / math.max(a, 1)).reduce((a, b) => a + b);
  return (arith + harm) / 2;
}

/// Rough playing-strength estimate for one side of one game, from its average
/// centipawn loss. It is a ballpark figure for trends, not a rating.
int estimateGameRating(double acpl) =>
    (3100 * math.exp(-0.01 * acpl)).clamp(200, 3200).round();

/// Move quality labels, from best to worst. Names stay in English, matching
/// the vocabulary players already know.
enum MoveClass {
  brilliant('Brilliant', '!!'),
  great('Great', '!'),
  best('Best', '★'),
  excellent('Excellent', ''),
  good('Good', ''),
  book('Book', ''),
  forced('Forced', ''),
  inaccuracy('Inaccuracy', '?!'),
  mistake('Mistake', '?'),
  miss('Miss', '×'),
  blunder('Blunder', '??');

  const MoveClass(this.label, this.glyph);
  final String label;
  final String glyph;

  bool get isError =>
      this == inaccuracy || this == mistake || this == miss || this == blunder;
  bool get isSerious => this == mistake || this == miss || this == blunder;
  bool get isHighlight => this == brilliant || this == great;
}

/// Everything [classifyMove] needs to know about one move.
class MoveContext {
  const MoveContext({
    required this.winBefore,
    required this.winAfter,
    required this.wasBest,
    this.secondBestWin,
    this.isBook = false,
    this.isForced = false,
    this.isSacrifice = false,
    this.opponentJustErred = false,
    this.isRecapture = false,
  });

  /// Mover's winning chances (0..100) before and after the move.
  final double winBefore;
  final double winAfter;

  /// The engine's first choice was played.
  final bool wasBest;

  /// Mover's winning chances after the engine's second-best move, if known.
  final double? secondBestWin;
  final bool isBook;
  final bool isForced;

  /// The move gives up material that the engine's main line does not win back.
  final bool isSacrifice;

  /// The opponent's previous move was a mistake or blunder.
  final bool opponentJustErred;

  /// Takes back a piece the opponent just captured: usually the only sane
  /// move, so never "Great".
  final bool isRecapture;
}

/// Thresholds follow the expected-points bands chess.com documents
/// (0.02 / 0.05 / 0.10 / 0.20), expressed in win-percentage points. Brilliant,
/// Great and Miss use the same published descriptions, implemented as
/// heuristics.
MoveClass classifyMove(MoveContext m) {
  if (m.isForced) return MoveClass.forced;
  if (m.isBook) return MoveClass.book;
  final loss = math.max(0.0, m.winBefore - m.winAfter);
  final nearBest = m.wasBest || loss < 2;

  if (nearBest && m.isSacrifice && m.winAfter >= 50 && m.winBefore < 90) {
    return MoveClass.brilliant;
  }
  if (m.wasBest &&
      !m.isRecapture &&
      m.secondBestWin != null &&
      m.winBefore - m.secondBestWin! >= 20 &&
      m.winBefore < 90 &&
      m.winAfter >= 40) {
    return MoveClass.great;
  }
  if (m.wasBest) return MoveClass.best;
  if (loss < 2) return MoveClass.excellent;
  if (loss < 5) return MoveClass.good;
  if (m.opponentJustErred && loss >= 10 && m.winAfter < 65) {
    return MoveClass.miss;
  }
  if (loss < 10) return MoveClass.inaccuracy;
  if (loss < 20) return MoveClass.mistake;
  return MoveClass.blunder;
}

/// Back-compatible wrapper used by older code and tests.
MoveClass classify(double winBefore, double winAfter, {required bool wasBest}) {
  return classifyMove(
    MoveContext(winBefore: winBefore, winAfter: winAfter, wasBest: wasBest),
  );
}

const _values = {
  Role.pawn: 1,
  Role.knight: 3,
  Role.bishop: 3,
  Role.rook: 5,
  Role.queen: 9,
  Role.king: 0,
};

/// Material balance (White minus Black) in pawns.
int materialBalance(Board b) {
  var total = 0;
  for (final (_, piece) in b.pieces) {
    final v = _values[piece.role]!;
    total += piece.color == Side.white ? v : -v;
  }
  return total;
}

int _moverMaterial(Position p, Side mover) =>
    mover == Side.white ? materialBalance(p.board) : -materialBalance(p.board);

/// Most material the side to move in [p] wins by capturing on [square]
/// right now, counting one recapture (a simple exchange estimate).
int _captureGain(Position p, Square square) {
  final target = p.board.pieceAt(square);
  if (target == null) return 0;
  var best = 0;
  for (final MapEntry(key: from, value: dests) in p.legalMoves.entries) {
    if (!dests.has(square)) continue;
    final attacker = p.board.pieceAt(from)!;
    final m = NormalMove(from: from, to: square);
    final after = p.play(
      attacker.role == Role.pawn &&
              (square.rank.value == 0 || square.rank.value == 7)
          ? NormalMove(from: from, to: square, promotion: Role.queen)
          : m,
    );
    final recaptured = after.legalMoves.values.any((d) => d.has(square));
    final gain =
        _values[target.role]! - (recaptured ? _values[attacker.role]! : 0);
    if (gain > best) best = gain;
  }
  return best;
}

/// Whether [move] sacrifices material: the moved piece can be taken for a
/// net loss of at least [threshold] pawns (even if the engine's reply does
/// not take it), or the engine's main line leaves the mover that much down
/// once the exchanges are over.
bool isSacrifice({
  required Position before,
  required Position after,
  required List<String> pvAfter,
  Move? move,

  /// The position before the opponent's last move (opponent to move).
  /// A piece already hanging there was given up earlier, not by this move.
  Position? previous,
  int threshold = 2,
  int plies = 6,
}) {
  final mover = before.turn;
  final start = _moverMaterial(before, mover);
  final now = _moverMaterial(after, mover);

  // 1. The piece that just moved is left en prise.
  if (move is NormalMove) {
    final moved = after.board.pieceAt(move.to);
    if (moved != null && moved.role != Role.pawn && moved.role != Role.king) {
      final net = (now - start) - _captureGain(after, move.to);
      if (net <= -threshold) return true;
    }
  }

  // 2. Another piece is left hanging (worth at least a minor piece net),
  //    typically one the opponent cannot take because of a tactic, like a
  //    rook left en prise because taking it allows a back-rank mate.
  if (move is NormalMove) {
    for (final (sq, piece) in after.board.pieces) {
      if (piece.color != mover ||
          piece.role == Role.pawn ||
          piece.role == Role.king ||
          sq == move.to) {
        continue;
      }
      final net = (now - start) - _captureGain(after, sq);
      if (net > -3) continue;
      final prev = previous;
      final wasHanging =
          prev != null &&
          prev.board.pieceAt(sq) == piece &&
          _captureGain(prev, sq) >= 3;
      if (!wasHanging) return true;
    }
  }

  // 3. The opponent takes material at once in the main line and the mover
  //    is still down once the exchanges are over (the next move in the line
  //    is not a capture), so a trade in progress is not a sacrifice. Later
  //    moves of a long line are ignored: they are the engine's guesses, not
  //    the consequence of this move.
  final reply = pvAfter.isEmpty ? null : _parseUci(pvAfter.first);
  if (reply is! NormalMove || after.board.pieceAt(reply.to) == null) {
    return false;
  }
  var p = after;
  var settled = now;
  final line = <Move>[];
  var q = after;
  for (final u in pvAfter.take(plies)) {
    final m = _parseUci(u);
    if (m == null || !q.isLegal(m)) break;
    line.add(m);
    q = q.play(m);
  }
  for (var i = 0; i < line.length; i++) {
    final m = line[i];
    p = p.play(m);
    final next = i + 1 < line.length ? line[i + 1] : null;
    final nextCaptures = next is NormalMove && p.board.pieceAt(next.to) != null;
    if (!nextCaptures) settled = _moverMaterial(p, mover);
  }
  return start - settled >= threshold;
}

/// The move takes back on the square where the opponent just captured.
bool isRecapture({
  required Move? previous,
  required Position beforePrevious,
  required Move move,
}) {
  if (previous is! NormalMove || move is! NormalMove) return false;
  return previous.to == move.to &&
      beforePrevious.board.pieceAt(previous.to) != null;
}

/// [Move.parse] throws on malformed strings; engines can send junk.
Move? _parseUci(String u) {
  if (u.length < 4) return null;
  try {
    return Move.parse(u);
  } catch (_) {
    return null;
  }
}
