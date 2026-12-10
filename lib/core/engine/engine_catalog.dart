import 'cpu_features.dart';

/// An engine the app knows how to download from its official GitHub releases.
class EngineSpec {
  const EngineSpec({
    required this.id,
    required this.name,
    required this.author,
    required this.blurb,
    required this.license,
    required this.repo,
    required this.assets,
  });

  final String id;
  final String name;
  final String author;

  /// One or two lines (Traditional Chinese) on what makes it interesting.
  final String blurb;
  final String license;

  /// `owner/name` on GitHub.
  final String repo;

  /// Windows release asset name patterns per CPU tier. An asset ending in
  /// `.zip` is unpacked and the first `.exe` inside is used.
  final Map<CpuTier, RegExp> assets;

  String get homepage => 'https://github.com/$repo';

  /// Asset names to try, best build for [cpu] first.
  List<String> pickAssets(List<String> names, CpuTier cpu) {
    final out = <String>[];
    for (final t in tiersFor(cpu)) {
      final re = assets[t];
      if (re == null) continue;
      for (final n in names) {
        if (re.hasMatch(n) && !out.contains(n)) out.add(n);
      }
    }
    return out;
  }
}

RegExp _r(String s) => RegExp(s, caseSensitive: false);

/// Strong open-source UCI engines with official Windows builds.
///
/// Torch (chess.com) is closed source and not distributed, so it cannot be
/// offered here.
final engineCatalog = <EngineSpec>[
  EngineSpec(
    id: 'stockfish',
    name: 'Stockfish',
    author: 'The Stockfish developers',
    blurb: '世界最強的開源引擎，各大評測長年第一。分析的標準答案。',
    license: 'GPL-3.0',
    repo: 'official-stockfish/Stockfish',
    assets: {
      CpuTier.generic: _r(r'^stockfish-windows-x86-64.*\.zip$'),
    },
  ),
  EngineSpec(
    id: 'patricia',
    name: 'Patricia',
    author: 'Adam Kulju',
    blurb: '以「最有攻擊性」為目標設計的引擎，愛棄子、愛攻王，看它怎麼下很有趣。',
    license: 'MIT',
    repo: 'Adam-Kulju/Patricia',
    assets: {
      CpuTier.avx2: _r(r'^patricia_v3\.exe$'),
      CpuTier.generic: _r(r'^patricia_v2\.exe$'),
    },
  ),
  EngineSpec(
    id: 'plentychess',
    name: 'PlentyChess',
    author: 'Yoshie2000',
    blurb: '近年竄起的頂級引擎，排行榜上緊追 Stockfish。',
    license: 'GPL-3.0',
    repo: 'Yoshie2000/PlentyChess',
    assets: {
      CpuTier.avx512: _r(r'-windows-avx512\.exe$'),
      CpuTier.avx2: _r(r'-windows-avx2\.exe$'),
      CpuTier.generic: _r(r'-windows-generic\.exe$'),
    },
  ),
  EngineSpec(
    id: 'reckless',
    name: 'Reckless',
    author: 'codedeliveryservice',
    blurb: '用 Rust 寫的頂級引擎，名列前茅。',
    license: 'AGPL-3.0',
    repo: 'codedeliveryservice/Reckless',
    assets: {
      CpuTier.avx512: _r(r'^reckless-windows-avx512\.exe$'),
      CpuTier.avx2: _r(r'^reckless-windows-avx2\.exe$'),
      CpuTier.generic: _r(r'^reckless-windows-generic\.exe$'),
    },
  ),
  EngineSpec(
    id: 'viridithas',
    name: 'Viridithas',
    author: 'Cosmo Bobak',
    blurb: 'Rust 寫的頂級引擎，自己訓練的神經網路評估。',
    license: 'AGPL-3.0',
    repo: 'cosmobobak/viridithas',
    assets: {
      CpuTier.avx512: _r(r'-win-x86-64-v4\.exe$'),
      CpuTier.avx2: _r(r'-win-x86-64-v3\.exe$'),
    },
  ),
  EngineSpec(
    id: 'obsidian',
    name: 'Obsidian',
    author: 'gab8192',
    blurb: '頂級引擎之一，棋風穩健。',
    license: 'GPL-3.0',
    repo: 'gab8192/Obsidian',
    assets: {
      CpuTier.avx512: _r(r'-avx512\.exe$'),
      CpuTier.avx2: _r(r'-avx2\.exe$'),
    },
  ),
  EngineSpec(
    id: 'berserk',
    name: 'Berserk',
    author: 'Jay Honnold',
    blurb: '老牌頂級引擎，棋風積極。',
    license: 'GPL-3.0',
    repo: 'jhonnold/berserk',
    assets: {
      CpuTier.avx512: _r(r'-avx512-pext\.exe$'),
      CpuTier.avx2: _r(r'-avx2\.exe$'),
      CpuTier.generic: _r(r'-(sse41|x86-64)\.exe$'),
    },
  ),
  EngineSpec(
    id: 'caissa',
    name: 'Caissa',
    author: 'Michał Witanowski',
    blurb: '頂級引擎之一，評估風格和 Stockfish 有些不同。',
    license: 'MIT',
    repo: 'Witek902/Caissa',
    assets: {
      CpuTier.avx512: _r(r'-x64-avx512\.exe$'),
      CpuTier.avx2: _r(r'-x64-avx2\.exe$'),
      CpuTier.generic: _r(r'-x64-(sse4-popcnt|sse2)\.exe$'),
    },
  ),
  EngineSpec(
    id: 'alexandria',
    name: 'Alexandria',
    author: 'PGG106',
    blurb: '頂級引擎之一，持續活躍開發中。',
    license: 'GPL-3.0',
    repo: 'PGG106/Alexandria',
    assets: {
      CpuTier.avx512: _r(r'-avx512\.exe$'),
      CpuTier.avx2: _r(r'-avx2\.exe$'),
    },
  ),
];

EngineSpec? specById(String id) {
  for (final s in engineCatalog) {
    if (s.id == id) return s;
  }
  return null;
}
