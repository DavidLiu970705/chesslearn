import 'package:dartchess/dartchess.dart';

import '../chess_utils.dart';

/// Filter dimensions for the opening library.

enum FirstMove {
  e4('1.e4 王兵'),
  d4('1.d4 后兵'),
  c4('1.c4 英國式'),
  nf3('1.Nf3 列蒂'),
  other('其他第一步');

  const FirstMove(this.label);
  final String label;

  static FirstMove of(String? san) => switch (san) {
    'e4' => e4,
    'd4' => d4,
    'c4' => c4,
    'Nf3' => nf3,
    _ => other,
  };
}

/// The classical division by the first move pair.
enum Structure {
  open('開放', '1.e4 e5：中心兵容易互換，子力活躍、戰術多'),
  semiOpen('半開放', '1.e4 黑方不走 e5：不對稱，黑方常在側翼反擊'),
  closed('封閉', '1.d4 d5：兵鏈鎖住中心，重視調動與結構'),
  semiClosed('半封閉', '1.d4 黑方不走 d5：多為印度體系，先控制再反擊'),
  flank('側翼', '從側翼（c4、Nf3、f4、b3…）間接控制中心');

  const Structure(this.label, this.hint);
  final String label;
  final String hint;
}

enum Symmetry {
  symmetric('對稱', '黑方照著白方第一步回應，例如 1.e4 e5、1.d4 d5'),
  asymmetric('不對稱', '黑方用不同的兵或子回應，局面一開始就失衡');

  const Symmetry(this.label, this.hint);
  final String label;
  final String hint;
}

enum Style {
  dynamic('動態', '重視子力活躍、主動與時間，常願意接受結構弱點'),
  positional('局面型', '重視兵型、要點與長期計畫，慢慢累積優勢');

  const Style(this.label, this.hint);
  final String label;
  final String hint;
}

enum Risk {
  aggressive('激進', '局面尖銳、雙方互攻，輸贏都快'),
  solid('穩健', '結構紮實、不容易速敗');

  const Risk(this.label, this.hint);
  final String label;
  final String hint;
}

enum Level {
  beginner('入門', '概念清楚、背誦量少'),
  intermediate('進階', '需要熟悉幾條主要變化'),
  advanced('高階', '理論龐大、要記很多變化');

  const Level(this.label, this.hint);
  final String label;
  final String hint;
}

enum Trait {
  gambit('棄兵', '一開始就犧牲兵，換取出子速度或攻勢'),
  system('套路系統', '不論對方怎麼走，大致都擺同一套陣型'),
  trappy('陷阱多', '對手常見的自然走法就會掉進陷阱');

  const Trait(this.label, this.hint);
  final String label;
  final String hint;
}

/// Tags that follow from the moves alone.
class OpeningTags {
  const OpeningTags({
    required this.firstMove,
    required this.structure,
    this.symmetry,
  });

  final FirstMove firstMove;
  final Structure structure;

  /// Null when the line does not include Black's first move.
  final Symmetry? symmetry;

  static const _mirror = {
    'e4': 'e5',
    'd4': 'd5',
    'c4': 'c5',
    'Nf3': 'Nf6',
    'f4': 'f5',
    'g3': 'g6',
    'b3': 'b6',
    'Nc3': 'Nc6',
    'b4': 'b5',
    'e3': 'e6',
    'd3': 'd6',
    'c3': 'c6',
    'g4': 'g5',
  };

  factory OpeningTags.derive(List<String> sans) {
    final w = sans.isEmpty ? null : sans[0];
    final b = sans.length < 2 ? null : sans[1];
    final first = FirstMove.of(w);
    final Structure s;
    if (w == 'e4') {
      s = b == null || b == 'e5' ? Structure.open : Structure.semiOpen;
    } else if (w == 'd4') {
      s = b == null || b == 'd5' ? Structure.closed : Structure.semiClosed;
    } else {
      s = Structure.flank;
    }
    return OpeningTags(
      firstMove: first,
      structure: s,
      symmetry: b == null
          ? null
          : (_mirror[w] == b ? Symmetry.symmetric : Symmetry.asymmetric),
    );
  }
}

/// A curated opening: what it is called, who chooses it, what kind of game it
/// leads to and what to aim for. The moves themselves come from the library.
class OpeningInfo {
  const OpeningInfo({
    required this.id,
    required this.zh,
    required this.en,
    required this.line,
    required this.side,
    required this.style,
    required this.risk,
    required this.level,
    required this.idea,
    this.plans = const [],
    this.traits = const {},
    this.prefixes = const [],
    this.structure,
  });

  final String id;
  final String zh;
  final String en;

  /// Defining moves, e.g. '1. e4 e5 2. Nf3 Nc6 3. Bc4'.
  final String line;

  /// The side that chooses this opening (and learns it).
  final Side side;
  final Style style;
  final Risk risk;
  final Level level;
  final Set<Trait> traits;

  /// One or two sentences on what the opening is about.
  final String idea;

  /// Typical plans and things to remember.
  final List<String> plans;

  /// Library names that belong here even when reached by another move order.
  final List<String> prefixes;

  /// Overrides the structure derived from [line].
  final Structure? structure;

  List<String> get sans => sanTokensFromPgn(line);

  OpeningTags get tags {
    final d = OpeningTags.derive(sans);
    if (structure == null) return d;
    return OpeningTags(
      firstMove: d.firstMove,
      structure: structure!,
      symmetry: d.symmetry,
    );
  }
}

const _w = Side.white;
const _b = Side.black;

/// The curated catalogue. Descriptions are short on purpose: the board and the
/// tree carry the details.
const catalog = <OpeningInfo>[
  // ---------------------------------------------------------------- 1.e4 e5
  OpeningInfo(
    id: 'italian',
    zh: '義大利開局',
    en: 'Italian Game',
    line: '1. e4 e5 2. Nf3 Nc6 3. Bc4',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    idea: '白格象出到 c4，瞄準黑方最弱的 f7 格；快速出子、早點易位，再用 c3、d4 爭奪中心。',
    plans: ['c3 加 d4 建立兵中心', '慢速的 d3 體系重視調動，從王翼慢慢施壓', '隨時留意 f7 和 Ng5 的戰術'],
    prefixes: ['Italian Game'],
  ),
  OpeningInfo(
    id: 'evans',
    zh: '伊文斯棄兵',
    en: 'Evans Gambit',
    line: '1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. b4',
    side: _w,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    traits: {Trait.gambit},
    idea: '棄掉 b 兵把黑象引開，換來 c3、d4 一口氣佔領中心，以及出子速度的領先。',
    plans: ['吃兵後立刻 c3、d4', '象和后一起瞄準 f7', '黑王留在中間時打開中心'],
    prefixes: ['Italian Game: Evans Gambit'],
  ),
  OpeningInfo(
    id: 'two-knights',
    zh: '雙馬防禦',
    en: 'Two Knights Defense',
    line: '1. e4 e5 2. Nf3 Nc6 3. Bc4 Nf6',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    traits: {Trait.trappy},
    idea: '黑方不走 Bc5，而是直接反擊 e4。白方若用 Ng5 攻 f7，雙方會進入非常尖銳的戰術局面。',
    plans: [
      '4.Ng5 d5 5.exd5 之後走 Na5，別走 Nxd5（炸肝攻擊）',
      '4.d4 時用 exd4 打開中心',
      '比白方先發動反擊',
    ],
    prefixes: ['Italian Game: Two Knights Defense'],
  ),
  OpeningInfo(
    id: 'ruy-lopez',
    zh: '西班牙開局',
    en: 'Ruy Lopez',
    line: '1. e4 e5 2. Nf3 Nc6 3. Bb5',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.advanced,
    idea: '象攻擊保護 e5 的馬，對黑方中心施加長期壓力。理論極深，是頂尖棋手最常用的開局之一。',
    plans: ['c3 加 d4 的經典中心', '馬經 d2、f1 繞到 g3 或 e3', '黑方常用 a6、b5 逼象表態'],
    prefixes: ['Ruy Lopez'],
  ),
  OpeningInfo(
    id: 'scotch',
    zh: '蘇格蘭開局',
    en: 'Scotch Game',
    line: '1. e4 e5 2. Nf3 Nc6 3. d4',
    side: _w,
    style: Style.dynamic,
    risk: Risk.solid,
    level: Level.beginner,
    idea: '第三步就用 d4 打開中心，換兵之後局面開放、出子快，計畫清楚，背誦量比西班牙開局少很多。',
    plans: ['用馬在 d4 集中控制中心', '快速出子並易位', '黑方常用 Bc5 或 Nf6 反擊'],
    prefixes: ['Scotch Game'],
  ),
  OpeningInfo(
    id: 'four-knights',
    zh: '四馬開局',
    en: 'Four Knights Game',
    line: '1. e4 e5 2. Nf3 Nc6 3. Nc3 Nf6',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    idea: '雙方四隻馬都出到最自然的位置，局面對稱、平穩，很適合練習出子原則。',
    plans: ['4.Bb5 走西班牙式的四馬', '4.d4 走蘇格蘭式的四馬', '注意 Nxe5 的叉子戰術'],
    prefixes: ['Four Knights Game', 'Three Knights Opening'],
  ),
  OpeningInfo(
    id: 'vienna',
    zh: '維也納開局',
    en: 'Vienna Game',
    line: '1. e4 e5 2. Nc3',
    side: _w,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    idea: '先出后翼馬保護 e4，保留 f4 衝兵（維也納棄兵）的選擇，可以穩穩下，也可以猛攻。',
    plans: ['f4 打開 f 線攻擊', 'Bc4 瞄準 f7', '黑方 Nf6 後要小心 e5 衝兵趕馬'],
    prefixes: ['Vienna Game', 'Vienna Gambit'],
  ),
  OpeningInfo(
    id: 'kings-gambit',
    zh: '王翼棄兵',
    en: "King's Gambit",
    line: '1. e4 e5 2. f4',
    side: _w,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    traits: {Trait.gambit},
    idea: '第二步就棄掉 f 兵，打開 f 線直攻黑王，是浪漫時代最經典的攻擊開局。',
    plans: ['用 d4 和子力佔領中心', '打開 f 線，車和象一起攻 f7', '黑方常用 d5 或 g5 守兵反擊'],
    prefixes: ["King's Gambit"],
  ),
  OpeningInfo(
    id: 'bishops-opening',
    zh: '主教開局',
    en: "Bishop's Opening",
    line: '1. e4 e5 2. Bc4',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    idea: '先出象瞄準 f7，馬的位置保持彈性，常轉入義大利開局或維也納開局的結構。',
    plans: ['d3、Nf3、O-O 穩穩出子', '保留 f4 衝兵的可能', '用 c3、d4 爭中心'],
    prefixes: ["Bishop's Opening"],
  ),
  OpeningInfo(
    id: 'danish',
    zh: '丹麥棄兵',
    en: 'Danish Gambit',
    line: '1. e4 e5 2. d4 exd4 3. c3',
    side: _w,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    traits: {Trait.gambit, Trait.trappy},
    idea: '連棄兩個兵，換來兩隻象瞄準黑王的強大攻勢；黑方不熟悉時很容易被快速擊倒。',
    plans: ['兩隻象在 c4、b2 對準王翼', '快速出子並佔領開放線', '黑方用 d5 還兵最穩'],
    prefixes: ['Danish Gambit'],
  ),
  OpeningInfo(
    id: 'center-game',
    zh: '中心開局',
    en: 'Center Game',
    line: '1. e4 e5 2. d4 exd4 3. Qxd4',
    side: _w,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.beginner,
    idea: '直接用 d4 換掉中心兵，后提早出到中心；之後常長易位，用兵衝擊王翼。',
    plans: ['后退到 e3 避開 Nc6 的攻擊', '長易位後雙方異側攻王', '快速出子彌補后早出的時間損失'],
    prefixes: ['Center Game'],
  ),
  OpeningInfo(
    id: 'ponziani',
    zh: '彭齊亞尼開局',
    en: 'Ponziani Opening',
    line: '1. e4 e5 2. Nf3 Nc6 3. c3',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    idea: '用 c3 準備 d4，建立完整的兵中心；冷門但概念簡單，對手通常準備不足。',
    plans: ['下一步 d4 佔中心', '后可以從 a4 牽制', '黑方 d5 或 Nf6 立刻反擊中心'],
    prefixes: ['Ponziani Opening'],
  ),
  OpeningInfo(
    id: 'petrov',
    zh: '彼得羅夫防禦',
    en: "Petrov's Defense",
    line: '1. e4 e5 2. Nf3 Nf6',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '不保護 e5，而是對稱地反擊 e4。結構穩固、容易求和，是頂尖棋手的防守武器。',
    plans: ['3.Nxe5 後先走 d6 趕馬，不要馬上吃回 e4', '對稱結構下穩穩出子', '小心白方在 e 線上的牽制'],
    prefixes: ["Petrov's Defense"],
  ),
  OpeningInfo(
    id: 'stafford',
    zh: '斯塔福德棄兵',
    en: 'Stafford Gambit',
    line: '1. e4 e5 2. Nf3 Nf6 3. Nxe5 Nc6',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.beginner,
    traits: {Trait.gambit, Trait.trappy},
    idea: '陷阱型棄兵：送出 e5 兵換取快速出子，白方一不小心就會中陷阱；但對手應對正確時黑方吃虧。',
    plans: ['Bc5、Ng4 一起攻擊 f2', 'h5 加 Ng4 的攻勢', '只適合快棋，對手熟悉時要有心理準備'],
    prefixes: ["Petrov's Defense: Stafford Gambit"],
  ),
  OpeningInfo(
    id: 'philidor',
    zh: '菲利多爾防禦',
    en: 'Philidor Defense',
    line: '1. e4 e5 2. Nf3 d6',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    idea: '用 d6 保護 e5，結構堅固但較被動；黑方等待時機再用 c6、b5 或 f5 反擊。',
    plans: ['Nbd7、Be7、c6 的堅固陣型', '守住 e5 據點', '注意 Bc4 加 Ng5 對 f7 的威脅'],
    prefixes: ['Philidor Defense'],
  ),
  OpeningInfo(
    id: 'latvian',
    zh: '拉脫維亞棄兵',
    en: 'Latvian Gambit',
    line: '1. e4 e5 2. Nf3 f5',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    traits: {Trait.gambit, Trait.trappy},
    idea: '黑方用王翼棄兵的方式反擊，局面極度尖銳；理論上偏劣，但實戰陷阱非常多。',
    plans: ['爭取 fxe4 打開 f 線', '白方 Nxe5 後用 Qf6 反擊', '王的安全要隨時留意'],
    prefixes: ['Latvian Gambit'],
  ),

  // ---------------------------------------------------- 1.e4, other answers
  OpeningInfo(
    id: 'sicilian',
    zh: '西西里防禦',
    en: 'Sicilian Defense',
    line: '1. e4 c5',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.advanced,
    idea: '用 c 兵換白方的 d 兵，形成不對稱局面；黑方在后翼和 c 線反擊，是對付 1.e4 最容易求勝的防禦，理論也最多。',
    plans: ['多一個中心兵，殘局通常有利', '在 c 線和后翼反擊', '白方常長易位後衝王翼兵，攻殺很激烈'],
    prefixes: ['Sicilian Defense'],
  ),
  OpeningInfo(
    id: 'najdorf',
    zh: '納道夫變例',
    en: 'Sicilian Najdorf',
    line: '1. e4 c5 2. Nf3 d6 3. d4 cxd4 4. Nxd4 Nf6 5. Nc3 a6',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.advanced,
    idea: '用 a6 控制 b5、準備 e5 或 b5，是西西里最受頂尖棋手青睞的體系，彈性大也最難背。',
    plans: ['e5 把白馬趕離中心', 'b5 在后翼擴張', '對付 6.Bg5 和英國攻擊要熟悉主要變化'],
    prefixes: ['Sicilian Defense: Najdorf Variation'],
  ),
  OpeningInfo(
    id: 'dragon',
    zh: '龍式變例',
    en: 'Sicilian Dragon',
    line: '1. e4 c5 2. Nf3 d6 3. d4 cxd4 4. Nxd4 Nf6 5. Nc3 g6',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.advanced,
    idea: '象堡壘在 g7，長斜線直指白方后翼。白方常走南斯拉夫攻擊，雙方異側易位、比誰先攻破對方王城。',
    plans: ['c 線車加 Rxc3 棄半子', 'Ne5、Nc4 擾亂白方后翼', 'h5 擋住白方的 h 兵攻勢'],
    prefixes: ['Sicilian Defense: Dragon Variation'],
  ),
  OpeningInfo(
    id: 'alapin',
    zh: '阿拉潘變例',
    en: 'Sicilian Alapin',
    line: '1. e4 c5 2. c3',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    idea: '用 c3 準備 d4 建立完整兵中心，避開西西里龐大的開放變例理論。',
    plans: ['d4 建立中心', '黑方常用 d5 或 Nf6 立刻攻擊 e4', '常形成孤立兵局面'],
    prefixes: [
      'Sicilian Defense: Alapin Variation',
      'Sicilian Defense: Delayed Alapin Variation',
    ],
  ),
  OpeningInfo(
    id: 'smith-morra',
    zh: '史密斯－莫拉棄兵',
    en: 'Smith-Morra Gambit',
    line: '1. e4 c5 2. d4 cxd4 3. c3',
    side: _w,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.beginner,
    traits: {Trait.gambit, Trait.trappy},
    idea: '對付西西里的棄兵：犧牲 d 兵，換來快速出子和開放的 c、d 線，業餘對局非常有殺傷力。',
    plans: ['Nc3、Nf3、Bc4、O-O、Qe2、Rd1 的標準陣型', '車佔 c、d 開放線', '留意 Nd5、e5 等突破'],
    prefixes: ['Sicilian Defense: Smith-Morra Gambit'],
  ),
  OpeningInfo(
    id: 'french',
    zh: '法蘭西防禦',
    en: 'French Defense',
    line: '1. e4 e6',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '用 e6、d5 建立堅固的兵鏈，代價是白格象被自己的兵擋住；黑方以 c5、f6 衝擊白方兵鏈。',
    plans: ['c5 打擊兵鏈底部 d4', 'f6 打擊 e5', '想辦法讓白格象出來或換掉'],
    prefixes: ['French Defense'],
  ),
  OpeningInfo(
    id: 'caro-kann',
    zh: '卡羅－康防禦',
    en: 'Caro-Kann Defense',
    line: '1. e4 c6',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    idea: '先 c6 再 d5 挑戰中心，白格象可以在兵鏈之前出動（Bf5 或 Bg4），結構非常穩固。',
    plans: ['d5 挑戰 e4', '白格象先出到 f5 再走 e6', '推進變例要用 c5 反擊'],
    prefixes: ['Caro-Kann Defense'],
  ),
  OpeningInfo(
    id: 'scandinavian',
    zh: '斯堪地那維亞防禦',
    en: 'Scandinavian Defense',
    line: '1. e4 d5',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    idea: '第一步就立刻挑戰 e4，局面簡單直接；黑方常用后吃回 d5，再退到 a5 或 d6。',
    plans: ['Qxd5 後退到 a5、d6 或 d8', 'c6、Bf5、e6 的穩固結構', '也可以走 Nf6 延後吃兵'],
    prefixes: ['Scandinavian Defense'],
  ),
  OpeningInfo(
    id: 'pirc',
    zh: '皮爾茲防禦',
    en: 'Pirc Defense',
    line: '1. e4 d6 2. d4 Nf6 3. Nc3 g6',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    idea: '超現代思想：讓白方建立大中心，黑方把象堡壘在 g7，之後再用 e5 或 c5 打擊中心。',
    plans: ['Bg7、O-O 之後再反擊', 'e5 或 c5 衝擊中心', '小心白方的 150 攻擊和奧地利攻擊'],
    prefixes: ['Pirc Defense'],
  ),
  OpeningInfo(
    id: 'modern',
    zh: '現代防禦',
    en: 'Modern Defense',
    line: '1. e4 g6',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    idea: '比皮爾茲防禦更有彈性：先堡壘象，馬的位置延後決定，常轉入各種超現代結構。',
    plans: ['Bg7 對準長斜線', 'd6、c6 或 c5 的不同配置', '等白方過度擴張再反擊'],
    prefixes: ['Modern Defense'],
  ),
  OpeningInfo(
    id: 'alekhine',
    zh: '阿廖欣防禦',
    en: 'Alekhine Defense',
    line: '1. e4 Nf6',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    idea: '用馬引誘白兵前進，讓白方建立看似強大、其實過度延伸的兵中心，再從側面攻擊它。',
    plans: ['馬被趕到 d5、b6 時不要怕', 'd6 打擊 e5', '用象和兵圍攻白方的中心兵'],
    prefixes: ['Alekhine Defense'],
  ),

  // ---------------------------------------------------------------- 1.d4 d5
  OpeningInfo(
    id: 'queens-gambit',
    zh: '后翼棄兵',
    en: "Queen's Gambit",
    line: '1. d4 d5 2. c4',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '用 c 兵挑戰黑方的 d5，爭奪中心控制權。不是真正的棄兵：黑方吃兵後通常守不住。',
    plans: ['Nc3、Bg5 對 d5 施壓', '少數兵進攻（b4、b5）', '黑方吃兵時用 e3、Bxc4 收回'],
    prefixes: ["Queen's Gambit"],
  ),
  OpeningInfo(
    id: 'qgd',
    zh: '后翼棄兵拒絕',
    en: "Queen's Gambit Declined",
    line: '1. d4 d5 2. c4 e6',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '用 e6 穩穩支撐 d5，不去吃兵；結構堅實，之後再用 c5 或 e5 解放局面。',
    plans: ['Nf6、Be7、O-O 穩穩出子', 'c5 或 e5 解放局面', '白格象是最難出動的子，要有計畫'],
    prefixes: ["Queen's Gambit Declined"],
  ),
  OpeningInfo(
    id: 'qga',
    zh: '后翼棄兵接受',
    en: "Queen's Gambit Accepted",
    line: '1. d4 d5 2. c4 dxc4',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '暫時吃兵，讓白方佔中心，再快速出子並用 c5 反擊；黑方通常不硬守多吃的兵。',
    plans: ['Nf6、e6、c5 的標準計畫', '不要用 b5 硬守兵', '針對白方的孤立 d 兵'],
    prefixes: ["Queen's Gambit Accepted"],
  ),
  OpeningInfo(
    id: 'slav',
    zh: '斯拉夫防禦',
    en: 'Slav Defense',
    line: '1. d4 d5 2. c4 c6',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '用 c6 支撐 d5，同時保留白格象的出路（Bf5 或 Bg4），是最穩的后翼防禦之一。',
    plans: ['先出白格象再走 e6', 'dxc4 後用 b5 或 Bf5 爭取時間', '交換變例要準備對稱結構的下法'],
    prefixes: ['Slav Defense'],
  ),
  OpeningInfo(
    id: 'semi-slav',
    zh: '半斯拉夫防禦',
    en: 'Semi-Slav Defense',
    line: '1. d4 d5 2. c4 e6 3. Nc3 c6',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.advanced,
    idea: '結合 c6 和 e6 的兵型，看似堅固，實際上常演變成極尖銳的梅蘭變例和博特溫尼克變例。',
    plans: ['dxc4 後用 b5 守兵', 'e5 或 c5 打開中心', '熟悉梅蘭與博特溫尼克的主要變化'],
    prefixes: ['Semi-Slav Defense'],
  ),
  OpeningInfo(
    id: 'tarrasch',
    zh: '塔拉什防禦',
    en: 'Tarrasch Defense',
    line: '1. d4 d5 2. c4 e6 3. Nc3 c5',
    side: _b,
    style: Style.dynamic,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '主動接受孤立 d 兵，換來活躍的子力和開放線；重點在於學會使用孤立兵。',
    plans: ['孤立兵支撐 e4、c4 的前哨', '子力活躍時找中心突破', '殘局要避免孤立兵變成弱點'],
    prefixes: ['Tarrasch Defense'],
  ),
  OpeningInfo(
    id: 'albin',
    zh: '阿爾賓反棄兵',
    en: 'Albin Countergambit',
    line: '1. d4 d5 2. c4 e5',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    traits: {Trait.gambit, Trait.trappy},
    idea: '黑方反過來棄兵，用 d4 楔子兵擠壓白方；有著名的拉斯克陷阱（升變成馬）。',
    plans: ['d4 兵卡住白方出子', 'Nc6、Be6、Qd7 後長易位', '小心白方 g3、Bg2 的反擊'],
    prefixes: ["Queen's Gambit Declined: Albin Countergambit"],
  ),
  OpeningInfo(
    id: 'london',
    zh: '倫敦系統',
    en: 'London System',
    line: '1. d4 d5 2. Bf4',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    traits: {Trait.system},
    idea: '不論黑方怎麼走，都擺出 d4、Bf4、e3、c3、Nf3、Bd3 同一套陣型；背誦量少、架構穩固，非常適合入門。',
    plans: ['Bf4 一定要在 e3 之前出', 'Ne5 加 f4 的王翼攻勢', '黑方 c5、Qb6 攻 b2 時要有準備'],
    prefixes: [
      'London System',
      "Queen's Pawn Game: London System",
      "Queen's Pawn Game: Accelerated London System",
    ],
    structure: Structure.closed,
  ),
  OpeningInfo(
    id: 'jobava',
    zh: '喬巴瓦倫敦',
    en: 'Jobava London',
    line: '1. d4 d5 2. Nc3 Nf6 3. Bf4',
    side: _w,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    traits: {Trait.system},
    idea: '倫敦系統的攻擊版：馬放在 c3，威脅 Nb5 跳到 c7；常長易位後衝王翼兵。',
    plans: ['Nb5 威脅 c7', 'Qd2、O-O-O 後衝 h、g 兵', '中心用 e3 或 f3 支撐'],
    prefixes: ['Rapport-Jobava System'],
    structure: Structure.closed,
  ),
  OpeningInfo(
    id: 'colle',
    zh: '科勒系統',
    en: 'Colle System',
    line: '1. d4 d5 2. Nf3 Nf6 3. e3',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    traits: {Trait.system},
    idea: 'd4、e3、Bd3、Nbd2、O-O 的固定陣型，目標是準備 e4 突破，打開象對準王翼的斜線。',
    plans: ['準備 e4 突破', 'Bd3 對準 h7', '科勒－祖克托特變例會再把象出到 b2'],
    prefixes: ["Queen's Pawn Game: Colle System", 'Colle System'],
    structure: Structure.closed,
  ),
  OpeningInfo(
    id: 'blackmar-diemer',
    zh: '布萊克瑪－迪默棄兵',
    en: 'Blackmar-Diemer Gambit',
    line: '1. d4 d5 2. e4',
    side: _w,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    traits: {Trait.gambit, Trait.trappy},
    idea: '后兵開局中的王翼攻勢：棄掉 e 兵（常再加 f 兵），換取開放的 f 線和快速出子。',
    plans: ['Nc3、f3 打開 f 線', 'Bd3、Qe1-h4 攻王', '黑方應對正確時要準備好殘局少兵'],
    prefixes: ['Blackmar-Diemer Gambit'],
  ),

  // -------------------------------------------------------------- 1.d4 Nf6
  OpeningInfo(
    id: 'kings-indian',
    zh: '古印度防禦',
    en: "King's Indian Defense",
    line: '1. d4 Nf6 2. c4 g6 3. Nc3 Bg7 4. e4 d6',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.advanced,
    idea: '先讓白方建立大中心，再用 e5 或 c5 打擊；常見白方攻后翼、黑方用兵暴攻王翼的對攻局面。',
    plans: ['e5 鎖住中心後走 f5', 'Nf6-e8 或 d7，騰出 f 兵', '白方 d5 封鎖後在王翼發動兵暴'],
    prefixes: ["King's Indian Defense"],
  ),
  OpeningInfo(
    id: 'grunfeld',
    zh: '格林菲爾德防禦',
    en: 'Grünfeld Defense',
    line: '1. d4 Nf6 2. c4 g6 3. Nc3 d5',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.advanced,
    idea: '讓白方建立 c3、d4、e4 的大兵中心，再用 g7 象、c5 和子力圍攻它；理論精密。',
    plans: ['交換變例後用 c5 攻 d4', 'Bg7 加 Nc6 施壓', '白方的中心一旦動搖就會崩潰'],
    prefixes: ['Grünfeld Defense'],
  ),
  OpeningInfo(
    id: 'nimzo-indian',
    zh: '尼姆佐－印度防禦',
    en: 'Nimzo-Indian Defense',
    line: '1. d4 Nf6 2. c4 e6 3. Nc3 Bb4',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.advanced,
    idea: '牽制 c3 的馬來阻止 e4；必要時用象換馬，讓白方留下疊兵。是對付 1.d4 最受尊敬的防禦之一。',
    plans: ['Bxc3 製造疊兵', 'b6、Bb7 或 d5、c5 的不同結構', '控制 e4 格'],
    prefixes: ['Nimzo-Indian Defense'],
  ),
  OpeningInfo(
    id: 'queens-indian',
    zh: '后印度防禦',
    en: "Queen's Indian Defense",
    line: '1. d4 Nf6 2. c4 e6 3. Nf3 b6',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '白方避開尼姆佐－印度時的搭配：象在 b7 控制 e4 和長斜線，結構穩固。',
    plans: ['Bb7 控制 e4', '必要時 Bb4+ 換子', 'c5 或 d5 適時打擊中心'],
    prefixes: ["Queen's Indian Defense"],
  ),
  OpeningInfo(
    id: 'bogo-indian',
    zh: '波哥－印度防禦',
    en: 'Bogo-Indian Defense',
    line: '1. d4 Nf6 2. c4 e6 3. Nf3 Bb4+',
    side: _b,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '用將軍的方式出象，換掉子力、簡化局面；理論量少，容易上手。',
    plans: ['換掉黑格象後兵放在黑格', 'd6、e5 或 d5 的結構', '穩穩出子後求平衡'],
    prefixes: ['Bogo-Indian Defense'],
  ),
  OpeningInfo(
    id: 'benoni',
    zh: '別諾尼防禦',
    en: 'Benoni Defense',
    line: '1. d4 Nf6 2. c4 c5 3. d5 e6',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.advanced,
    idea: '讓白方取得空間優勢，換來后翼的兵多數和 g7 象的長斜線；局面失衡、雙方都有機會。',
    plans: ['后翼兵多數推進 b5', 'Bg7 加 Re8 對 e4 施壓', '小心白方 e5 中心突破'],
    prefixes: ['Benoni Defense'],
  ),
  OpeningInfo(
    id: 'benko',
    zh: '本科棄兵',
    en: 'Benko Gambit',
    line: '1. d4 Nf6 2. c4 c5 3. d5 b5',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    traits: {Trait.gambit},
    idea: '棄掉 b 兵打開后翼的 a、b 線，換取長期壓力；即使換到殘局，黑方也常有足夠補償。',
    plans: ['車佔 a、b 線', 'Bg7 長斜線配合后翼壓力', '不急著吃回兵，用長期壓力取勝'],
    prefixes: ['Benko Gambit'],
  ),
  OpeningInfo(
    id: 'dutch',
    zh: '荷蘭防禦',
    en: 'Dutch Defense',
    line: '1. d4 f5',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    idea: '用 f5 控制 e4，從第一步就準備王翼攻勢；有石牆、萊寧格勒、古典三種主要陣型。',
    plans: ['石牆陣型：d5、e6、f5、c6', '萊寧格勒陣型：g6、Bg7', '后經 e8 轉到 h5 攻王'],
    prefixes: ['Dutch Defense'],
  ),
  OpeningInfo(
    id: 'englund',
    zh: '英格倫棄兵',
    en: 'Englund Gambit',
    line: '1. d4 e5',
    side: _b,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.beginner,
    traits: {Trait.gambit, Trait.trappy},
    idea: '對付 1.d4 的陷阱型棄兵：送出 e 兵，引誘白方走出自然卻致命的著法；理論上偏劣。',
    plans: ['Nc6、Qe7 攻擊 e5 兵', '經典陷阱：Qb4+ 抽吃 b2', '對手不上當時要盡快完成出子'],
    prefixes: ['Englund Gambit'],
  ),

  // ------------------------------------------------------------------ flank
  OpeningInfo(
    id: 'catalan',
    zh: '卡塔蘭開局',
    en: 'Catalan Opening',
    line: '1. d4 Nf6 2. c4 e6 3. g3',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.advanced,
    idea: '后翼棄兵加上王翼堡壘象（g3、Bg2），長斜線上的象對黑方后翼施加長期壓力。',
    plans: ['Bg2 壓制 b7 和 a8', '黑方吃 c4 時可以不急著吃回', '用后和車在后翼開線'],
    prefixes: ['Catalan Opening'],
    structure: Structure.closed,
  ),
  OpeningInfo(
    id: 'trompowsky',
    zh: '特羅姆波夫斯基攻擊',
    en: 'Trompowsky Attack',
    line: '1. d4 Nf6 2. Bg5',
    side: _w,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    idea: '第二步就用象威脅換掉 f6 的馬，避開黑方準備好的印度體系，直接把局面帶向不熟悉的方向。',
    plans: ['Bxf6 給黑方疊兵', 'e3、c3、Bd3 的倫敦式陣型', '黑方 Ne4 時用 Bf4 或 h4 應對'],
    prefixes: ['Trompowsky Attack'],
  ),
  OpeningInfo(
    id: 'english',
    zh: '英國式開局',
    en: 'English Opening',
    line: '1. c4',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '從側翼用 c 兵控制 d5，常形成「白方多一步的西西里」；靈活，可以轉入多種后兵體系。',
    plans: ['g3、Bg2 控制長斜線', '對付 1...e5 時下反轉西西里', '在后翼用 b4、b5 擴張'],
    prefixes: ['English Opening'],
  ),
  OpeningInfo(
    id: 'reti',
    zh: '列蒂開局',
    en: 'Réti Opening',
    line: '1. Nf3 d5 2. c4',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '超現代開局：先用馬和 c 兵從側面控制中心，不急著佔領；常轉入英國式或卡塔蘭結構。',
    plans: ['g3、Bg2 加 O-O', '用 c4 打擊 d5', '依黑方應對轉入不同結構'],
    prefixes: ['Réti Opening'],
  ),
  OpeningInfo(
    id: 'kia',
    zh: '王翼印度攻擊',
    en: "King's Indian Attack",
    line: '1. Nf3 d5 2. g3',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.beginner,
    traits: {Trait.system},
    idea: '白方用古印度防禦的陣型下：Nf3、g3、Bg2、O-O、d3、Nbd2、e4，固定套路、王翼攻擊。',
    plans: ['e4、e5 擠壓黑方王翼', 'Re1、Nf1、h4 的攻勢', '對法蘭西和卡羅－康結構特別有效'],
    prefixes: ["King's Indian Attack"],
  ),
  OpeningInfo(
    id: 'bird',
    zh: '伯德開局',
    en: 'Bird Opening',
    line: '1. f4',
    side: _w,
    style: Style.dynamic,
    risk: Risk.aggressive,
    level: Level.intermediate,
    idea: '用 f4 控制 e5，像是反轉的荷蘭防禦；常配合 b3、Bb2 和王翼攻勢。',
    plans: ['Nf3、e3、b3、Bb2 的陣型', '小心弗洛姆棄兵（1...e5）', '后經 e1 轉到 h4 攻王'],
    prefixes: ['Bird Opening'],
  ),
  OpeningInfo(
    id: 'larsen',
    zh: '尼姆佐－拉森攻擊',
    en: 'Nimzo-Larsen Attack',
    line: '1. b3',
    side: _w,
    style: Style.positional,
    risk: Risk.solid,
    level: Level.intermediate,
    idea: '先把象堡壘在 b2 控制長斜線和 e5，讓對手先佔中心再從側面施壓。',
    plans: ['Bb2 壓制 e5', 'e3、Nf3、c4 的彈性結構', '依對手的中心選擇打擊點'],
    prefixes: ['Nimzo-Larsen Attack'],
  ),
];
