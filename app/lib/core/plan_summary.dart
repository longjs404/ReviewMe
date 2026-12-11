import 'periods.dart';
import 'plan.dart';
import 'repo.dart';
import 'summary.dart';
import 'util.dart';

String planLink(String period, DateTime d) => 'reviewme://plan?period=$period&date=${fmtDate(d)}';

/// 复盘汇总里的“计划、目标和习惯”部分。
List<SumBlock> planBlocks(Repo repo, String cycle, String key, {DateTime? today}) {
  final pl = Planner(repo);
  final (s, e) = rangeOf(cycle, key);
  final out = <SumBlock>[];
  final habits = pl.habits();

  String goalLine(Goal g) {
    final p = pl.goalProgress(g);
    return '${g.title}：${(p * 100).round()}%（${pl.progressText(g)}${g.dueOn.isEmpty ? '' : '，截止 ${g.dueOn}'}）';
  }

  switch (cycle) {
    case 'day':
      final tasks = pl.tasksOnDay(key);
      if (tasks.isNotEmpty) {
        final done = tasks.where((t) => t.done).length;
        out.add(const SumHeading('今天的计划'));
        out.add(
          SumPara(
            [for (final t in tasks) '${t.done ? '✓' : '○'} ${t.title}'].join('\n'),
            link: planLink('day', s),
            tone: done == tasks.length ? Tone.ok : Tone.normal,
          ),
        );
      }
      if (habits.isNotEmpty) {
        final v = pl.checkinsOn(key);
        out.add(const SumHeading('习惯'));
        out.add(SumPara([for (final h in habits) '${(v[h.id] ?? 0) >= h.threshold ? '✓' : '○'} ${h.name}'].join('　')));
      }
    case 'week' || 'month':
      final tasks = pl.tasksFor(cycle, key);
      final name = cycle == 'week' ? '本周' : '本月';
      if (tasks.isNotEmpty) {
        final done = tasks.where((t) => t.done).toList();
        final open = tasks.where((t) => !t.done).toList();
        out.add(SumHeading('$name计划'));
        out.add(
          SumPara(
            '完成 ${done.length}/${tasks.length} 项。'
            '${open.any((t) => t.carried >= 2) ? ' 一拖再拖的：${open.where((t) => t.carried >= 2).map((t) => '${t.title}（顺延 ${t.carried} 次）').join('、')}。' : ''}',
            link: planLink(cycle, s),
            tone: open.any((t) => t.carried >= 2) ? Tone.warn : Tone.normal,
          ),
        );
        out.add(
          SumTable(
            const ['计划', '状态'],
            [
              for (final t in [...done, ...open])
                [
                  t.title,
                  t.done
                      ? '完成 ${t.doneOn.length >= 10 ? t.doneOn.substring(5) : ''}'
                      : (t.carried > 0 ? '未完成（顺延 ${t.carried} 次）' : '未完成'),
                ],
            ],
          ),
        );
      }
      if (cycle == 'month') {
        final weekTasks = <PlanTask>[];
        for (final wk in keysInRange('week', s, e)) {
          weekTasks.addAll(pl.tasksFor('week', wk));
        }
        if (weekTasks.isNotEmpty) {
          out.add(SumPara('各周计划合计完成 ${weekTasks.where((t) => t.done).length}/${weekTasks.length} 项。'));
        }
      }
      final goals = {
        ...pl.goalsFor(cycle, key),
        ...pl.goalsFor(cycle == 'week' ? 'month' : 'year', keyFor(cycle == 'week' ? 'month' : 'year', s)),
      };
      if (goals.isNotEmpty) {
        out.add(const SumHeading('相关目标'));
        final t = today ?? DateTime.now();
        for (final g in goals.take(8)) {
          out.add(SumPara(goalLine(g), link: g.link, tone: pl.behind(g, t) ? Tone.warn : Tone.normal));
        }
      }
      _habitTable(pl, habits, s, e, out);
    default:
      final done = pl
          .goals()
          .where(
            (g) => g.status == 'done' && g.doneOn.compareTo(fmtDate(s)) >= 0 && g.doneOn.compareTo(fmtDate(e)) <= 0,
          )
          .toList();
      final open = pl
          .goals(includeClosed: false)
          .where(
            (g) =>
                g.horizon == cycle ||
                (g.dueOn.isNotEmpty && g.dueOn.compareTo(fmtDate(s)) >= 0 && g.dueOn.compareTo(fmtDate(e)) <= 0),
          )
          .toList();
      if (done.isNotEmpty || open.isNotEmpty) out.add(const SumHeading('目标'));
      if (done.isNotEmpty) out.add(SumPara('完成：${done.map((g) => g.title).join('、')}', tone: Tone.ok));
      for (final g in open.take(10)) {
        out.add(SumPara(goalLine(g), link: g.link));
      }
      final (dn, total) = _tasksBetween(pl, s, e);
      if (total > 0) out.add(SumPara('期间计划项完成 $dn/$total。'));
      _habitTable(pl, habits, s, e, out);
  }
  return out;
}

(int, int) _tasksBetween(Planner pl, DateTime s, DateTime e) {
  var d = 0, n = 0;
  for (final wk in keysInRange('week', s, e)) {
    final (a, b) = pl.completion('week', wk);
    d += a;
    n += b;
  }
  for (final m in keysInRange('month', s, e)) {
    final (a, b) = pl.completion('month', m);
    d += a;
    n += b;
  }
  return (d, n);
}

void _habitTable(Planner pl, List<Habit> habits, DateTime s, DateTime e, List<SumBlock> out) {
  if (habits.isEmpty) return;
  final today = dateOnly(DateTime.now());
  final end = e.isAfter(today) ? today : e;
  if (end.isBefore(s)) return;
  final sum = pl.habitSummary(s, end);
  out.add(const SumHeading('习惯'));
  out.add(
    SumTable(
      const ['习惯', '达标天数', '应打卡'],
      [
        for (final h in habits) [h.name, '${sum[h]?.$1 ?? 0}', '${sum[h]?.$2 ?? 0}'],
      ],
    ),
  );
}
