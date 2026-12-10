import 'package:dartchess/dartchess.dart';

/// One half-move of a replayed game.
class ReplayedMove {
  const ReplayedMove({
    required this.ply,
    required this.san,
    required this.uci,
    required this.before,
    required this.after,
  });

  /// 1 = White's first move.
  final int ply;
  final String san;
  final String uci;
  final Position before;
  final Position after;

  Side get mover => before.turn;
}

/// Replays SAN moves from [start]. Stops at the first illegal move.
List<ReplayedMove> replaySan(
  List<String> sans, {
  Position start = Chess.initial,
}) {
  final out = <ReplayedMove>[];
  var pos = start;
  for (final san in sans) {
    final move = pos.parseSan(san);
    if (move == null) break;
    final (next, cleanSan) = pos.makeSan(move);
    out.add(
      ReplayedMove(
        ply: out.length + 1,
        san: cleanSan,
        uci: move.uci,
        before: pos,
        after: next,
      ),
    );
    pos = next;
  }
  return out;
}

/// Parses a UCI move, returning null for empty or malformed strings
/// (Move.parse throws on strings shorter than 4 chars).
Move? parseUci(String uci) => uci.length < 4 ? null : Move.parse(uci);

/// Converts a UCI move to SAN in [pos], or returns the UCI string if illegal.
String uciToSan(Position pos, String uci) {
  final move = parseUci(uci);
  if (move == null || !pos.isLegal(move)) return uci;
  return pos.makeSan(move).$2;
}

/// Plays a list of UCI moves and returns SANs (stops at the first illegal one).
List<String> uciLineToSan(Position pos, List<String> ucis, {int max = 8}) {
  final out = <String>[];
  var p = pos;
  for (final u in ucis.take(max)) {
    final m = parseUci(u);
    if (m == null || !p.isLegal(m)) break;
    final (next, san) = p.makeSan(m);
    out.add(san);
    p = next;
  }
  return out;
}

/// Splits a PGN movetext (no headers) into SAN tokens, dropping move numbers,
/// comments, NAGs, variations and the result.
List<String> sanTokensFromPgn(String pgn) {
  final game = PgnGame.parsePgn(pgn);
  return [for (final n in game.moves.mainline()) n.san];
}

/// Remaining clock (seconds) after each move, parsed from `[%clk h:mm:ss]`
/// comments. Null entries where a move has no clock comment.
List<double?> clocksFromPgn(String pgn) {
  final game = PgnGame.parsePgn(pgn);
  final re = RegExp(r'\[%clk\s+(\d+):(\d+):(\d+(?:\.\d+)?)\]');
  return [
    for (final n in game.moves.mainline())
      () {
        final m = re.firstMatch((n.comments ?? const []).join(' '));
        if (m == null) return null;
        return int.parse(m[1]!) * 3600 +
            int.parse(m[2]!) * 60 +
            double.parse(m[3]!);
      }(),
  ];
}

/// Parses a PGN TimeControl header like "180+2" → (180, 2). Daily games
/// ("1/259200") and missing headers return null.
({int base, int increment})? parseTimeControl(String? tc) {
  if (tc == null) return null;
  final m = RegExp(r'^(\d+)(?:\+(\d+))?$').firstMatch(tc.trim());
  if (m == null) return null;
  return (base: int.parse(m[1]!), increment: int.parse(m[2] ?? '0'));
}

/// Formats SANs as "1. e4 e5 2. Nf3".
String formatLine(List<String> sans, {int startPly = 1}) {
  final b = StringBuffer();
  for (var i = 0; i < sans.length; i++) {
    final ply = startPly + i;
    if (ply.isOdd) {
      b.write('${(ply + 1) ~/ 2}. ');
    } else if (i == 0) {
      b.write('${ply ~/ 2}... ');
    }
    b.write(sans[i]);
    if (i != sans.length - 1) b.write(' ');
  }
  return b.toString();
}

/// Game phase, decided the same way for every game so stats are comparable.
enum GamePhase { opening, middlegame, endgame }

extension GamePhaseLabel on GamePhase {
  String get label => switch (this) {
    GamePhase.opening => '開局',
    GamePhase.middlegame => '中局',
    GamePhase.endgame => '殘局',
  };
}

/// Counts queens, rooks, bishops and knights of both sides.
int majorsAndMinors(Board b) =>
    (b.queens | b.rooks | b.bishops | b.knights).size;

/// Heuristic in the spirit of Lichess' "Divider":
/// * endgame once at most 6 major/minor pieces remain;
/// * middlegame once at most 10 remain, the back ranks are thinned out, or
///   after move 15 — whichever comes first.
GamePhase phaseOf(Position pos, int ply) {
  final b = pos.board;
  final mm = majorsAndMinors(b);
  if (mm <= 6) return GamePhase.endgame;
  final backRanks =
      (b.white & SquareSet.firstRank).size +
      (b.black & SquareSet.eighthRank).size;
  if (mm <= 10 || backRanks < 10 || ply > 30) return GamePhase.middlegame;
  return GamePhase.opening;
}

/// Phases are monotonic: once a game is in the middlegame it never goes back.
List<GamePhase> phasesForGame(List<ReplayedMove> moves) {
  var current = GamePhase.opening;
  return [
    for (final m in moves)
      () {
        final p = phaseOf(m.before, m.ply);
        if (p.index > current.index) current = p;
        return current;
      }(),
  ];
}

/// Clock time as "m:ss", with tenths under 20 seconds ("0:08.4").
String formatClock(double seconds) {
  final s = seconds.clamp(0, 1e9);
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  final ss = s < 20
      ? sec.toStringAsFixed(1).padLeft(4, '0')
      : sec.floor().toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}

/// Seconds as a short duration: "0.4s", "12s", "1:05".
String formatSpent(double seconds) {
  if (seconds < 10) return '${seconds.toStringAsFixed(1)}s';
  if (seconds < 60) return '${seconds.round()}s';
  final m = seconds ~/ 60;
  return '$m:${(seconds % 60).round().toString().padLeft(2, '0')}';
}
