import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reviewme/app_state.dart';
import 'package:reviewme/core/db.dart';
import 'package:reviewme/core/docx.dart';
import 'package:reviewme/core/excel_mirror.dart';
import 'package:reviewme/core/periods.dart';
import 'package:reviewme/core/plan.dart';
import 'package:reviewme/core/report.dart';
import 'package:reviewme/core/repo.dart';
import 'package:reviewme/core/store.dart';
import 'package:reviewme/core/summary.dart';
import 'package:reviewme/core/util.dart';
import 'package:reviewme/services/linkhub.dart';
import 'package:reviewme/services/reminders.dart';

Repo newRepo(String device) {
  final repo = Repo(NoteStore(AppDatabase.memory(), deviceId: device));
  repo.seedDefaults();
  return repo;
}

String sumText(List<SumBlock> b) => summaryText(b);

void main() {
  test('目标进度：数值、子目标、计划项、手填；落后判断', () {
    final pl = Planner(newRepo('d1'));
    final y = pl.saveGoal(Goal(title: '发三篇论文', horizon: 'year', target: 3, current: 1, measure: '篇'));
    expect(pl.goalProgress(pl.goal(y)!), closeTo(1 / 3, 1e-9));
    expect(pl.progressText(pl.goal(y)!), '1/3 篇');

    final ten = pl.saveGoal(Goal(title: '成为水文 AI 方向独立 PI', horizon: '10y'));
    final a = pl.saveGoal(Goal(title: '子目标 A', horizon: '5y', parent: ten, progress: 0.5));
    final b = pl.saveGoal(Goal(title: '子目标 B', horizon: '5y', parent: ten));
    pl.addTask(PlanTask(title: 'B 的第一步', goal: b));
    final t2 = pl.addTask(PlanTask(title: 'B 的第二步', goal: b));
    pl.setDone(t2, true);
    expect(pl.goalProgress(pl.goal(b)!), 0.5);
    expect(pl.goalProgress(pl.goal(a)!), 0.5);
    expect(pl.goalProgress(pl.goal(ten)!), 0.5);
    expect(pl.goalPath(a), '成为水文 AI 方向独立 PI › 子目标 A');

    // 时间过了 90%，进度 1/3 → 落后
    final g = pl.goal(y)!
      ..startOn = '2026-01-01'
      ..dueOn = '2026-12-31';
    pl.saveGoal(g);
    expect(pl.behind(pl.goal(y)!, DateTime(2026, 12, 1)), isTrue);
    expect(pl.behind(pl.goal(y)!, DateTime(2026, 3, 1)), isFalse);

    // 删除上级：子目标挂到更上一级，计划项解除关联
    pl.deleteGoal(b);
    expect(pl.tasksOfGoal(b), isEmpty);
    pl.deleteGoal(ten);
    expect(pl.goal(a)!.parent, '');
  });

  test('计划：今天、顺延、完成率', () {
    final pl = Planner(newRepo('d1'));
    final now = DateTime(2026, 12, 9); // 周三
    final wk = pl.weekKey(now);
    expect(wk, '2026-W50');
    pl.addTask(PlanTask(title: '今天写引言', day: '2026-12-09', pkey: wk));
    pl.addTask(PlanTask(title: '昨天没做完的', day: '2026-12-08', pkey: wk));
    pl.addTask(PlanTask(title: '今天截止', dueOn: '2026-12-09', pkey: wk));
    pl.addTask(PlanTask(title: '周五做', day: '2026-12-11', pkey: wk));
    final today = pl.todayTasks(now).map((t) => t.title).toSet();
    expect(today, {'今天写引言', '昨天没做完的', '今天截止'});

    // 上周两项，一项完成；顺延没完成的一项
    final prev = shiftKey('week', wk, -1);
    pl.addTask(PlanTask(title: '上周做完的', pkey: prev));
    final open = pl.addTask(PlanTask(title: '上周没做完', pkey: prev));
    pl.setDone(pl.tasksFor('week', prev).firstWhere((t) => t.title == '上周做完的').id, true);
    expect(pl.openCount('week', prev), 1);
    expect(pl.carryOver('week', wk), 1);
    expect(pl.task(open)!.pkey, wk);
    expect(pl.task(open)!.carried, 1);
    expect(pl.completion('week', prev), (1, 1));
    expect(pl.completion('week', wk), (0, 5));
  });

  test('习惯：打勾、计数、连续天数、本周次数', () {
    final pl = Planner(newRepo('d1'));
    final h = pl.saveHabit(Habit(name: '读一篇文献', weekTarget: 5));
    final c = pl.saveHabit(Habit(name: '背单词', kind: 'count', dailyTarget: 2, unit: '组'));
    final today = DateTime(2026, 12, 11); // 周五
    for (var i = 0; i < 4; i++) {
      pl.tapHabit(pl.habit(h)!, fmtDate(addDays(today, -i)));
    }
    var st = pl.habitStats(pl.habit(h)!, today);
    expect(st.streak, 4);
    expect(st.weekCount, 4);
    expect(st.best, 4);
    // 再点一次今天：取消
    pl.tapHabit(pl.habit(h)!, '2026-12-11');
    st = pl.habitStats(pl.habit(h)!, today);
    expect(st.streak, 3); // 今天没打，从昨天算
    expect(st.todayValue, 0);

    pl.tapHabit(pl.habit(c)!, '2026-12-11');
    expect(pl.checkinValue(c, '2026-12-11'), 1);
    expect(pl.habitStats(pl.habit(c)!, today).streak, 0);
    pl.tapHabit(pl.habit(c)!, '2026-12-11');
    expect(pl.habitStats(pl.habit(c)!, today).streak, 1);
    pl.tapHabit(pl.habit(c)!, '2026-12-11'); // 达标后再点清零
    expect(pl.checkinValue(c, '2026-12-11'), 0);

    final sum = pl.habitSummary(DateTime(2026, 12, 7), today);
    expect(sum.entries.firstWhere((e) => e.key.id == h).value, (3, 4));
  });

  test('两台设备同一天打卡合并，计划项同步', () {
    final a = newRepo('dev-a'), b = newRepo('dev-b');
    final pa = Planner(a), pb = Planner(b);
    final h = pa.saveHabit(Habit(name: '运动'));
    b.store.importOps(a.store.allOps());
    pa.setCheckin(h, '2026-12-11', 1);
    pb.setCheckin(h, '2026-12-11', 1);
    pb.addTask(PlanTask(title: '手机上加的', pkey: '2026-W50'));
    a.store.importOps(b.store.allOps());
    b.store.importOps(a.store.allOps());
    expect(a.store.db.select('SELECT COUNT(*) AS n FROM checkins WHERE deleted = 0').first['n'], 1);
    expect(pa.tasksFor('week', '2026-W50').single.title, '手机上加的');
    expect(pb.habits().single.name, '运动');
  });

  test('提交复盘生成下一期计划，重复提交不重复', () {
    final repo = newRepo('d1');
    final pl = Planner(repo);
    expect(pl.syncFromReview('day', '2026-12-11', {'next_first': '改第三章的图'}), contains('明天'));
    final t = pl.tasksOnDay('2026-12-12');
    expect(t.single.title, '改第三章的图');
    expect(t.single.important, isTrue);
    pl.syncFromReview('day', '2026-12-11', {'next_first': '改第三章的图和表'});
    expect(pl.tasksOnDay('2026-12-12').single.title, '改第三章的图和表');

    pl.syncFromReview('week', '2026-W50', {'next_top3': '1. 投稿\n2. 组会报告\n3. 跑完 LSTM 对比'});
    expect(pl.tasksFor('week', '2026-W51').map((t) => t.title), ['投稿', '组会报告', '跑完 LSTM 对比']);
    pl.syncFromReview('week', '2026-W50', {'next_top3': '1. 投稿\n2. 组会报告'});
    expect(pl.tasksFor('week', '2026-W51').length, 2);

    pl.syncFromReview('month', '2026-12', {'next_plan': '每周两次深度工作\n减少会议'});
    expect(pl.tasksFor('month', '2027-01').length, 2);

    expect(pl.syncFromReview('year', '2026', {'next_goals': '- 拿到博士学位\n- 申请博后'}), contains('2'));
    final goals = pl.goals().where((g) => g.horizon == 'year' && g.dueOn == '2027-12-31').map((g) => g.title).toList();
    expect(goals, ['拿到博士学位', '申请博后']);

    repo.savePrefs({'review_to_plan': false});
    expect(pl.syncFromReview('day', '2026-12-12', {'next_first': 'x'}), '');
  });

  test('汇总、年度报告、Excel、AI 材料包含计划和习惯', () {
    final repo = newRepo('d1');
    final pl = Planner(repo);
    final g = pl.saveGoal(
      Goal(title: '完成博士论文', horizon: 'year', dueOn: '2026-12-31', target: 6, current: 4, measure: '章'),
    );
    pl.addTask(PlanTask(title: '写第五章', goal: g, pkey: '2026-W50', day: '2026-12-11'));
    final h = pl.saveHabit(Habit(name: '跑步', weekTarget: 3));
    pl.setCheckin(h, '2026-12-10', 1);

    final day = sumText(buildSummary(repo, 'day', '2026-12-11', today: DateTime(2026, 12, 11)));
    expect(day, contains('今天的计划'));
    expect(day, contains('写第五章'));
    final week = sumText(buildSummary(repo, 'week', '2026-W50', today: DateTime(2026, 12, 11)));
    expect(week, contains('本周计划'));
    expect(week, contains('完成博士论文'));
    expect(week, contains('跑步'));
    final year = buildYearReport(repo, 2026, today: DateTime(2026, 12, 11));
    expect(blocksToMarkdown(year), contains('目标、计划与习惯'));
    expect(buildDocx(year).length, greaterThan(1000));
    expect(buildScopeText(repo, 'week', '2026-W50'), contains('计划、目标与习惯'));
    expect(buildExcelMirror(repo).length, greaterThan(1000));
  });

  test('提醒：排周计划和习惯', () {
    final repo = newRepo('d1');
    final pl = Planner(repo);
    pl.saveHabit(Habit(name: '冥想', remind: '21:00'));
    final now = DateTime(2026, 12, 13, 10); // 周日
    final plan = planReminders(repo, ReminderSettings({}), now, days: 7);
    expect(plan.where((r) => r.payload.startsWith('plan:week:')).length, 1);
    expect(plan.where((r) => r.title.contains('冥想')).length, 7);
    // 下周已经有计划：不提醒
    pl.addTask(PlanTask(title: 'x', pkey: '2026-W51'));
    final plan2 = planReminders(repo, ReminderSettings({}), now, days: 7);
    expect(plan2.where((r) => r.payload.startsWith('plan:week:')), isEmpty);
  });

  test('联动：收 task、写 plan.json 和完成情况；链接', () {
    final tmp = Directory.systemTemp.createTempSync('rm_plan_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final app = AppState.forTest(p.join(tmp.path, 'a'));
    final hub = p.join(tmp.path, 'LinkHub');
    app.linkHub.save({'enabled': true, 'dir': hub});
    final pl = app.planner;
    final now = DateTime.now();
    final g = pl.saveGoal(Goal(title: '专业英语', horizon: 'year'));
    final t = pl.addTask(PlanTask(title: '读完 ERA5 文档', goal: g));
    pl.setDone(t, true);
    final h = pl.saveHabit(Habit(name: '背单词'));
    pl.setCheckin(h, fmtDate(now), 1);

    LinkHub.writeJsonAtomic(p.join(hub, 'inbox', 'reviewme', 'x.json'), {
      'format': 'linkhub-item',
      'version': 1,
      'to': 'reviewme',
      'id': 'w1',
      'from': 'hydrospeak',
      'kind': 'task',
      'created': isoWithOffset(now),
      'title': '本周学完 70 个新词',
      'extra': {'period': 'week', 'goal': '专业英语'},
    });
    final r = app.linkHub.run(now: now);
    expect(r.inbox, 1);
    final item = app.repo.inbox().single;
    expect(item.kind, 'task');

    final plan = jsonDecode(File(p.join(hub, 'reviewme', 'plan.json')).readAsStringSync()) as Map;
    expect(plan['format'], 'reviewme-plan');
    expect((plan['goals'] as List).single['title'], '专业英语');
    expect((plan['week'] as Map)['done'], 1);
    expect((plan['habits'] as List).single['today'], isTrue);
    // 没变化不重写
    expect(app.linkHub.writePlan(now: now), isFalse);

    final month = fmtDate(now).substring(0, 7);
    final own = File(p.join(hub, 'activity', 'reviewme', '$month.json')).readAsStringSync();
    final activity = jsonDecode(own) as Map;
    expect(activity['format'], 'linkhub-activity');
    final events = (activity['days'] as Map)[fmtDate(now)] as List;
    final kinds = events.whereType<Map>().map((e) => e['kind']);
    expect(kinds, containsAll(['task_done', 'habit']));

    expect(AppLink.parse('reviewme://plan?period=month&date=2026-12-01'), isA<LinkPlan>());
    expect((AppLink.parse('reviewme://plan?period=month&date=2026-12-01') as LinkPlan).period, 'month');
    expect(AppLink.parse('reviewme://today'), isA<LinkPlan>());
    expect((AppLink.parse('reviewme://goal?id=$g') as LinkGoal).id, g);
    app.dispose();
  });
}
