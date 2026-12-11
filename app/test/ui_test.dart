import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:reviewme/app_state.dart';
import 'package:reviewme/ui/settings/more_settings.dart';
import 'package:reviewme/ui/settings/sync_settings.dart';
import 'package:reviewme/ui/settings/template_settings.dart';
import 'package:reviewme/ui/settings/ai_settings.dart';
import 'package:reviewme/ui/pages/report_page.dart';
import 'package:reviewme/ui/shell.dart';
import 'package:reviewme/ui/theme.dart';

Widget _wrap(AppState app, Widget home) => ChangeNotifierProvider<AppState>.value(
  value: app,
  child: MaterialApp(
    theme: buildTheme(Brightness.light),
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: home,
  ),
);

void main() {
  late Directory tmp;
  late AppState app;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('rm_ui_');
    app = AppState.forTest(tmp.path);
    app.linkHub.save({'enabled': false});
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  testWidgets('电脑布局：每个页面都能打开', (tester) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(app, const AppShell()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('提交复盘'), findsWidgets);
    for (final label in ['日历', '记录', '趋势', '决策', '里程碑', '信号', '收件箱', '设置', '复盘']) {
      await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text(label)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: label);
    }
    // 速填模式
    await tester.tap(find.byIcon(Icons.bolt));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.open_in_full), findsOneWidget);
    await tester.tap(find.byIcon(Icons.open_in_full));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(NavigationRail), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('手机布局：底部标签和更多', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(app, const AppShell()));
    await tester.pump(const Duration(milliseconds: 300));
    for (final label in ['日历', '记录', '更多']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: label);
    }
    await tester.tap(find.text('决策日志'));
    await tester.pumpAndSettle();
    expect(find.text('判断校准'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('设置页都能打开', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final page in <Widget>[
      const GeneralSettingsPage(),
      const TemplateSettingsPage(),
      const SyncSettingsPage(),
      const AiSettingsPage(),
      const ReminderSettingsPage(),
      const DataSettingsPage(),
      const LinkageSettingsPage(),
      const LockSettingsPage(),
      const ReportPage(),
    ]) {
      await tester.pumpWidget(_wrap(app, page));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull, reason: page.runtimeType.toString());
    }
    await tester.pumpWidget(const SizedBox());
  });
}
