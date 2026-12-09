import 'dart:convert';

import 'package:http/http.dart' as http;

/// Move statistics for one candidate move in the explorer.
class ExplorerMove {
  ExplorerMove({
    required this.san,
    required this.uci,
    required this.white,
    required this.draws,
    required this.black,
    this.averageRating,
  });

  final String san;
  final String uci;
  final int white;
  final int draws;
  final int black;
  final int? averageRating;

  int get total => white + draws + black;
  double get whitePct => total == 0 ? 0 : white / total;
  double get drawPct => total == 0 ? 0 : draws / total;
  double get blackPct => total == 0 ? 0 : black / total;
}

class ExplorerResult {
  ExplorerResult({required this.moves, required this.total, this.openingName});

  final List<ExplorerMove> moves;
  final int total;
  final String? openingName;

  /// How often each move is played here (0..1).
  double frequency(ExplorerMove m) => total == 0 ? 0 : m.total / total;
}

enum ExplorerDb { masters, lichess }

/// Lichess opening explorer (explorer.lichess.ovh). Lichess has announced that
/// the explorer requires a logged-in token; paste a personal API token
/// (no scopes needed) in Settings. Requests are kept one at a time.
class ExplorerClient {
  ExplorerClient({http.Client? client, this.token})
    : _http = client ?? http.Client();

  final http.Client _http;
  String? token;
  final _cache = <String, ExplorerResult>{};

  Future<ExplorerResult> query(
    String fen, {
    ExplorerDb db = ExplorerDb.lichess,
  }) async {
    final key = '${db.name}|$fen';
    final cached = _cache[key];
    if (cached != null) return cached;
    final params = {
      'fen': fen,
      if (db == ExplorerDb.lichess) 'ratings': '1600,1800,2000,2200,2500',
      if (db == ExplorerDb.lichess) 'speeds': 'blitz,rapid,classical',
    };
    final http.Response r;
    try {
      r = await _http.get(
        Uri.https('explorer.lichess.ovh', '/${db.name}', params),
        headers: {
          if (token != null && token!.isNotEmpty)
            'Authorization': 'Bearer $token',
        },
      );
    } catch (_) {
      throw ExplorerException('無法連線到 Lichess，請確認網路後再試。');
    }
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw ExplorerException('Lichess 開局統計需要登入權杖，請到「設定」貼上 Lichess API token。');
    }
    if (r.statusCode == 429) {
      throw ExplorerException('Lichess 要求放慢查詢速度，請一分鐘後再試。');
    }
    if (r.statusCode != 200) {
      throw ExplorerException('Lichess 開局統計暫時無法使用 (${r.statusCode})');
    }
    final res = parseExplorer(jsonDecode(r.body) as Map<String, dynamic>);
    _cache[key] = res;
    return res;
  }
}

ExplorerResult parseExplorer(Map<String, dynamic> j) {
  final moves = [
    for (final m in (j['moves'] as List).cast<Map<String, dynamic>>())
      ExplorerMove(
        san: m['san'] as String,
        uci: m['uci'] as String,
        white: m['white'] as int,
        draws: m['draws'] as int,
        black: m['black'] as int,
        averageRating: m['averageRating'] as int?,
      ),
  ];
  final total = (j['white'] as int) + (j['draws'] as int) + (j['black'] as int);
  final opening = j['opening'] as Map<String, dynamic>?;
  return ExplorerResult(
    moves: moves,
    total: total,
    openingName: opening?['name'] as String?,
  );
}

class ExplorerException implements Exception {
  ExplorerException(this.message);
  final String message;
  @override
  String toString() => message;
}
