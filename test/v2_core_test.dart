import 'package:chesslearn/core/move_tree.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('move tree', () {
    test('playing a new move creates a variation; replaying reuses it', () {
      final t = MoveTree.fromSans(['e4', 'e5', 'Nf3', 'Nc6']);
      expect(t.mainline.map((n) => n.san), ['e4', 'e5', 'Nf3', 'Nc6']);
      final e5 = t.mainline[1];
      final bc4 = t.playSan(e5, 'Bc4')!;
      expect(bc4.isMainline, isFalse);
      expect(t.playSan(e5, 'Bc4'), same(bc4));
      expect(t.playSan(e5, 'Nf3'), same(t.mainline[2]));
      expect(bc4.variationStart, same(bc4));
      expect(bc4.sanPath, ['e4', 'e5', 'Bc4']);

      final rows = buildMoveRows(t);
      final vars = rows.whereType<VariationRow>().toList();
      expect(vars, hasLength(1));
      expect(vars.single.moves.first.san, 'Bc4');

      t.promote(bc4);
      expect(t.mainline.map((n) => n.san), ['e4', 'e5', 'Bc4']);
      t.delete(t.mainline[2]);
      expect(t.mainline.map((n) => n.san), ['e4', 'e5', 'Nf3', 'Nc6']);
    });

    test('illegal moves are rejected', () {
      final t = MoveTree.fromSans(['e4']);
      expect(t.playSan(t.mainline.last, 'e4'), isNull);
    });
  });
}
