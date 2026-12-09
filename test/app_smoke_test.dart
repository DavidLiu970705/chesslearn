import 'dart:io' as io;

import 'package:chesslearn/app_state.dart';
import 'package:chesslearn/core/storage/local_store.dart';
import 'package:chesslearn/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('app shell renders every tab', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dir = io.Directory.systemTemp.createTempSync('chesslearn_test');
    final state = AppState(store: LocalStore(dir));
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: state, child: const ChessLearnApp()),
    );
    await tester.runAsync(state.load);
    await tester.pump();
    expect(state.eco, isNotNull);
    expect(find.textContaining('個開局家族'), findsWidgets);

    for (final label in ['開局', '對局', '戰術', '數據', '分析', '設定']) {
      await tester.tap(find.text(label).first);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: label);
    }
    expect(find.text('chess.com 帳號名稱'), findsWidgets);
  });
}
