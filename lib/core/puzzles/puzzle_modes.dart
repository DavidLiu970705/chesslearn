import 'dart:math' as math;

/// Elo expected score of a player rated [r] against a puzzle rated [p].
double expectedScore(double r, num p) => 1 / (1 + math.pow(10, (p - r) / 400));

/// Performance rating from puzzle results: the rating at which the expected
/// score equals the actual score. A virtual draw against the average puzzle
/// keeps all-solved / all-failed runs finite.
int performanceRating(List<({int rating, bool solved})> results) {
  if (results.isEmpty) return 0;
  final avg =
      results.map((r) => r.rating).reduce((a, b) => a + b) / results.length;
  final ratings = [...results.map((r) => r.rating.toDouble()), avg];
  final score = results.where((r) => r.solved).length + 0.5;
  var lo = 0.0, hi = 4000.0;
  for (var i = 0; i < 60; i++) {
    final mid = (lo + hi) / 2;
    final exp = ratings.fold(0.0, (s, p) => s + expectedScore(mid, p));
    if (exp < score) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return ((lo + hi) / 2).round();
}

/// Rated puzzles: a simple Elo update, larger steps while the rating is new.
({int rating, int delta}) updatePuzzleRating({
  required int rating,
  required int puzzleRating,
  required bool solved,
  required int gamesPlayed,
}) {
  final k = gamesPlayed < 20 ? 48 : (gamesPlayed < 100 ? 32 : 20);
  final delta =
      (k * ((solved ? 1 : 0) - expectedScore(rating.toDouble(), puzzleRating)))
          .round();
  return (rating: (rating + delta).clamp(100, 3500), delta: delta);
}

enum TimedMode { rush3, rush5, storm, survival }

extension TimedModeInfo on TimedMode {
  String get title => switch (this) {
    TimedMode.rush3 => 'Rush · 3 min',
    TimedMode.rush5 => 'Rush · 5 min',
    TimedMode.storm => 'Storm',
    TimedMode.survival => 'Survival',
  };

  String get rules => switch (this) {
    TimedMode.rush3 => '3 分鐘內解越多越好，錯 3 題就結束。題目由易到難。',
    TimedMode.rush5 => '5 分鐘內解越多越好，錯 3 題就結束。題目由易到難。',
    TimedMode.storm => '3 分鐘倒數，連對有加秒獎勵，答錯扣 10 秒並中斷連擊。',
    TimedMode.survival => '不限時間，錯 3 題就結束，看你能撐到多難。',
  };

  Duration? get duration => switch (this) {
    TimedMode.rush3 => const Duration(minutes: 3),
    TimedMode.rush5 => const Duration(minutes: 5),
    TimedMode.storm => const Duration(minutes: 3),
    TimedMode.survival => null,
  };

  int? get lives => this == TimedMode.storm ? null : 3;
}

/// State of one timed session, independent of UI and wall clock.
class TimedSession {
  TimedSession(this.mode, {this.startRating = 500})
    : remaining = mode.duration ?? Duration.zero;

  final TimedMode mode;
  final int startRating;
  Duration remaining;
  final results = <({int rating, bool solved})>[];
  int combo = 0;
  int bestCombo = 0;
  int mistakes = 0;
  bool over = false;

  int get solved => results.where((r) => r.solved).length;
  int get livesLeft => mode.lives == null ? 0 : mode.lives! - mistakes;

  /// Difficulty ladder: each puzzle a bit harder than the last; Storm climbs
  /// more slowly but further.
  int targetRating() {
    final i = results.length;
    return switch (mode) {
      TimedMode.storm => startRating + 35 * i,
      TimedMode.survival => startRating + 45 * i,
      _ => startRating + 55 * i,
    };
  }

  /// Storm combo bonuses (seconds) at combo milestones.
  static int stormBonus(int combo) => switch (combo) {
    5 => 3,
    12 => 5,
    20 => 7,
    30 => 10,
    _ => combo > 30 && combo % 10 == 0 ? 10 : 0,
  };

  /// Records a finished puzzle. Returns bonus seconds (Storm).
  int record({required int rating, required bool solved}) {
    if (over) return 0;
    results.add((rating: rating, solved: solved));
    var bonus = 0;
    if (solved) {
      combo++;
      bestCombo = math.max(bestCombo, combo);
      if (mode == TimedMode.storm) {
        bonus = stormBonus(combo);
        remaining += Duration(seconds: bonus);
      }
    } else {
      combo = 0;
      mistakes++;
      if (mode == TimedMode.storm) {
        remaining -= const Duration(seconds: 10);
        if (remaining <= Duration.zero) over = true;
      }
      if (mode.lives != null && mistakes >= mode.lives!) over = true;
    }
    return bonus;
  }

  /// Advances the clock (not used in Survival).
  void tick(Duration d) {
    if (over || mode.duration == null) return;
    remaining -= d;
    if (remaining <= Duration.zero) {
      remaining = Duration.zero;
      over = true;
    }
  }

  int get performance => performanceRating(results);

  /// Highest rating among solved puzzles.
  int get highestSolved =>
      results.where((r) => r.solved).fold(0, (m, r) => math.max(m, r.rating));

  Map<String, dynamic> summaryJson(DateTime at) => {
    'mode': mode.name,
    'at': at.millisecondsSinceEpoch,
    'solved': solved,
    'tried': results.length,
    'perf': performance,
    'high': highestSolved,
    'combo': bestCombo,
  };
}
