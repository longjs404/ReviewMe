import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:reviewme/app_state.dart';
import 'package:reviewme/core/plan.dart';
import 'package:reviewme/core/util.dart';
import 'package:reviewme/ui/pages/plan_page.dart';
import 'package:reviewme/ui/pages/lookback_page.dart';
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

/// AppState 在 setUp 里创建，它排的微任务不在 FakeAsync 里，要真等一下。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pumpAndSettle();
}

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
    for (final label in ['规划', '日历', '记录', '趋势', '决策', '里程碑', '信号', '回看', '收件箱', '设置', '复盘']) {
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
    for (final label in ['规划', '日历', '记录', '更多']) {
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

  testWidgets('规划页：五个标签、加计划、打卡、目标详情', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pl = app.planner;
    final g = pl.saveGoal(Goal(title: '完成博士论文', horizon: 'year', target: 6, current: 2, measure: '章'));
    pl.saveGoal(Goal(title: '写完第五章', horizon: 'month', parent: g));
    pl.saveHabit(Habit(name: '跑步'));
    await tester.pumpWidget(_wrap(app, const Scaffold(body: PlanPage())));
    await tester.pump(const Duration(milliseconds: 300));
    // 今天：快速添加
    await tester.enterText(find.byType(TextField).first, '改引言');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(pl.todayTasks(DateTime.now()).single.title, '改引言');
    expect(find.text('改引言'), findsOneWidget);
    // 打卡
    await tester.tap(find.widgetWithText(FilterChip, '跑步'));
    await _settle(tester);
    expect(pl.checkinValue(pl.habits().single.id, fmtDate(DateTime.now())), 1);
    for (final tab in ['本周', '本月', '目标', '习惯']) {
      await tester.tap(find.widgetWithText(Tab, tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tester.tap(find.widgetWithText(Tab, '目标'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成博士论文'));
    await tester.pumpAndSettle();
    expect(find.text('2/6 章', findRichText: true), findsNothing);
    expect(find.textContaining('2/6 章'), findsWidgets);
    expect(find.text('写完第五章'), findsOneWidget);
    await tester.tap(find.text('+1章'));
    await _settle(tester);
    expect(pl.goal(g)!.current, 3);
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
      const LookbackPage(),
    ]) {
      await tester.pumpWidget(_wrap(app, page));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull, reason: page.runtimeType.toString());
    }
    await tester.pumpWidget(const SizedBox());
  });
}
