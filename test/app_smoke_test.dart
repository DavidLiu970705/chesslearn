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
    expect(find.text('從一個開局開始'), findsOneWidget);

    for (final label in [
      '開局',
      '中局',
      '殘局',
      '戰術',
      '對局',
      '數據',
      '分析',
      '設定',
      '首頁',
    ]) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text(label),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: label);
    }
    expect(find.text('Lucena Position', skipOffstage: false), findsWidgets);
    expect(find.text('chess.com 帳號名稱', skipOffstage: false), findsWidgets);
  });
}
