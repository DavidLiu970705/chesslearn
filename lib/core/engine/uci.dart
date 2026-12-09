/// Pure UCI protocol helpers (no Flutter dependency, fully unit-tested).
library;

/// An engine score, always stored from **White's** point of view.
class EngineScore {
  const EngineScore.cp(int this.cp) : mate = null;
  const EngineScore.mate(int this.mate) : cp = null;

  /// Centipawns, positive = White is better.
  final int? cp;

  /// Moves to mate, positive = White mates, negative = Black mates.
  final int? mate;

  bool get isMate => mate != null;

  /// A centipawn number usable for maths. Mate scores are mapped to ±10000
  /// (slightly less the longer the mate) so that "mate in 1" > "mate in 5".
  int get centipawns {
    if (cp != null) return cp!;
    final m = mate!;
    if (m == 0) return 0;
    final sign = m > 0 ? 1 : -1;
    return sign * (10000 - m.abs() * 10);
  }

  EngineScore negate() =>
      isMate ? EngineScore.mate(-mate!) : EngineScore.cp(-cp!);

  /// Human readable, e.g. "+0.34", "-1.20", "#3", "#-2".
  String format() {
    if (isMate) return '#${mate!}';
    final v = cp! / 100;
    return v >= 0 ? '+${v.toStringAsFixed(2)}' : v.toStringAsFixed(2);
  }

  Map<String, dynamic> toJson() => {'cp': cp, 'mate': mate};

  factory EngineScore.fromJson(Map<String, dynamic> j) => j['mate'] != null
      ? EngineScore.mate(j['mate'] as int)
      : EngineScore.cp(j['cp'] as int);

  @override
  bool operator ==(Object other) =>
      other is EngineScore && other.cp == cp && other.mate == mate;

  @override
  int get hashCode => Object.hash(cp, mate);

  @override
  String toString() => format();
}

/// One parsed `info ...` line.
class UciInfo {
  const UciInfo({
    required this.depth,
    required this.multiPv,
    required this.score,
    required this.pv,
  });

  final int depth;
  final int multiPv;

  /// Score from White's point of view.
  final EngineScore score;

  /// Principal variation in UCI notation (e.g. `e2e4`).
  final List<String> pv;
}

/// Parses an `info` line. [whiteToMove] is needed because UCI reports scores
/// from the side to move's point of view. Returns null for lines without a
/// score (e.g. `info string ...`, `info currmove ...`).
UciInfo? parseInfoLine(String line, {required bool whiteToMove}) {
  final t = line.trim().split(RegExp(r'\s+'));
  if (t.isEmpty || t.first != 'info') return null;
  int? depth;
  int multiPv = 1;
  EngineScore? score;
  var pv = <String>[];
  var i = 1;
  while (i < t.length) {
    switch (t[i]) {
      case 'depth':
        depth = int.tryParse(t[i + 1]);
        i += 2;
      case 'multipv':
        multiPv = int.tryParse(t[i + 1]) ?? 1;
        i += 2;
      case 'score':
        final kind = t[i + 1];
        final v = int.parse(t[i + 2]);
        score = kind == 'mate' ? EngineScore.mate(v) : EngineScore.cp(v);
        i += 3;
        // Skip "lowerbound"/"upperbound" markers.
        while (i < t.length && (t[i] == 'lowerbound' || t[i] == 'upperbound')) {
          i++;
        }
      case 'pv':
        pv = t.sublist(i + 1);
        i = t.length;
      case 'string':
        return null;
      default:
        i += 2; // every other token is "key value"
    }
  }
  if (depth == null || score == null) return null;
  return UciInfo(
    depth: depth,
    multiPv: multiPv,
    score: whiteToMove ? score : score.negate(),
    pv: pv,
  );
}

/// Parses `bestmove e2e4 ponder e7e5` → `e2e4` (null for `(none)`).
String? parseBestMove(String line) {
  final t = line.trim().split(RegExp(r'\s+'));
  if (t.length < 2 || t.first != 'bestmove') return null;
  return t[1] == '(none)' ? null : t[1];
}
