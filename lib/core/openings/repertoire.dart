import 'package:dartchess/dartchess.dart';

/// A line the user wants to learn: from the library, from their own games,
/// or invented by them (custom openings / gambits).
class RepertoireLine {
  RepertoireLine({
    required this.id,
    required this.name,
    required this.side,
    required this.sans,
    this.tags = const {},
    this.note = '',
    this.isCustom = false,
    DateTime? due,
    this.intervalDays = 0,
    this.ease = 2.5,
    this.reps = 0,
    this.lapses = 0,
  }) : due = due ?? DateTime.fromMillisecondsSinceEpoch(0);

  final String id;
  String name;

  /// The side the user plays in this line.
  final Side side;
  List<String> sans;

  /// Free tags: built-in category names or the user's own course names.
  Set<String> tags;
  String note;

  /// True for openings/gambits the user created themselves.
  bool isCustom;

  // Spaced-repetition state (simplified SM-2).
  DateTime due;
  double intervalDays;
  double ease;
  int reps;
  int lapses;

  bool isDue(DateTime now) => !due.isAfter(now);

  /// Updates the schedule after a drill. [mistakes] = wrong moves in the run.
  void review({required int mistakes, DateTime? now}) {
    final t = now ?? DateTime.now();
    if (mistakes == 0) {
      reps++;
      intervalDays = switch (reps) {
        1 => 1,
        2 => 3,
        _ => (intervalDays * ease).clamp(1, 365).toDouble(),
      };
      ease = (ease + 0.1).clamp(1.3, 3.0);
    } else {
      lapses++;
      reps = 0;
      intervalDays = 0;
      ease = (ease - 0.2 * mistakes).clamp(1.3, 3.0);
    }
    due = intervalDays == 0
        ? t.add(const Duration(minutes: 10))
        : t.add(Duration(minutes: (intervalDays * 24 * 60).round()));
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'side': side.name,
    'sans': sans,
    'tags': tags.toList(),
    'note': note,
    'custom': isCustom,
    'due': due.millisecondsSinceEpoch,
    'iv': intervalDays,
    'ease': ease,
    'reps': reps,
    'lapses': lapses,
  };

  factory RepertoireLine.fromJson(Map<String, dynamic> j) => RepertoireLine(
    id: j['id'] as String,
    name: j['name'] as String,
    side: Side.values.byName(j['side'] as String),
    sans: (j['sans'] as List).cast<String>(),
    tags: (j['tags'] as List).cast<String>().toSet(),
    note: (j['note'] ?? '') as String,
    isCustom: (j['custom'] ?? false) as bool,
    due: DateTime.fromMillisecondsSinceEpoch(j['due'] as int),
    intervalDays: (j['iv'] as num).toDouble(),
    ease: (j['ease'] as num).toDouble(),
    reps: j['reps'] as int,
    lapses: j['lapses'] as int,
  );
}

/// Drill session: the app plays the opponent's moves, the user must find theirs.
class DrillSession {
  DrillSession(this.line);

  final RepertoireLine line;
  int ply = 0; // number of moves already played
  int mistakes = 0;

  bool get finished => ply >= line.sans.length;

  /// Whether it is the user's turn at the current ply.
  bool get userToMove =>
      !finished && (ply.isEven ? Side.white : Side.black) == line.side;

  String? get expected => finished ? null : line.sans[ply];

  /// Returns true if [san] is the expected move (and advances).
  bool tryMove(String san) {
    if (san == expected) {
      ply++;
      return true;
    }
    mistakes++;
    return false;
  }

  /// Plays the opponent's move; returns it.
  String? autoPlay() {
    if (finished || userToMove) return null;
    return line.sans[ply++];
  }
}
