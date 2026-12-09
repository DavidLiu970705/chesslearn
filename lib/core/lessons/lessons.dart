import 'package:dartchess/dartchess.dart';

import '../chess_utils.dart';

enum LessonSection { middlegame, endgame }

/// One screen of a lesson: a position, an explanation, optional arrows, and
/// optionally a move the learner has to find.
class LessonStep {
  const LessonStep({
    this.fen,
    this.sans,
    required this.text,
    this.arrows = const [],
    this.task,
    this.taskDone,
  }) : assert(fen != null || sans != null);

  /// Either a FEN, or SAN moves from the initial position.
  final String? fen;
  final List<String>? sans;
  final String text;

  /// Arrows as UCI-like pairs, e.g. 'd4d5'.
  final List<String> arrows;

  /// Accepted answers (UCI). Null = just read and continue.
  final List<String>? task;

  /// Shown after the right move.
  final String? taskDone;

  Position get position {
    if (fen != null) return Chess.fromSetup(Setup.parseFen(fen!));
    final m = replaySan(sans!);
    return m.isEmpty ? Chess.initial : m.last.after;
  }

  Move? get lastMove {
    if (sans == null || sans!.isEmpty) return null;
    final m = replaySan(sans!);
    return m.isEmpty ? null : Move.parse(m.last.uci);
  }
}

enum PracticeGoal { win, draw }

/// Play the position out against Stockfish.
class Practice {
  const Practice({
    required this.fen,
    required this.goal,
    required this.text,
    this.moveLimit,
    this.side,
  });
  final String fen;
  final PracticeGoal goal;
  final String text;

  /// For draw goals: hold this many moves to pass.
  final int? moveLimit;

  /// Side the learner plays; defaults to the side to move.
  final Side? side;

  Side get userSide => side ?? Chess.fromSetup(Setup.parseFen(fen)).turn;
}

class Lesson {
  const Lesson({
    required this.id,
    required this.title,
    required this.summary,
    required this.section,
    required this.level,
    required this.steps,
    this.practice,
    this.puzzleTheme,
  });

  final String id;

  /// Concept names stay in English.
  final String title;
  final String summary;
  final LessonSection section;
  final String level; // Beginner / Intermediate / Advanced
  final List<LessonStep> steps;
  final Practice? practice;

  /// Lichess theme to practise afterwards.
  final String? puzzleTheme;
}

List<String> _s(String moves) => moves.split(' ');

/// All positions and claims here are checked against Stockfish by
/// `test/lessons_test.dart`.
final lessons = <Lesson>[
  // ------------------------------------------------------------- Endgame
  Lesson(
    id: 'king-pawn-key',
    title: 'King on the 6th',
    summary: '王兵殘局第一條規則：王站到兵前面的第六橫列，就一定贏。',
    section: LessonSection.endgame,
    level: 'Beginner',
    puzzleTheme: 'pawnEndgame',
    steps: const [
      LessonStep(
        fen: '4k3/8/4K3/4P3/8/8/8/8 w - - 0 1',
        text: '白王在 e6、兵在 e5，黑王守在 e8。白王已經站在兵前面的第六橫列（e6 是這個兵的「關鍵格」之一），不論輪到誰走，白方都能贏。',
        arrows: ['e6d6', 'e6f6'],
      ),
      LessonStep(
        fen: '4k3/8/4K3/4P3/8/8/8/8 w - - 0 1',
        text: '試試看：白先走。王往旁邊站（d6 或 f6），讓兵後面的路打開，黑王只能退到旁邊。',
        task: ['e6d6', 'e6f6'],
        taskDone: '對！白王讓出 e6 前進的路，同時看住 e7、d7（或 f7），兵就能一路走到底。',
      ),
    ],
    practice: Practice(
      fen: '4k3/8/4K3/4P3/8/8/8/8 w - - 0 1',
      goal: PracticeGoal.win,
      text: '把兵送到底線升后，再將死黑王。',
    ),
  ),
  Lesson(
    id: 'opposition',
    title: 'Opposition',
    summary: '兩王面對面、中間隔一格時，「不用走的那一方」佔有 opposition。',
    section: LessonSection.endgame,
    level: 'Beginner',
    puzzleTheme: 'pawnEndgame',
    steps: const [
      LessonStep(
        fen: '8/8/4k3/8/4K3/4P3/8/8 w - - 0 1',
        text: '白 Ke4、兵 e3，黑 Ke6。兩王在同一直線上隔一格對望。現在輪到白走，黑方佔有 opposition：白王怎麼走都會讓黑王找到擋路的格子，結果是和棋。',
        arrows: ['e6e4'],
      ),
      LessonStep(
        fen: '8/8/4k3/8/4K3/4P3/8/8 b - - 0 1',
        text:
            '同樣的局面，但輪到黑走。這次白方佔有 opposition：黑王被迫讓開，白王就能前進到第五、第六橫列，白方贏。差別只在誰走棋！',
        arrows: ['e4d5', 'e4f5'],
      ),
      LessonStep(
        fen: '8/8/4k3/8/4K3/4P3/8/8 b - - 0 1',
        text: '練習：當黑方，走一步讓白王「繞過去」。看看黑王往哪邊，白王就往另一邊前進。（任何一步都可以，按下一步看結果）',
      ),
    ],
    practice: Practice(
      fen: '8/8/4k3/8/4K3/4P3/8/8 w - - 0 1',
      goal: PracticeGoal.draw,
      moveLimit: 20,
      side: Side.black,
      text: '你執黑，白方先走。保持 opposition，守住和棋 20 步。',
    ),
  ),
  Lesson(
    id: 'square-rule',
    title: 'Rule of the Square',
    summary: '不用算步數：王能不能追上通路兵，看它在不在「兵的方塊」裡。',
    section: LessonSection.endgame,
    level: 'Beginner',
    puzzleTheme: 'advancedPawn',
    steps: const [
      LessonStep(
        fen: '7k/8/8/p7/8/8/8/4K3 w - - 0 1',
        text: '黑兵 a5 要走 4 步升變。從兵畫一個正方形到底線：a5–e5–e1–a1。輪到白走時，白王只要能一步走進這個方塊，就追得上。Ke1 走 Kd2 就進去了，和棋。',
        arrows: ['a5a1', 'a5e5', 'e1d2'],
      ),
      LessonStep(
        fen: '7k/8/8/p7/8/8/8/6K1 w - - 0 1',
        text: '白王在 g1，一步最多走到 f 線，進不了 a5–e1 的方塊，兵就會升變，黑方贏。',
        arrows: ['a5a1', 'g1f2'],
      ),
      LessonStep(
        fen: '7k/8/8/p7/8/8/8/4K3 w - - 0 1',
        text: '輪到你：白王走進方塊，追上 a 兵。',
        task: ['e1d2', 'e1d1', 'e1e2'],
        taskDone: '對！王一進入方塊，就能在兵升變前抓到它。',
      ),
    ],
  ),
  Lesson(
    id: 'lucena',
    title: 'Lucena Position',
    summary: '車兵殘局最重要的贏棋局面：用「搭橋」擋住對方的車將軍。',
    section: LessonSection.endgame,
    level: 'Intermediate',
    puzzleTheme: 'rookEndgame',
    steps: const [
      LessonStep(
        fen: '1K1k4/1P6/8/8/8/8/r7/2R5 w - - 0 1',
        text: '白王躲在 b8，兵在 b7 等著升變。白車先 Rd1+ 把黑王趕遠一點（切斷它），再把車放到第四橫列「搭橋」：之後白王走出來被車將軍時，就用車擋住。',
        arrows: ['c1d1', 'd1d4'],
      ),
      LessonStep(
        fen: '1K1k4/1P6/8/8/8/8/r7/2R5 w - - 0 1',
        text: '輪到你：用車把黑王從 b 兵附近趕開。',
        task: ['c1d1'],
        taskDone: 'Rd1+！黑王只能往 e 線退，接下來 Rd4 搭橋，白王走 c7–c6–c5，車將軍時就用 d4 的車擋。',
      ),
    ],
    practice: Practice(
      fen: '1K1k4/1P6/8/8/8/8/r7/2R5 w - - 0 1',
      goal: PracticeGoal.win,
      text: '用搭橋法把兵升變，贏下這盤。',
    ),
  ),
  Lesson(
    id: 'philidor',
    title: 'Philidor Position',
    summary: '少一個兵的車兵殘局，用「第三橫列防守」守和。',
    section: LessonSection.endgame,
    level: 'Intermediate',
    puzzleTheme: 'rookEndgame',
    steps: const [
      LessonStep(
        fen: '3k4/8/r7/3PK3/8/8/8/7R b - - 0 1',
        text: '黑王守在升變格 d8，黑車放在第六橫列（從黑方看是第三橫列），不讓白王走到第六橫列。只要白兵還沒走到 d6，車就留在這一排。',
        arrows: ['a6g6'],
      ),
      LessonStep(
        fen: '3k4/8/r7/3PK3/8/8/8/7R b - - 0 1',
        text: '一旦白兵推到 d6，白王就沒有地方躲了：黑車立刻退到底線，從後面一路將軍。白王無法靠近，和棋。',
        arrows: ['a6a1'],
      ),
    ],
    practice: Practice(
      fen: '3k4/8/r7/3PK3/8/8/8/7R b - - 0 1',
      goal: PracticeGoal.draw,
      moveLimit: 30,
      text: '你執黑，用 Philidor 防守守住 30 步。',
    ),
  ),
  Lesson(
    id: 'rook-mate',
    title: 'Rook Checkmate',
    summary: '王車殺單王：用車切出「盒子」，一步步縮小。',
    section: LessonSection.endgame,
    level: 'Beginner',
    puzzleTheme: 'mateIn2',
    steps: const [
      LessonStep(
        fen: '8/8/8/4k3/8/8/8/R3K3 w - - 0 1',
        text: '先用車切出一條線把黑王關在一邊（例如 Rd1 關住 d 線），再讓自己的王靠近。王和車配合，每次讓盒子縮一格，最後把黑王逼到邊線將死。',
        arrows: ['a1d1'],
      ),
    ],
    practice: Practice(
      fen: '8/8/8/4k3/8/8/8/R3K3 w - - 0 1',
      goal: PracticeGoal.win,
      text: '50 步內將死黑王。',
    ),
  ),
  Lesson(
    id: 'bn-mate',
    title: 'Bishop and Knight Checkmate',
    summary: '最難的基本殺法：只能在和象同色的角落將死。',
    section: LessonSection.endgame,
    level: 'Advanced',
    steps: const [
      LessonStep(
        fen: '8/8/8/4k3/8/8/8/2B1KN2 w - - 0 1',
        text: '白方是黑格象，所以要把黑王趕到黑格角落（a1 或 h8）才能將死。步驟：1) 王、象、馬集中到中央；2) 把黑王趕到邊線；3) 用「W 型」走馬法把它從白格角推向黑格角。',
        arrows: ['e1d2', 'f1d2'],
      ),
    ],
    practice: Practice(
      fen: '8/8/8/4k3/8/8/8/2B1KN2 w - - 0 1',
      goal: PracticeGoal.win,
      text: '在 50 步內將死。很難，慢慢來！',
    ),
  ),

  // ---------------------------------------------------------- Middlegame
  Lesson(
    id: 'iqp',
    title: 'Isolated Queen Pawn',
    summary: '孤立 d 兵：擁有它的一方要進攻，對手要封鎖。',
    section: LessonSection.middlegame,
    level: 'Intermediate',
    puzzleTheme: 'kingsideAttack',
    steps: [
      LessonStep(
        sans: _s(
          'e4 c6 d4 d5 exd5 cxd5 c4 Nf6 Nc3 e6 Nf3 Be7 cxd5 Nxd5 Bd3 Nc6 O-O O-O Re1 Bf6',
        ),
        text: '白方的 d4 兵兩旁沒有 c、e 兵支援，是「孤兵」。它是弱點，但也帶來空間和 e5、c5 兩個好格子給白馬。',
        arrows: ['f3e5'],
      ),
      LessonStep(
        sans: _s(
          'e4 c6 d4 d5 exd5 cxd5 c4 Nf6 Nc3 e6 Nf3 Be7 cxd5 Nxd5 Bd3 Nc6 O-O O-O Re1 Bf6',
        ),
        text: '擁有孤兵的一方要趁子力還多時主動進攻：象瞄準王翼、車上 e 線、時機成熟時衝 d4–d5 打開局面。',
        arrows: ['d3h7', 'd4d5'],
      ),
      LessonStep(
        sans: _s(
          'e4 c6 d4 d5 exd5 cxd5 c4 Nf6 Nc3 e6 Nf3 Be7 cxd5 Nxd5 Bd3 Nc6 O-O O-O Re1 Bf6',
        ),
        text: '防守方的計畫：牢牢佔住 d5（孤兵前面的格子，用馬封鎖最理想）、多換子進入殘局，孤兵在殘局裡只是個弱點。',
        arrows: ['d5d4'],
      ),
    ],
  ),
  Lesson(
    id: 'carlsbad',
    title: 'Carlsbad Structure',
    summary: '后翼棄兵交換變例的兵型：白方的經典計畫是 Minority Attack。',
    section: LessonSection.middlegame,
    level: 'Advanced',
    steps: [
      LessonStep(
        sans: _s(
          'd4 d5 c4 e6 Nc3 Nf6 cxd5 exd5 Bg5 Be7 e3 c6 Qc2 Nbd7 Bd3 O-O Nge2 Re8 O-O Nf8',
        ),
        text: '白方后翼只有 a、b 兩個兵，黑方有 a、b、c 三個。Minority Attack：用少數的兵衝 b4–b5，換掉黑方的 c6 兵，在 c 線上留下弱點。',
        arrows: ['b2b4', 'b4b5'],
      ),
      LessonStep(
        sans: _s(
          'd4 d5 c4 e6 Nc3 Nf6 cxd5 exd5 Bg5 Be7 e3 c6 Qc2 Nbd7 Bd3 O-O Nge2 Re8 O-O Nf8',
        ),
        text:
            '黑方通常反過來在王翼找機會：馬調到 g6、e4，或用 ...Ne4 換子減輕壓力。另一個白方計畫是 f3 加 e4，在中心推進。',
        arrows: ['f8g6', 'f2f3'],
      ),
    ],
  ),
  Lesson(
    id: 'outpost',
    title: 'Knight Outpost',
    summary: '對方兵永遠趕不走的格子，就是馬最好的家。',
    section: LessonSection.middlegame,
    level: 'Intermediate',
    steps: [
      LessonStep(
        sans: _s(
          'e4 c5 Nf3 Nc6 d4 cxd4 Nxd4 Nf6 Nc3 e5 Ndb5 d6 Bg5 a6 Na3 b5 Bxf6 gxf6',
        ),
        text: '黑方走了 ...e5 和 ...d6，d5 格再也不可能被黑兵攻擊，而且白方剛剛換掉了能守 d5 的 f6 馬。',
        arrows: ['c3d5'],
      ),
      LessonStep(
        sans: _s(
          'e4 c5 Nf3 Nc6 d4 cxd4 Nxd4 Nf6 Nc3 e5 Ndb5 d6 Bg5 a6 Na3 b5 Bxf6 gxf6',
        ),
        text: '輪到你：把馬放到最強的格子。',
        task: ['c3d5'],
        taskDone: 'Nd5！這匹馬控制 c7、e7、f6、b6，黑方很難趕走它，只能用象來換。',
      ),
    ],
  ),
  Lesson(
    id: 'bad-bishop',
    title: 'Good and Bad Bishops',
    summary: '自己的兵擋在象的顏色上，象就變成「壞象」。',
    section: LessonSection.middlegame,
    level: 'Beginner',
    steps: [
      LessonStep(
        sans: _s('e4 e6 d4 d5 e5 c5 c3 Nc6 Nf3 Qb6 a3'),
        text: '法蘭西防禦推進變例：黑方的 e6、d5 兵都在白格上，c8 的白格象被自己的兵關住，是典型的壞象。',
        arrows: ['c8e6'],
      ),
      LessonStep(
        sans: _s('e4 e6 d4 d5 e5 c5 c3 Nc6 Nf3 Qb6 a3'),
        text: '黑方的對策：攻擊白方兵鏈的底部 d4（...c5、...Qb6、...Nc6 全部瞄準 d4），之後用 ...f6 打開局面，或把壞象經 d7 調到 b5 換掉。',
        arrows: ['b6d4', 'c6d4', 'f7f6'],
      ),
    ],
  ),
  Lesson(
    id: 'opposite-castling',
    title: 'Opposite-side Castling',
    summary: '雙方往不同邊易位時，誰先打開對方王前的線，誰就贏。',
    section: LessonSection.middlegame,
    level: 'Advanced',
    puzzleTheme: 'kingsideAttack',
    steps: [
      LessonStep(
        sans: _s(
          'e4 c5 Nf3 d6 d4 cxd4 Nxd4 Nf6 Nc3 g6 Be3 Bg7 f3 O-O Qd2 Nc6 Bc4 Bd7 O-O-O Rc8 Bb3 Ne5',
        ),
        text: '南斯拉夫攻擊：白王在后翼，黑王在王翼。白方用 h4–h5 衝兵打開 h 線，配合 Bh6 換掉黑方守王的 g7 象。黑方則在 c 線反擊白王。',
        arrows: ['h2h4', 'h4h5', 'e3h6'],
      ),
      LessonStep(
        sans: _s(
          'e4 c5 Nf3 d6 d4 cxd4 Nxd4 Nf6 Nc3 g6 Be3 Bg7 f3 O-O Qd2 Nc6 Bc4 Bd7 O-O-O Rc8 Bb3 Ne5',
        ),
        text: '輪到你：白方下一步走什麼？先讓王更安全，或直接開始衝兵都可以。',
        task: ['c1b1', 'h2h4'],
        taskDone: '對！Kb1 先把王移出 c 線的危險，h4 則是立刻開始攻擊——這兩步都是大師常用的選擇。',
      ),
    ],
  ),
];
