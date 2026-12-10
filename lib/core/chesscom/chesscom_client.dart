import 'dart:convert';

import 'package:dartchess/dartchess.dart';
import 'package:http/http.dart' as http;

import '../analysis/game_analysis.dart';
import '../chess_utils.dart';

enum GameResult { win, draw, loss }

/// A game imported from chess.com (or later, from a PGN file).
class ImportedGame {
  ImportedGame({
    required this.id,
    required this.source,
    required this.pgn,
    required this.white,
    required this.black,
    required this.whiteElo,
    required this.blackElo,
    required this.userColor,
    required this.result,
    required this.timeClass,
    required this.endTime,
    required this.sans,
    this.analysis,
    this.clocks = const [],
    this.timeControl,
    this.endReason,
  });

  final String id;
  final String source;
  final String pgn;
  final String white;
  final String black;
  final int? whiteElo;
  final int? blackElo;

  /// The importing user's color in this game.
  final Side userColor;

  /// Result from the user's point of view.
  final GameResult result;

  /// bullet / blitz / rapid / daily / classical.
  final String timeClass;
  final DateTime endTime;
  final List<String> sans;
  GameAnalysis? analysis;

  /// Remaining seconds after each ply (empty if the PGN has no clocks).
  final List<double?> clocks;

  /// e.g. "180+2".
  final String? timeControl;

  /// How the game ended, chess.com code of the losing side or the draw:
  /// checkmated, resigned, timeout, abandoned, agreed, repetition, ...
  final String? endReason;

  /// Seconds the player spent on each ply (null where unknown).
  List<double?> get timeSpent {
    final tc = parseTimeControl(timeControl);
    if (clocks.isEmpty || tc == null) return const [];
    return [
      for (var i = 0; i < clocks.length; i++)
        () {
          final now = clocks[i];
          final prev = i >= 2 ? clocks[i - 2] : tc.base.toDouble();
          if (now == null || prev == null) return null;
          return (prev - now + (i >= 2 ? tc.increment : 0))
              .clamp(0, 1e9)
              .toDouble();
        }(),
    ];
  }

  String get opponent => userColor == Side.white ? black : white;
  int? get userElo => userColor == Side.white ? whiteElo : blackElo;
  int? get opponentElo => userColor == Side.white ? blackElo : whiteElo;

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'pgn': pgn,
    'white': white,
    'black': black,
    'we': whiteElo,
    'be': blackElo,
    'uc': userColor.name,
    'r': result.name,
    'tc': timeClass,
    'end': endTime.millisecondsSinceEpoch,
    'sans': sans,
    'analysis': analysis?.toJson(),
    if (clocks.isNotEmpty) 'clk': clocks,
    'tcs': ?timeControl,
    'er': ?endReason,
  };

  factory ImportedGame.fromJson(Map<String, dynamic> j) => ImportedGame(
    id: j['id'] as String,
    source: j['source'] as String,
    pgn: j['pgn'] as String,
    white: j['white'] as String,
    black: j['black'] as String,
    whiteElo: j['we'] as int?,
    blackElo: j['be'] as int?,
    userColor: Side.values.byName(j['uc'] as String),
    result: GameResult.values.byName(j['r'] as String),
    timeClass: j['tc'] as String,
    endTime: DateTime.fromMillisecondsSinceEpoch(j['end'] as int),
    sans: (j['sans'] as List).cast<String>(),
    analysis: j['analysis'] == null
        ? null
        : GameAnalysis.fromJson(j['analysis'] as Map<String, dynamic>),
    clocks: [
      for (final c in (j['clk'] as List? ?? const [])) (c as num?)?.toDouble(),
    ],
    timeControl: j['tcs'] as String?,
    endReason: j['er'] as String?,
  );
}

/// chess.com result codes → win/draw/loss.
GameResult mapChessComResult(String code) {
  if (code == 'win') return GameResult.win;
  const draws = {
    'agreed',
    'repetition',
    'stalemate',
    'insufficient',
    '50move',
    'timevsinsufficient',
  };
  return draws.contains(code) ? GameResult.draw : GameResult.loss;
}

/// Converts one game object of the chess.com archive JSON. Returns null for
/// variants (Chess960 etc.) or games without moves.
ImportedGame? parseChessComGame(Map<String, dynamic> g, String username) {
  if ((g['rules'] ?? 'chess') != 'chess') return null;
  final pgn = g['pgn'] as String?;
  if (pgn == null) return null;
  final w = g['white'] as Map<String, dynamic>;
  final b = g['black'] as Map<String, dynamic>;
  final userIsWhite =
      (w['username'] as String).toLowerCase() == username.toLowerCase();
  final me = userIsWhite ? w : b;
  final sans = sanTokensFromPgn(pgn);
  if (sans.isEmpty) return null;
  return ImportedGame(
    id: (g['url'] ?? g['uuid'] ?? pgn.hashCode.toString()) as String,
    source: 'chess.com',
    pgn: pgn,
    white: w['username'] as String,
    black: b['username'] as String,
    whiteElo: w['rating'] as int?,
    blackElo: b['rating'] as int?,
    userColor: userIsWhite ? Side.white : Side.black,
    result: mapChessComResult(me['result'] as String),
    timeClass: (g['time_class'] ?? 'unknown') as String,
    endTime: DateTime.fromMillisecondsSinceEpoch(
      ((g['end_time'] ?? 0) as int) * 1000,
    ),
    sans: sans,
    clocks: clocksFromPgn(pgn),
    timeControl: g['time_control'] as String?,
    endReason: (me['result'] as String) == 'win'
        ? (userIsWhite ? b : w)['result'] as String
        : me['result'] as String,
  );
}

/// Read-only client for the chess.com Published-Data API
/// (https://www.chess.com/news/view/published-data-api). No key needed;
/// requests are made one at a time as the API asks.
class ChessComClient {
  ChessComClient({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;
  static const _headers = {'User-Agent': 'chesslearn-app (open source)'};

  /// Avatar image URL and ISO country code of a player (null if none).
  Future<({String? avatar, String? country})> profile(String username) async {
    final r = await _http.get(
      Uri.parse('https://api.chess.com/pub/player/${username.toLowerCase()}'),
      headers: _headers,
    );
    if (r.statusCode != 200) return (avatar: null, country: null);
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final country = (j['country'] as String?)?.split('/').last;
    return (avatar: j['avatar'] as String?, country: country);
  }

  Future<List<String>> archives(String username) async {
    final r = await _http.get(
      Uri.parse(
        'https://api.chess.com/pub/player/${username.toLowerCase()}/games/archives',
      ),
      headers: _headers,
    );
    if (r.statusCode == 404) {
      throw ChessComException('找不到這個 chess.com 帳號：$username');
    }
    if (r.statusCode != 200) {
      throw ChessComException('chess.com 回應錯誤 (${r.statusCode})');
    }
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    return (j['archives'] as List).cast<String>();
  }

  /// Fetches the most recent games, newest first, walking back month by month.
  Future<List<ImportedGame>> recentGames(
    String username, {
    int max = 30,
  }) async {
    final months = (await archives(username)).reversed;
    final out = <ImportedGame>[];
    for (final url in months) {
      final r = await _http.get(Uri.parse(url), headers: _headers);
      if (r.statusCode != 200) continue;
      final games =
          ((jsonDecode(r.body) as Map<String, dynamic>)['games'] as List)
              .cast<Map<String, dynamic>>()
              .reversed;
      for (final g in games) {
        final parsed = parseChessComGame(g, username);
        if (parsed != null) out.add(parsed);
        if (out.length >= max) return out;
      }
    }
    return out;
  }
}

class ChessComException implements Exception {
  ChessComException(this.message);
  final String message;
  @override
  String toString() => message;
}
