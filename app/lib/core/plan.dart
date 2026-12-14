import 'model.dart';
import 'periods.dart';
import 'repo.dart';
import 'util.dart';
import 'valuefmt.dart';

/// 目标的时间跨度（从长到短）。
const goalHorizons = ['10y', '5y', '3y', 'year', 'month', 'week'];
const horizonNames = {'10y': '十年', '5y': '五年', '3y': '三年', 'year': '年度', 'month': '月度', 'week': '本周'};

/// 下一级跨度（拆解时默认用）。
String? childHorizon(String h) {
  final i = goalHorizons.indexOf(h);
  return i < 0 || i == goalHorizons.length - 1 ? null : goalHorizons[i + 1];
}

const goalStatuses = {'active': '进行中', 'done': '已完成', 'paused': '暂停', 'dropped': '放弃'};
const defaultGoalAreas = ['科研', '职业', '学习', '健康', '家庭', '财务', '其他'];

class Goal {
  Goal({
    this.id = '',
    this.title = '',
    this.horizon = 'year',
    this.parent = '',
    this.area = '',
    this.why = '',
    this.measure = '',
    this.target = 0,
    this.current = 0,
    this.progress = 0,
    this.startOn = '',
    this.dueOn = '',
    this.status = 'active',
    this.doneOn = '',
    this.sort = 0,
    this.created = 0,
  });

  factory Goal.fromRow(Map<String, Object?> r) => Goal(
    id: asStr(r['id']),
    title: asStr(r['title']),
    horizon: asStr(r['horizon'], 'year'),
    parent: asStr(r['parent']),
    area: asStr(r['area']),
    why: asStr(r['why']),
    measure: asStr(r['measure']),
    target: asDouble(r['target']),
    current: asDouble(r['current']),
    progress: asDouble(r['progress']),
    startOn: asStr(r['start_on']),
    dueOn: asStr(r['due_on']),
    status: asStr(r['status'], 'active'),
    doneOn: asStr(r['done_on']),
    sort: asDouble(r['sort']),
    created: asInt(r['created']),
  );

  String id;
  String title;
  String horizon;
  String parent;
  String area;
  String why;
  String measure;
  double target;
  double current;
  double progress;
  String startOn;
  String dueOn;
  String status;
  String doneOn;
  double sort;
  int created;

  bool get active => status == 'active';
  bool get hasTarget => target > 0;

  Map<String, Object?> toFields() => {
    'title': title.trim(),
    'horizon': horizon,
    'parent': parent,
    'area': area,
    'why': why,
    'measure': measure.trim(),
    'target': target,
    'current': current,
    'progress': progress,
    'start_on': startOn,
    'due_on': dueOn,
    'status': status,
    'done_on': doneOn,
    'sort': sort,
  };

  String get link => 'reviewme://goal?id=${Uri.encodeQueryComponent(id)}';
}

class PlanTask {
  PlanTask({
    this.id = '',
    this.title = '',
    this.notes = '',
    this.goal = '',
    this.period = 'week',
    this.pkey = '',
    this.day = '',
    this.dueOn = '',
    this.important = false,
    this.done = false,
    this.doneOn = '',
    this.carried = 0,
    this.source = '',
    this.link = '',
    this.sort = 0,
    this.created = 0,
  });

  factory PlanTask.fromRow(Map<String, Object?> r) => PlanTask(
    id: asStr(r['id']),
    title: asStr(r['title']),
    notes: asStr(r['notes']),
    goal: asStr(r['goal']),
    period: asStr(r['period'], 'week'),
    pkey: asStr(r['pkey']),
    day: asStr(r['day']),
    dueOn: asStr(r['due_on']),
    important: asInt(r['important']) == 1,
    done: asInt(r['done']) == 1,
    doneOn: asStr(r['done_on']),
    carried: asInt(r['carried']),
    source: asStr(r['source']),
    link: asStr(r['link']),
    sort: asDouble(r['sort']),
    created: asInt(r['created']),
  );

  String id;
  String title;
  String notes;
  String goal;
  String period;
  String pkey;
  String day;
  String dueOn;
  bool important;
  bool done;
  String doneOn;
  int carried;
  String source;
  String link;
  double sort;
  int created;

  Map<String, Object?> toFields() => {
    'title': title.trim(),
    'notes': notes,
    'goal': goal,
    'period': period,
    'pkey': pkey,
    'day': day,
    'due_on': dueOn,
    'important': important,
    'done': done,
    'done_on': doneOn,
    'carried': carried,
    'source': source,
    'link': link,
    'sort': sort,
  };
}

class Habit {
  Habit({
    this.id = '',
    this.name = '',
    this.goal = '',
    this.kind = 'check',
    this.unit = '',
    this.dailyTarget = 1,
    this.weekTarget = 7,
    this.remind = '',
    this.sort = 0,
    this.archived = false,
    this.created = 0,
  });

  factory Habit.fromRow(Map<String, Object?> r) => Habit(
    id: asStr(r['id']),
    name: asStr(r['name']),
    goal: asStr(r['goal']),
    kind: asStr(r['kind'], 'check'),
    unit: asStr(r['unit']),
    dailyTarget: asDouble(r['daily_target'], 1),
    weekTarget: asInt(r['week_target'], 7),
    remind: asStr(r['remind']),
    sort: asDouble(r['sort']),
    archived: asInt(r['archived']) == 1,
    created: asInt(r['created']),
  );

  String id;
  String name;
  String goal;
  String kind;
  String unit;
  double dailyTarget;
  int weekTarget;
  String remind;
  double sort;
  bool archived;
  int created;

  bool get isCount => kind == 'count';
  double get threshold => isCount ? (dailyTarget <= 0 ? 1 : dailyTarget) : 1;

  Map<String, Object?> toFields() => {
    'name': name.trim(),
    'goal': goal,
    'kind': kind,
    'unit': unit.trim(),
    'daily_target': dailyTarget,
    'week_target': weekTarget.clamp(1, 7),
    'remind': remind,
    'sort': sort,
    'archived': archived,
  };
}

/// 一个习惯的统计。
class HabitStats {
  HabitStats(this.streak, this.best, this.weekCount, this.todayValue, this.rate30);

  final int streak;
  final int best;
  final int weekCount;
  final double todayValue;

  /// 最近 30 天完成的比例。
  final double rate30;
}

/// 计划、目标和习惯的读写与统计。
class Planner {
  Planner(this.repo);

  final Repo repo;

  List<Map<String, Object?>> _q(String sql, [List<Object?> args = const []]) => [
    for (final r in repo.store.db.select(sql, args)) Map<String, Object?>.from(r),
  ];

  int get _now => repo.store.clock.nowMs();
  Map<String, int> get anchors => repo.prefs.anchors;

  String weekKey(DateTime d) => keyFor('week', d, anchors);
  String monthKey(DateTime d) => keyFor('month', d, anchors);

  // ───────────────────────── 目标 ─────────────────────────

  List<Goal> goals({bool includeClosed = true}) => [
    for (final r in _q(
      'SELECT * FROM goals WHERE deleted = 0 ${includeClosed ? '' : "AND status IN ('active','paused')"} '
      'ORDER BY sort, due_on, created',
    ))
      Goal.fromRow(r),
  ];

  Goal? goal(String id) {
    if (id.isEmpty) return null;
    final r = repo.store.rawRow(ET.goal, id);
    if (r == null || asInt(r['deleted']) == 1) return null;
    return Goal.fromRow(r);
  }

  List<Goal> childGoals(String id) => [
    for (final r in _q('SELECT * FROM goals WHERE deleted = 0 AND parent = ? ORDER BY sort, due_on, created', [id]))
      Goal.fromRow(r),
  ];

  String saveGoal(Goal g) {
    if (g.status == 'done' && g.doneOn.isEmpty) g.doneOn = fmtDate(DateTime.now());
    if (g.status != 'done') g.doneOn = '';
    if (g.id.isEmpty) {
      if (g.sort == 0) g.sort = _now.toDouble();
      g.id = repo.store.create(ET.goal, {...g.toFields(), 'created': _now});
    } else {
      repo.store.update(ET.goal, g.id, g.toFields());
    }
    return g.id;
  }

  /// 删除目标：子目标挂到上一级，计划项和习惯解除关联。
  void deleteGoal(String id) {
    final g = goal(id);
    if (g == null) return;
    repo.store.db.tx(() {
      for (final c in childGoals(id)) {
        repo.store.update(ET.goal, c.id, {'parent': g.parent});
      }
      for (final r in _q('SELECT id FROM tasks WHERE deleted = 0 AND goal = ?', [id])) {
        repo.store.update(ET.task, asStr(r['id']), {'goal': ''});
      }
      for (final r in _q('SELECT id FROM habits WHERE deleted = 0 AND goal = ?', [id])) {
        repo.store.update(ET.habit, asStr(r['id']), {'goal': ''});
      }
      repo.store.delete(ET.goal, id);
    });
  }

  /// 目标进度 0–1：完成=1；有数值目标按 current/target；有子目标取平均；有计划项按完成比例；否则手填。
  double goalProgress(Goal g, [Set<String>? seen]) {
    if (g.status == 'done') return 1;
    if (g.hasTarget) return (g.current / g.target).clamp(0.0, 1.0);
    final visited = seen ?? <String>{};
    if (!visited.add(g.id)) return g.progress.clamp(0.0, 1.0);
    final kids = childGoals(g.id).where((c) => c.status != 'dropped').toList();
    if (kids.isNotEmpty) {
      return kids.map((c) => goalProgress(c, visited)).fold<double>(0, (a, b) => a + b) / kids.length;
    }
    final t = _q('SELECT COUNT(*) AS n, SUM(done) AS d FROM tasks WHERE deleted = 0 AND goal = ?', [g.id]).first;
    final n = asInt(t['n']);
    if (n > 0) return asInt(t['d']) / n;
    return g.progress.clamp(0.0, 1.0);
  }

  /// 进度说明（数值目标写“12/20 篇”，计划项写“完成 3/5 项”）。
  String progressText(Goal g) {
    if (g.hasTarget) return '${fmtNum(g.current)}/${fmtNum(g.target)}${g.measure.isEmpty ? '' : ' ${g.measure}'}';
    final kids = childGoals(g.id).where((c) => c.status != 'dropped').length;
    if (kids > 0) return '$kids 个子目标';
    final t = _q('SELECT COUNT(*) AS n, SUM(done) AS d FROM tasks WHERE deleted = 0 AND goal = ?', [g.id]).first;
    final n = asInt(t['n']);
    if (n > 0) return '完成 ${asInt(t['d'])}/$n 项';
    return '${(goalProgress(g) * 100).round()}%';
  }

  /// 按时间进度看是否落后：已过时间比例比完成比例多 20% 以上。
  bool behind(Goal g, DateTime today) {
    if (!g.active || g.dueOn.isEmpty) return false;
    final due = parseDay(g.dueOn);
    if (due == null) return false;
    final start = parseDay(g.startOn) ?? fromMs(g.created == 0 ? today.millisecondsSinceEpoch : g.created);
    final total = due.difference(start).inDays;
    if (total <= 0) return today.isAfter(due);
    final elapsed = (today.difference(start).inDays / total).clamp(0.0, 1.0);
    return elapsed - goalProgress(g) > 0.2;
  }

  /// 目标的完整路径（十年 › 五年 › …），用于显示。
  String goalPath(String id) {
    final parts = <String>[];
    var g = goal(id);
    final seen = <String>{};
    while (g != null && seen.add(g.id)) {
      parts.insert(0, g.title);
      g = goal(g.parent);
    }
    return parts.join(' › ');
  }

  /// 某个周期内正在进行、到期日落在这个周期或跨度等于这个周期的目标。
  List<Goal> goalsFor(String cycle, String key) {
    final (s, e) = rangeOf(cycle, key);
    final ss = fmtDate(s), es = fmtDate(e);
    return goals(includeClosed: false).where((g) {
      if (g.horizon == cycle) return g.dueOn.isEmpty || (g.dueOn.compareTo(ss) >= 0);
      return g.dueOn.isNotEmpty && g.dueOn.compareTo(ss) >= 0 && g.dueOn.compareTo(es) <= 0;
    }).toList();
  }

  // ───────────────────────── 计划项 ─────────────────────────

  PlanTask? task(String id) {
    final r = repo.store.rawRow(ET.task, id);
    if (r == null || asInt(r['deleted']) == 1) return null;
    return PlanTask.fromRow(r);
  }

  List<PlanTask> tasksFor(String period, String pkey) => [
    for (final r in _q(
      'SELECT * FROM tasks WHERE deleted = 0 AND period = ? AND pkey = ? ORDER BY done, important DESC, sort, created',
      [period, pkey],
    ))
      PlanTask.fromRow(r),
  ];

  List<PlanTask> tasksOfGoal(String goalId) => [
    for (final r in _q('SELECT * FROM tasks WHERE deleted = 0 AND goal = ? ORDER BY done, pkey DESC, sort', [goalId]))
      PlanTask.fromRow(r),
  ];

  /// 今天要做的：排到今天的、今天到期或已经过期没做的、今天做完的。
  List<PlanTask> todayTasks(DateTime today) {
    final t = fmtDate(today);
    return [
      for (final r in _q(
        'SELECT * FROM tasks WHERE deleted = 0 AND ('
        '(day = ?) OR (done = 0 AND day <> \'\' AND day < ?) OR (done = 0 AND due_on <> \'\' AND due_on <= ?) OR (done = 1 AND done_on = ?)'
        ') ORDER BY done, important DESC, sort, created',
        [t, t, t, t],
      ))
        PlanTask.fromRow(r),
    ];
  }

  /// 排在某天或在某天完成的计划项（复盘汇总用）。
  List<PlanTask> tasksOnDay(String day) => [
    for (final r in _q(
      'SELECT * FROM tasks WHERE deleted = 0 AND (day = ? OR (done = 1 AND done_on = ?)) ORDER BY done DESC, sort',
      [day, day],
    ))
      PlanTask.fromRow(r),
  ];

  /// 某个日期范围内完成的计划项。
  List<PlanTask> doneBetween(String start, String end) => [
    for (final r in _q(
      'SELECT * FROM tasks WHERE deleted = 0 AND done = 1 AND done_on >= ? AND done_on <= ? ORDER BY done_on, sort',
      [start, end],
    ))
      PlanTask.fromRow(r),
  ];

  String addTask(PlanTask t) {
    if (t.pkey.isEmpty) {
      final d = parseDay(t.day) ?? DateTime.now();
      t.pkey = t.period == 'month' ? monthKey(d) : weekKey(d);
    }
    if (t.sort == 0) t.sort = _now.toDouble();
    t.id = repo.store.create(ET.task, {...t.toFields(), 'created': _now});
    return t.id;
  }

  void saveTask(PlanTask t) {
    if (t.id.isEmpty) {
      addTask(t);
    } else {
      repo.store.update(ET.task, t.id, t.toFields());
    }
  }

  void setDone(String id, bool done, {DateTime? on}) =>
      repo.store.update(ET.task, id, {'done': done, 'done_on': done ? fmtDate(on ?? DateTime.now()) : ''});

  void deleteTask(String id) => repo.store.delete(ET.task, id);

  /// 把上一期没完成的计划项顺延到 [pkey]，返回顺延了几项。
  int carryOver(String period, String pkey) {
    final prev = shiftKey(period, pkey, -1);
    final open = tasksFor(period, prev).where((t) => !t.done).toList();
    repo.store.db.tx(() {
      for (final t in open) {
        repo.store.update(ET.task, t.id, {'pkey': pkey, 'carried': t.carried + 1, 'day': ''});
      }
    });
    return open.length;
  }

  int openCount(String period, String pkey) => asInt(
    _q('SELECT COUNT(*) AS n FROM tasks WHERE deleted = 0 AND done = 0 AND period = ? AND pkey = ?', [
      period,
      pkey,
    ]).first['n'],
  );

  /// 计划完成情况 (完成, 总数)。
  (int, int) completion(String period, String pkey) {
    final r = _q('SELECT COUNT(*) AS n, SUM(done) AS d FROM tasks WHERE deleted = 0 AND period = ? AND pkey = ?', [
      period,
      pkey,
    ]).first;
    return (asInt(r['d']), asInt(r['n']));
  }

  // ───────────────────────── 复盘 → 计划 ─────────────────────────

  /// 提交复盘后，把“明天第一件事”“下周三件事”“下个月的计划调整”“明年的三个目标”放进下一期的计划或目标。
  /// ID 固定，重新提交只更新还没完成的条目，不会重复。返回说明文字（没加任何东西返回空）。
  String syncFromReview(String cycle, String key, Map<String, dynamic> answers) {
    if (repo.prefs.m['review_to_plan'] == false) return '';
    final (s, e) = rangeOf(cycle, key);
    var n = 0;
    void upsertTask(
      String id,
      String title,
      String period,
      String pkey, {
      String day = '',
      bool important = false,
      String source = '',
    }) {
      final row = repo.store.rawRow(ET.task, id);
      if (row != null && asInt(row['done']) == 1 && asInt(row['deleted']) == 0) return;
      final fields = <String, Object?>{
        'title': title,
        'period': period,
        'pkey': pkey,
        'day': day,
        'important': important,
        'source': source,
        'deleted': false,
      };
      if (row == null) {
        repo.store.create(ET.task, {...fields, 'done': false, 'sort': _now.toDouble(), 'created': _now}, id: id);
      } else {
        repo.store.update(ET.task, id, fields);
      }
      n++;
    }

    void dropExtra(String prefix, int keep) {
      for (final r in _q("SELECT id, done FROM tasks WHERE deleted = 0 AND id LIKE ?", ['$prefix%'])) {
        final idx = int.tryParse(asStr(r['id']).substring(prefix.length)) ?? 0;
        if (idx >= keep && asInt(r['done']) == 0) repo.store.delete(ET.task, asStr(r['id']));
      }
    }

    switch (cycle) {
      case 'day':
        final t = asStr(answers['next_first']).trim();
        final tomorrow = addDays(s, 1);
        if (t.isNotEmpty) {
          upsertTask(
            'rv-day-$key-next',
            t,
            'week',
            weekKey(tomorrow),
            day: fmtDate(tomorrow),
            important: true,
            source: '日复盘',
          );
        }
        if (n > 0) return '已把“明天第一件事”排到明天';
      case 'week':
        final items = splitItems(answers['next_top3'], limit: 6);
        final next = addDays(e, 1);
        for (var i = 0; i < items.length; i++) {
          upsertTask('rv-week-$key-$i', items[i], 'week', weekKey(next), important: true, source: '周复盘');
        }
        dropExtra('rv-week-$key-', items.length);
        if (n > 0) return '已把下周最重要的 $n 件事加入下周计划';
      case 'month':
        final items = splitItems(answers['next_plan'], limit: 8);
        final next = addDays(e, 1);
        for (var i = 0; i < items.length; i++) {
          upsertTask('rv-month-$key-$i', items[i], 'month', monthKey(next), source: '月复盘');
        }
        dropExtra('rv-month-$key-', items.length);
        if (n > 0) return '已把 $n 项计划调整加入下个月计划';
      case 'year':
        final items = splitItems(answers['next_goals'], limit: 6);
        final ny = e.year + 1;
        for (var i = 0; i < items.length; i++) {
          final id = 'rv-year-$key-$i';
          final row = repo.store.rawRow(ET.goal, id);
          if (row != null && asStr(row['status']) != 'active') continue;
          final fields = <String, Object?>{
            'title': items[i],
            'horizon': 'year',
            'start_on': '$ny-01-01',
            'due_on': '$ny-12-31',
            'deleted': false,
          };
          if (row == null) {
            repo.store.create(ET.goal, {
              ...fields,
              'status': 'active',
              'sort': _now.toDouble(),
              'created': _now,
            }, id: id);
          } else {
            repo.store.update(ET.goal, id, fields);
          }
          n++;
        }
        if (n > 0) return '已把明年的 $n 个目标加入目标页';
    }
    return '';
  }

  // ───────────────────────── 习惯 ─────────────────────────

  List<Habit> habits({bool includeArchived = false}) => [
    for (final r in _q(
      'SELECT * FROM habits WHERE deleted = 0 ${includeArchived ? '' : 'AND archived = 0'} ORDER BY sort, created',
    ))
      Habit.fromRow(r),
  ];

  Habit? habit(String id) {
    final r = repo.store.rawRow(ET.habit, id);
    if (r == null || asInt(r['deleted']) == 1) return null;
    return Habit.fromRow(r);
  }

  String saveHabit(Habit h) {
    if (h.id.isEmpty) {
      if (h.sort == 0) h.sort = _now.toDouble();
      h.id = repo.store.create(ET.habit, {...h.toFields(), 'created': _now});
    } else {
      repo.store.update(ET.habit, h.id, h.toFields());
    }
    return h.id;
  }

  void deleteHabit(String id) => repo.store.delete(ET.habit, id);

  double checkinValue(String habitId, String day) {
    final r = repo.store.rawRow(ET.checkin, '$habitId:$day');
    if (r == null || asInt(r['deleted']) == 1) return 0;
    return asDouble(r['value']);
  }

  void setCheckin(String habitId, String day, double value, {String? note}) {
    final id = '$habitId:$day';
    if (value <= 0) {
      if (repo.store.rawRow(ET.checkin, id) != null) repo.store.update(ET.checkin, id, {'value': 0.0, 'deleted': true});
      return;
    }
    repo.store.upsert(ET.checkin, id, {'habit': habitId, 'day': day, 'value': value, 'deleted': false, 'note': ?note});
  }

  /// 勾选型：切换；计数型：加一个单位（达到目标后再点清零）。
  void tapHabit(Habit h, String day) {
    final v = checkinValue(h.id, day);
    if (!h.isCount) {
      setCheckin(h.id, day, v > 0 ? 0 : 1);
    } else {
      setCheckin(h.id, day, v >= h.threshold ? 0 : v + 1);
    }
  }

  /// 打卡记录：日期 → 数值。
  Map<String, double> checkins(String habitId, String start, String end) => {
    for (final r in _q('SELECT day, value FROM checkins WHERE deleted = 0 AND habit = ? AND day >= ? AND day <= ?', [
      habitId,
      start,
      end,
    ]))
      asStr(r['day']): asDouble(r['value']),
  };

  /// 所有习惯某天的打卡情况。
  Map<String, double> checkinsOn(String day) => {
    for (final r in _q('SELECT habit, value FROM checkins WHERE deleted = 0 AND day = ?', [day]))
      asStr(r['habit']): asDouble(r['value']),
  };

  HabitStats habitStats(Habit h, DateTime today) {
    final t = dateOnly(today);
    final from = addDays(t, -400);
    final m = checkins(h.id, fmtDate(from), fmtDate(t));
    bool ok(DateTime d) => (m[fmtDate(d)] ?? 0) >= h.threshold;
    var streak = 0;
    var d = ok(t) ? t : addDays(t, -1);
    while (ok(d)) {
      streak++;
      d = addDays(d, -1);
    }
    var best = 0, run = 0;
    for (var x = from; !x.isAfter(t); x = addDays(x, 1)) {
      if (ok(x)) {
        run++;
        if (run > best) best = run;
      } else {
        run = 0;
      }
    }
    final ws = addDays(t, -(t.weekday - 1));
    var wc = 0;
    for (var x = ws; !x.isAfter(t); x = addDays(x, 1)) {
      if (ok(x)) wc++;
    }
    var c30 = 0;
    for (var i = 0; i < 30; i++) {
      if (ok(addDays(t, -i))) c30++;
    }
    return HabitStats(streak, best, wc, m[fmtDate(t)] ?? 0, c30 / 30);
  }

  /// 一段时间里习惯完成的天数（汇总用）：习惯 → (达标天数, 应打卡天数)。
  Map<Habit, (int, int)> habitSummary(DateTime start, DateTime end) {
    final out = <Habit, (int, int)>{};
    final days = end.difference(start).inDays + 1;
    for (final h in habits()) {
      final m = checkins(h.id, fmtDate(start), fmtDate(end));
      final ok = m.values.where((v) => v >= h.threshold).length;
      final expected = (h.weekTarget * days / 7).round().clamp(1, days);
      out[h] = (ok, expected);
    }
    return out;
  }
}
