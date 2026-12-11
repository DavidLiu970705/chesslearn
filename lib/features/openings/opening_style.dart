import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/openings/opening_catalog.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Colours per filter dimension, so a tag's colour says what kind it is.
abstract final class TagColors {
  static const side = Palette.ivory;
  static const firstMove = Palette.brass;
  static const structure = Color(0xFF7FB2C9);
  static const symmetry = Color(0xFF9DB79A);
  static const dynamic = Color(0xFFE07B55);
  static const positional = Color(0xFF5FA3C9);
  static const aggressive = Color(0xFFD9605A);
  static const solid = Color(0xFF7FB26A);
  static const level = Color(0xFFB48AD8);
  static const trait = Color(0xFFE0A955);
}

Color sideColor(Side s) =>
    s == Side.white ? const Color(0xFFEDE6D6) : const Color(0xFF55606B);

String sideLabel(Side s) => s == Side.white ? '白方開局' : '黑方防禦';

Color styleColor(Style s) =>
    s == Style.dynamic ? TagColors.dynamic : TagColors.positional;

Color riskColor(Risk r) =>
    r == Risk.aggressive ? TagColors.aggressive : TagColors.solid;

List<Widget> openingTagChips(OpeningInfo o, {bool compact = false}) {
  final t = o.tags;
  return [
    Tag(sideLabel(o.side), color: TagColors.side),
    if (!compact) Tag(t.firstMove.label, color: TagColors.firstMove),
    Tag(t.structure.label, color: TagColors.structure),
    if (t.symmetry != null && !compact)
      Tag(t.symmetry!.label, color: TagColors.symmetry),
    Tag(o.style.label, color: styleColor(o.style)),
    Tag(o.risk.label, color: riskColor(o.risk)),
    Tag(o.level.label, color: TagColors.level),
    for (final tr in o.traits) Tag(tr.label, color: TagColors.trait),
  ];
}
