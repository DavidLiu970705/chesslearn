/// Goal-based opening categories.
///
/// The library has no official "goal" labels, so these are rule-of-thumb
/// classifications derived from the opening's name and first moves. They are a
/// starting point; users can add their own tags to any line in their repertoire.
enum OpeningCategory {
  // By first move
  kingsPawn("King's Pawn (1.e4)", '第一步 e4', CategoryGroup.firstMove),
  queensPawn("Queen's Pawn (1.d4)", '第一步 d4', CategoryGroup.firstMove),
  english('English (1.c4)', '第一步 c4', CategoryGroup.firstMove),
  reti('Réti (1.Nf3)', '第一步 Nf3', CategoryGroup.firstMove),
  otherFirst('Other first moves', 'b3、g3、f4 等', CategoryGroup.firstMove),

  // By symmetry
  symmetrical(
    'Symmetrical',
    '黑方照抄白方：1.e4 e5、1.d4 d5、1.c4 c5',
    CategoryGroup.structure,
  ),
  asymmetrical('Asymmetrical', '黑方用不同兵回應，局面失衡、雙方各有目標', CategoryGroup.structure),

  // By plan / goal
  classicalCenter('Classical centre', '直接用兵佔領中心', CategoryGroup.goal),
  hypermodern('Hypermodern', '先讓對方佔中心，再用側翼象與兵攻擊它', CategoryGroup.goal),
  pawnWall(
    'Systems & pawn walls',
    '固定兵型、走法套路化，例如倫敦、石牆、王翼印度攻擊',
    CategoryGroup.goal,
  ),
  gambit('Gambits', '犧牲兵換取發展速度或攻勢', CategoryGroup.goal),
  solid('Solid', '結構紮實、不易速敗', CategoryGroup.goal),
  sharp('Sharp', '雙方易形成異側易位、互相進攻', CategoryGroup.goal);

  const OpeningCategory(this.label, this.description, this.group);

  final String label;
  final String description;
  final CategoryGroup group;
}

enum CategoryGroup {
  firstMove('First move'),
  structure('Symmetry'),
  goal('Plan');

  const CategoryGroup(this.label);
  final String label;
}

const _hypermodern = [
  "King's Indian",
  "Queen's Indian",
  'Nimzo-Indian',
  'Grunfeld',
  'Grünfeld',
  'Bogo-Indian',
  'Old Indian',
  'Pirc',
  'Modern Defense',
  'Alekhine',
  'Benoni',
  'Benko',
  'Catalan',
  'Reti',
  'Réti',
  'English',
  'Nimzowitsch',
];

const _pawnWall = [
  'London System',
  'Colle',
  'Stonewall',
  'Torre Attack',
  "King's Indian Attack",
  'Jobava',
  'Zukertort',
  'Hippopotamus',
  'Dutch Defense: Stonewall',
];

const _solid = [
  'Caro-Kann',
  'French Defense',
  'Slav Defense',
  "Queen's Gambit Declined",
  'Petrov',
  'Russian Game',
  'Berlin',
  'Philidor',
  "Queen's Indian",
  'Semi-Slav',
];

const _sharp = [
  'Sicilian Defense: Najdorf',
  'Sicilian Defense: Dragon',
  'Sicilian Defense: Sveshnikov',
  'Sicilian Defense: Accelerated Dragon',
  "King's Gambit",
  'Evans Gambit',
  'Fried Liver',
  'Traxler',
  'Benko',
  'Dutch',
  "King's Indian Defense",
  'Grunfeld',
  'Botvinnik',
  'Marshall Attack',
];

const _classical = [
  'Italian',
  'Ruy Lopez',
  'Spanish',
  'Scotch',
  'Four Knights',
  'Three Knights',
  "Queen's Gambit",
  'Slav',
  'Giuoco',
  'Vienna',
  "Bishop's Opening",
  'French Defense',
  'Caro-Kann',
  'Tarrasch',
  'Center Game',
  'Danish',
];

bool _any(String name, List<String> keys) =>
    keys.any((k) => name.toLowerCase().contains(k.toLowerCase()));

Set<OpeningCategory> categorize(String name, List<String> sans) {
  final c = <OpeningCategory>{};
  final first = sans.isEmpty ? '' : sans.first;
  switch (first) {
    case 'e4':
      c.add(OpeningCategory.kingsPawn);
    case 'd4':
      c.add(OpeningCategory.queensPawn);
    case 'c4':
      c.add(OpeningCategory.english);
    case 'Nf3':
      c.add(OpeningCategory.reti);
    default:
      c.add(OpeningCategory.otherFirst);
  }
  if (sans.length >= 2) {
    final mirror = {
      'e4': 'e5',
      'd4': 'd5',
      'c4': 'c5',
      'Nf3': 'Nf6',
      'f4': 'f5',
      'g3': 'g6',
      'b3': 'b6',
    };
    c.add(
      mirror[sans[0]] == sans[1]
          ? OpeningCategory.symmetrical
          : OpeningCategory.asymmetrical,
    );
  }
  if (name.contains('Gambit') && !name.contains("Queen's Gambit Declined")) {
    // "Queen's Gambit" is not a true gambit (the pawn is usually regained),
    // but keep the accepted lines and real gambits.
    if (!name.startsWith("Queen's Gambit") ||
        name.contains('Accepted') ||
        name.contains('Albin') ||
        name.contains('Gambit:')) {
      c.add(OpeningCategory.gambit);
    }
  }
  if (_any(name, _pawnWall)) c.add(OpeningCategory.pawnWall);
  if (_any(name, _hypermodern)) {
    c.add(OpeningCategory.hypermodern);
  } else if (_any(name, _classical) ||
      (sans.length >= 2 && (sans[0] == 'e4' && sans[1] == 'e5'))) {
    c.add(OpeningCategory.classicalCenter);
  }
  if (_any(name, _solid)) c.add(OpeningCategory.solid);
  if (_any(name, _sharp) || c.contains(OpeningCategory.gambit)) {
    c.add(OpeningCategory.sharp);
  }
  return c;
}
