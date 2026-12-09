import 'dart:convert';

import 'package:dartchess/dartchess.dart';
import 'package:http/http.dart' as http;

import '../chess_utils.dart';

/// A tactics puzzle. [fen] is the position where the **user** is to move and
/// [solution] alternates user / opponent moves in UCI, starting with the user.
class Puzzle {
  Puzzle({
    required this.id,
    required this.fen,
    required this.solution,
    required this.themes,
    this.rating,
    this.lastMoveUci,
  });

  final String id;
  final String fen;
  final List<String> solution;
  final List<String> themes;
  final int? rating;

  /// The opponent's move that led to [fen] (highlighted on the board).
  final String? lastMoveUci;

  Position get position => Chess.fromSetup(Setup.parseFen(fen));
}

/// Lichess puzzle theme keys (subset) with Chinese labels.
const puzzleThemes = <String, String>{
  'mix': '綜合',
  'mateIn1': '一步殺',
  'mateIn2': '兩步殺',
  'mateIn3': '三步殺',
  'fork': '捉雙',
  'pin': '牽制',
  'skewer': '串擊',
  'discoveredAttack': '閃擊',
  'doubleCheck': '雙將',
  'hangingPiece': '吃掉沒保護的子',
  'trappedPiece': '困子',
  'sacrifice': '棄子',
  'deflection': '引離',
  'attraction': '引入',
  'backRankMate': '底線殺',
  'smotheredMate': '悶殺',
  'kingsideAttack': '王翼攻擊',
  'defensiveMove': '防守',
  'quietMove': '靜著',
  'zugzwang': '楚茨文格（被迫走棋）',
  'endgame': '殘局',
  'pawnEndgame': '兵殘局',
  'rookEndgame': '車殘局',
  'promotion': '升變',
  'advancedPawn': '通路兵',
  'opening': '開局',
  'middlegame': '中局',
};

/// Small offline set so the tab works without internet.
/// Every puzzle here is checked by `test/puzzles_test.dart`.
final builtinPuzzles = <Puzzle>[
  Puzzle(
    id: 'local-backrank',
    fen: '6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1',
    solution: ['d1d8'],
    themes: ['mateIn1', 'backRankMate'],
    rating: 600,
  ),
  Puzzle(
    id: 'local-scholar',
    fen: 'r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4',
    solution: ['h5f7'],
    themes: ['mateIn1', 'opening'],
    rating: 500,
  ),
  Puzzle(
    id: 'local-smothered',
    fen: '6rk/6pp/8/6N1/8/8/8/6K1 w - - 0 1',
    solution: ['g5f7'],
    themes: ['mateIn1', 'smotheredMate'],
    rating: 700,
  ),
  Puzzle(
    id: 'local-ladder',
    fen: '7k/R7/8/8/8/8/8/1R4K1 w - - 0 1',
    solution: ['b1b8'],
    themes: ['mateIn1', 'endgame'],
    rating: 500,
  ),
  Puzzle(
    id: 'local-fork',
    fen: '2r1k3/8/8/5N2/8/8/8/4K3 w - - 0 1',
    solution: ['f5d6', 'e8d7', 'd6c8'],
    themes: ['fork', 'endgame'],
    rating: 800,
  ),
];

/// Builds a [Puzzle] from Lichess' `/api/puzzle/*` JSON: replay the game's PGN
/// up to the puzzle start; the solution begins with the user's move.
Puzzle? puzzleFromLichessJson(Map<String, dynamic> j) {
  final game = j['game'] as Map<String, dynamic>;
  final p = j['puzzle'] as Map<String, dynamic>;
  final sans = sanTokensFromPgn(game['pgn'] as String);
  final solution = (p['solution'] as List).cast<String>();
  final initialPly = p['initialPly'] as int;
  // Lichess counts initialPly from 0; try both conventions and keep the one
  // where the first solution move is legal.
  for (final n in [initialPly + 1, initialPly]) {
    if (n > sans.length) continue;
    final replay = replaySan(sans.take(n).toList());
    if (replay.length != n || replay.isEmpty) continue;
    final pos = replay.last.after;
    final first = Move.parse(solution.first);
    if (first != null && pos.isLegal(first)) {
      return Puzzle(
        id: p['id'] as String,
        fen: pos.fen,
        solution: solution,
        themes: (p['themes'] as List).cast<String>(),
        rating: p['rating'] as int?,
        lastMoveUci: replay.last.uci,
      );
    }
  }
  return null;
}

/// Fetches puzzles from lichess.org (puzzle data is CC0).
class LichessPuzzleClient {
  LichessPuzzleClient({http.Client? client}) : _http = client ?? http.Client();
  final http.Client _http;

  /// A random puzzle of the given theme ("angle").
  Future<Puzzle> next({String theme = 'mix', String? token}) async {
    final r = await _http.get(
      Uri.https('lichess.org', '/api/puzzle/next', {'angle': theme}),
      headers: {
        'Accept': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    );
    if (r.statusCode != 200) {
      throw Exception('Lichess 題庫暫時無法取得 (${r.statusCode})');
    }
    final p = puzzleFromLichessJson(jsonDecode(r.body) as Map<String, dynamic>);
    if (p == null) throw Exception('題目格式無法解析');
    return p;
  }
}

/// Puzzle-solving state machine (independent of UI, unit-tested).
class PuzzleRun {
  PuzzleRun(this.puzzle) : position = puzzle.position;

  final Puzzle puzzle;
  Position position;
  int step = 0;
  bool failed = false;

  bool get solved => step >= puzzle.solution.length;

  /// Plays the user's move; returns true if correct. A move that gives
  /// checkmate is always accepted (puzzles can have several mating moves).
  bool userMove(Move move) {
    if (solved) return false;
    final expected = puzzle.solution[step];
    final next = position.play(move);
    if (move.uci == expected || next.isCheckmate) {
      position = next;
      step++;
      if (next.isCheckmate) step = puzzle.solution.length;
      return true;
    }
    failed = true;
    return false;
  }

  /// Plays the opponent's scripted reply, if it's their turn.
  Move? opponentReply() {
    if (solved || step.isEven) return null;
    final m = Move.parse(puzzle.solution[step])!;
    position = position.play(m);
    step++;
    return m;
  }

  Move? hint() => solved ? null : Move.parse(puzzle.solution[step]);
}
