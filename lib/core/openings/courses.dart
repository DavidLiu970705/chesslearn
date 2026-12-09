import 'package:dartchess/dartchess.dart';

import 'eco_db.dart';

enum CourseLevel {
  beginner('Beginner', '0–1200'),
  intermediate('Intermediate', '1200–1800'),
  advanced('Advanced', '1800+');

  const CourseLevel(this.label, this.eloRange);
  final String label;
  final String eloRange;
}

/// What the course is played against (for Black) or with (for White).
enum CourseGroup {
  white('White openings'),
  blackVsE4('Black vs 1.e4'),
  blackVsD4('Black vs 1.d4'),
  blackVsOther('Black vs 1.c4 / 1.Nf3');

  const CourseGroup(this.label);
  final String label;
}

enum CourseStyle {
  aggressive('Aggressive'),
  solid('Solid'),
  tricky('Tricky'),
  gambit('Gambit'),
  system('System'),
  positional('Positional');

  const CourseStyle(this.label);
  final String label;
}

/// A curated opening course: a root line plus every named variation below it.
class OpeningCourse {
  const OpeningCourse({
    required this.id,
    required this.name,
    required this.group,
    required this.level,
    required this.styles,
    required this.root,
    required this.summary,
    this.maxPlies = 18,
  });

  final String id;

  /// Opening names stay in English.
  final String name;
  final CourseGroup group;
  final CourseLevel level;
  final Set<CourseStyle> styles;

  /// SAN moves that define the course's starting position.
  final List<String> root;

  /// One-sentence description (Chinese) of the plan.
  final String summary;

  /// Variations deeper than this are trimmed.
  final int maxPlies;

  Side get side => group == CourseGroup.white ? Side.white : Side.black;

  /// Library lines that belong to this course.
  List<OpeningEntry> lines(EcoDb db) => [
    for (final e in db.entries)
      if (e.sans.length >= root.length && _startsWith(e.sans, root)) e,
  ];
}

bool _startsWith(List<String> a, List<String> p) {
  for (var i = 0; i < p.length; i++) {
    if (a[i] != p[i]) return false;
  }
  return true;
}

/// Catalogue. Levels and styles are editorial judgements.
const courses = <OpeningCourse>[
  // ---------------- White
  OpeningCourse(
    id: 'italian',
    name: 'Italian Game',
    group: CourseGroup.white,
    level: CourseLevel.beginner,
    styles: {CourseStyle.solid, CourseStyle.positional},
    root: ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4'],
    summary: '象瞄準 f7，用 c3、d4 慢慢建立中心，是最適合入門的王兵開局。',
  ),
  OpeningCourse(
    id: 'ruy',
    name: 'Ruy Lopez',
    group: CourseGroup.white,
    level: CourseLevel.advanced,
    styles: {CourseStyle.positional},
    root: ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5'],
    summary: '對 c6 馬施壓、間接攻擊 e5，長期戰略性強的經典開局。',
  ),
  OpeningCourse(
    id: 'scotch',
    name: 'Scotch Game',
    group: CourseGroup.white,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.aggressive},
    root: ['e4', 'e5', 'Nf3', 'Nc6', 'd4'],
    summary: '第三步就打開中心，子力活躍、變化明快。',
  ),
  OpeningCourse(
    id: 'vienna',
    name: 'Vienna Game',
    group: CourseGroup.white,
    level: CourseLevel.beginner,
    styles: {CourseStyle.aggressive, CourseStyle.tricky},
    root: ['e4', 'e5', 'Nc3'],
    summary: '先出后翼馬保留 f4 衝擊，常帶來快速的王翼攻勢。',
  ),
  OpeningCourse(
    id: 'kings-gambit',
    name: "King's Gambit",
    group: CourseGroup.white,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.gambit, CourseStyle.aggressive},
    root: ['e4', 'e5', 'f4'],
    summary: '犧牲 f 兵換取中心與 f 線攻勢，浪漫時期的代表作。',
  ),
  OpeningCourse(
    id: 'evans',
    name: 'Evans Gambit',
    group: CourseGroup.white,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.gambit, CourseStyle.tricky},
    root: ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Bc5', 'b4'],
    summary: '在義大利開局中棄 b 兵，換取 c3、d4 的快速中心。',
  ),
  OpeningCourse(
    id: 'smith-morra',
    name: 'Smith-Morra Gambit',
    group: CourseGroup.white,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.gambit, CourseStyle.tricky},
    root: ['e4', 'c5', 'd4', 'cxd4', 'c3'],
    summary: '對付西西里的棄兵，換來開放的 c、d 線與快速出子。',
  ),
  OpeningCourse(
    id: 'queens-gambit',
    name: "Queen's Gambit",
    group: CourseGroup.white,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.positional, CourseStyle.solid},
    root: ['d4', 'd5', 'c4'],
    summary: '用 c 兵挑戰黑方中心，后兵開局的主幹。',
  ),
  OpeningCourse(
    id: 'london',
    name: 'London System',
    group: CourseGroup.white,
    level: CourseLevel.beginner,
    styles: {CourseStyle.system, CourseStyle.solid},
    root: ['d4', 'd5', 'Bf4'],
    summary: '固定的出子套路：Bf4、e3、c3、Nf3，幾乎對什麼都能走。',
  ),
  OpeningCourse(
    id: 'catalan',
    name: 'Catalan Opening',
    group: CourseGroup.white,
    level: CourseLevel.advanced,
    styles: {CourseStyle.positional},
    root: ['d4', 'Nf6', 'c4', 'e6', 'g3'],
    summary: '長斜線上的 g2 象長期壓制后翼，細膩的戰略型開局。',
  ),
  OpeningCourse(
    id: 'english',
    name: 'English Opening',
    group: CourseGroup.white,
    level: CourseLevel.advanced,
    styles: {CourseStyle.positional},
    root: ['c4'],
    summary: '從側翼控制 d5，常形成反轉的西西里結構。',
  ),

  // ---------------- Black vs 1.e4
  OpeningCourse(
    id: 'caro-kann',
    name: 'Caro-Kann Defense',
    group: CourseGroup.blackVsE4,
    level: CourseLevel.beginner,
    styles: {CourseStyle.solid},
    root: ['e4', 'c6'],
    summary: '先走 c6 再挺 d5，結構紮實、淺色象不會被關住。',
  ),
  OpeningCourse(
    id: 'najdorf',
    name: 'Sicilian Defense: Najdorf',
    group: CourseGroup.blackVsE4,
    level: CourseLevel.advanced,
    styles: {CourseStyle.aggressive},
    root: ['e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'a6'],
    summary: '最受大師歡迎的西西里，雙方各攻一翼的高度對抗。',
  ),
  OpeningCourse(
    id: 'dragon',
    name: 'Sicilian Defense: Dragon',
    group: CourseGroup.blackVsE4,
    level: CourseLevel.advanced,
    styles: {CourseStyle.aggressive, CourseStyle.tricky},
    root: ['e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'g6'],
    summary: 'g7 象控制長斜線，常出現異側易位的對攻。',
  ),
  OpeningCourse(
    id: 'french',
    name: 'French Defense',
    group: CourseGroup.blackVsE4,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.solid, CourseStyle.positional},
    root: ['e4', 'e6'],
    summary: '用 e6–d5 兵鏈反擊中心，以 ...c5、...f6 破兵。',
  ),
  OpeningCourse(
    id: 'scandinavian',
    name: 'Scandinavian Defense',
    group: CourseGroup.blackVsE4,
    level: CourseLevel.beginner,
    styles: {CourseStyle.solid},
    root: ['e4', 'd5'],
    summary: '第一步就挑戰 e4，理論量小、局面清楚。',
  ),
  OpeningCourse(
    id: 'pirc',
    name: 'Pirc Defense',
    group: CourseGroup.blackVsE4,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.positional},
    root: ['e4', 'd6', 'd4', 'Nf6'],
    summary: '讓白方佔中心，再用側翼象與兵破壞它的超現代防禦。',
  ),
  OpeningCourse(
    id: 'petrov',
    name: 'Petrov Defense',
    group: CourseGroup.blackVsE4,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.solid},
    root: ['e4', 'e5', 'Nf3', 'Nf6'],
    summary: '對稱反擊 e4，以穩健和難以擊破著稱。',
  ),
  OpeningCourse(
    id: 'stafford',
    name: 'Stafford Gambit',
    group: CourseGroup.blackVsE4,
    level: CourseLevel.beginner,
    styles: {CourseStyle.gambit, CourseStyle.tricky},
    root: ['e4', 'e5', 'Nf3', 'Nf6', 'Nxe5', 'Nc6'],
    summary: '陷阱很多的棄兵，快棋中常讓對手措手不及（理論上不完全可靠）。',
  ),
  OpeningCourse(
    id: 'alekhine',
    name: 'Alekhine Defense',
    group: CourseGroup.blackVsE4,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.tricky},
    root: ['e4', 'Nf6'],
    summary: '引誘白兵前進，再從遠處攻擊過度伸展的中心。',
  ),

  // ---------------- Black vs 1.d4
  OpeningCourse(
    id: 'qgd',
    name: "Queen's Gambit Declined",
    group: CourseGroup.blackVsD4,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.solid, CourseStyle.positional},
    root: ['d4', 'd5', 'c4', 'e6'],
    summary: '守住 d5 的古典方案，結構穩固、計畫清楚。',
  ),
  OpeningCourse(
    id: 'slav',
    name: 'Slav Defense',
    group: CourseGroup.blackVsD4,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.solid},
    root: ['d4', 'd5', 'c4', 'c6'],
    summary: '用 c6 支撐 d5，淺色象可以先出到 f5 或 g4。',
  ),
  OpeningCourse(
    id: 'kid',
    name: "King's Indian Defense",
    group: CourseGroup.blackVsD4,
    level: CourseLevel.advanced,
    styles: {CourseStyle.aggressive},
    root: ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'Bg7'],
    summary: '讓出中心後用 ...e5、...f5 在王翼發動攻勢。',
  ),
  OpeningCourse(
    id: 'nimzo',
    name: 'Nimzo-Indian Defense',
    group: CourseGroup.blackVsD4,
    level: CourseLevel.advanced,
    styles: {CourseStyle.positional},
    root: ['d4', 'Nf6', 'c4', 'e6', 'Nc3', 'Bb4'],
    summary: '牽制 c3 馬、控制 e4，常以象換馬製造白方疊兵。',
  ),
  OpeningCourse(
    id: 'dutch',
    name: 'Dutch Defense',
    group: CourseGroup.blackVsD4,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.aggressive},
    root: ['d4', 'f5'],
    summary: '用 f5 控制 e4，準備王翼攻擊，局面不對稱。',
  ),
  OpeningCourse(
    id: 'grunfeld',
    name: 'Grünfeld Defense',
    group: CourseGroup.blackVsD4,
    level: CourseLevel.advanced,
    styles: {CourseStyle.aggressive, CourseStyle.positional},
    root: ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'd5'],
    summary: '主動交換 d5，讓白方建立大中心後再全力攻擊它。',
  ),
  OpeningCourse(
    id: 'benko',
    name: 'Benko Gambit',
    group: CourseGroup.blackVsD4,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.gambit, CourseStyle.positional},
    root: ['d4', 'Nf6', 'c4', 'c5', 'd5', 'b5'],
    summary: '棄 b 兵換取 a、b 線長期壓力，殘局也不怕。',
  ),
  OpeningCourse(
    id: 'albin',
    name: 'Albin Countergambit',
    group: CourseGroup.blackVsD4,
    level: CourseLevel.beginner,
    styles: {CourseStyle.gambit, CourseStyle.tricky},
    root: ['d4', 'd5', 'c4', 'e5'],
    summary: '以反棄兵回應后翼棄兵，有著名的 Lasker 陷阱。',
  ),

  // ---------------- Black vs flank openings
  OpeningCourse(
    id: 'vs-english',
    name: 'Reversed Sicilian (vs English)',
    group: CourseGroup.blackVsOther,
    level: CourseLevel.intermediate,
    styles: {CourseStyle.solid},
    root: ['c4', 'e5'],
    summary: '用 ...e5 應對英國式，等於執黑下一個多一步的西西里。',
  ),
];
