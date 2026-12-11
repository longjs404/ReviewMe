import 'package:material_ui/material_ui.dart';

import '../../core/periods.dart';
import '../../core/plan.dart';
import '../../core/util.dart';
import '../../services/linkhub.dart';
import '../common.dart';
import '../theme.dart';
import 'goals_page.dart';
import 'habits_page.dart';

/// 规划：今天、本周、本月、目标、习惯。
class PlanPage extends StatefulWidget {
  const PlanPage({super.key});

  @override
  State<PlanPage> createState() => PlanPageState();
}

class PlanPageState extends State<PlanPage> with SingleTickerProviderStateMixin {
  late final tabs = TabController(length: 5, vsync: this);
  final _weekKey = GlobalKey<PeriodPlanViewState>();
  final _monthKey = GlobalKey<PeriodPlanViewState>();

  /// 打开某一期的计划（链接 reviewme://plan）。
  void openPeriod(String period, DateTime date) {
    switch (period) {
      case 'day':
        tabs.animateTo(0);
      case 'month':
        tabs.animateTo(2);
        WidgetsBinding.instance.addPostFrameCallback((_) => _monthKey.currentState?.goTo(date));
      default:
        tabs.animateTo(1);
        WidgetsBinding.instance.addPostFrameCallback((_) => _weekKey.currentState?.goTo(date));
    }
  }

  void openGoals() => tabs.animateTo(3);

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Material(
        color: Theme.of(context).colorScheme.surface,
        child: TabBar(
          controller: tabs,
          isScrollable: !isWide(context),
          tabAlignment: isWide(context) ? TabAlignment.center : TabAlignment.start,
          tabs: const [
            Tab(text: '今天'),
            Tab(text: '本周'),
            Tab(text: '本月'),
            Tab(text: '目标'),
            Tab(text: '习惯'),
          ],
        ),
      ),
      Expanded(
        child: TabBarView(
          controller: tabs,
          children: [
            const TodayView(),
            PeriodPlanView(key: _weekKey, period: 'week'),
            PeriodPlanView(key: _monthKey, period: 'month'),
            const GoalsView(),
            const HabitsView(),
          ],
        ),
      ),
    ],
  );
}

// ───────────────────────── 今天 ─────────────────────────

class TodayView extends StatelessWidget {
  const TodayView({super.key});

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final pl = app.planner;
    final now = DateTime.now();
    final today = fmtDate(now);
    final tasks = pl.todayTasks(now);
    final open = tasks.where((t) => !t.done).toList();
    final done = tasks.where((t) => t.done).toList();
    final habits = pl.habits();
    final dayEntry = app.repo.entry('day', today);
    final weekKey = pl.weekKey(now);
    final (wd, wt) = pl.completion('week', weekKey);
    final unscheduled = pl.tasksFor('week', weekKey).where((t) => !t.done && t.day.isEmpty).toList();
    return PageBody(
      maxWidth: 820,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
        children: [
          Text(periodLabel('day', today), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            [if (wt > 0) '本周计划完成 $wd/$wt', dayEntry == null ? '今天的日复盘还没写' : '今天的日复盘已提交'].join(' · '),
            style: TextStyle(color: mutedColor(context), fontSize: 12),
          ),
          const SizedBox(height: 8),
          QuickAddTask(
            hint: '加一件今天要做的事',
            build: (title) => PlanTask(title: title, day: today),
          ),
          SectionTitle('待办（${open.length}）'),
          if (open.isEmpty) const EmptyHint('今天没有排事情。可以从本周计划里挑几件排到今天', icon: Icons.wb_sunny_outlined),
          for (final t in open) TaskTile(t, showWhen: true),
          if (unscheduled.isNotEmpty) ...[
            SectionTitle('本周还没排日子的（${unscheduled.length}）'),
            for (final t in unscheduled.take(8))
              TaskTile(
                t,
                trailingAction: IconButton(
                  tooltip: '排到今天',
                  icon: const Icon(Icons.today_outlined, size: 20),
                  onPressed: () => app.planner.saveTask(t..day = today),
                ),
              ),
          ],
          if (habits.isNotEmpty) ...[const SectionTitle('今天的习惯'), HabitChips(habits: habits, day: today)],
          if (done.isNotEmpty) ...[SectionTitle('今天完成（${done.length}）'), for (final t in done) TaskTile(t)],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.bolt),
                label: Text(dayEntry == null ? '写今天的日复盘' : '看今天的日复盘'),
                onPressed: () => app.openLink(dayEntry == null ? const LinkQuick() : LinkReview('day', now)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── 本周 / 本月 ─────────────────────────

class PeriodPlanView extends StatefulWidget {
  const PeriodPlanView({super.key, required this.period});

  final String period;

  @override
  State<PeriodPlanView> createState() => PeriodPlanViewState();
}

class PeriodPlanViewState extends State<PeriodPlanView> with AutomaticKeepAliveClientMixin {
  DateTime date = DateTime.now();

  void goTo(DateTime d) => setState(() => date = d);

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final app = appOf(context);
    final pl = app.planner;
    final period = widget.period;
    final key = keyFor(period, date, pl.anchors);
    final current = keyFor(period, DateTime.now(), pl.anchors);
    final (s, e) = rangeOf(period, key);
    final tasks = pl.tasksFor(period, key);
    final open = tasks.where((t) => !t.done).toList();
    final done = tasks.where((t) => t.done).toList();
    final prevKey = shiftKey(period, key, -1);
    final prevOpen = key.compareTo(current) >= 0 ? pl.openCount(period, prevKey) : 0;
    final goals = pl.goalsFor(period, key);
    final parentGoals = pl.goalsFor(
      period == 'week' ? 'month' : 'year',
      keyFor(period == 'week' ? 'month' : 'year', s, pl.anchors),
    );
    final name = period == 'week' ? '周' : '月';

    final byDay = <String, List<PlanTask>>{};
    final noDay = <PlanTask>[];
    for (final t in open) {
      if (t.day.isNotEmpty && period == 'week') {
        byDay.putIfAbsent(t.day, () => []).add(t);
      } else {
        noDay.add(t);
      }
    }
    final days = byDay.keys.toList()..sort();
    const wk = ['一', '二', '三', '四', '五', '六', '日'];

    return PageBody(
      maxWidth: 860,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '上一$name',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() => date = rangeOf(period, prevKey).$1),
              ),
              Expanded(
                child: Text(
                  periodLabel(period, key),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: '下一$name',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(() => date = rangeOf(period, shiftKey(period, key, 1)).$1),
              ),
              if (key != current)
                TextButton(onPressed: () => setState(() => date = DateTime.now()), child: Text('本$name')),
            ],
          ),
          if (tasks.isNotEmpty) ...[
            LinearProgressIndicator(value: done.length / tasks.length),
            const SizedBox(height: 4),
            Text(
              '完成 ${done.length}/${tasks.length}${open.any((t) => t.carried > 0) ? ' · ${open.where((t) => t.carried > 0).length} 项是顺延来的' : ''}',
              style: TextStyle(fontSize: 12, color: mutedColor(context)),
            ),
          ],
          if (prevOpen > 0)
            Card(
              child: ListTile(
                leading: const Icon(Icons.redo),
                title: Text('上$name还有 $prevOpen 项没完成'),
                subtitle: const Text('顺延到这一期（会记下顺延次数，复盘时能看到哪些事一拖再拖）'),
                trailing: FilledButton.tonal(
                  onPressed: () {
                    final n = pl.carryOver(period, key);
                    toast(context, '已顺延 $n 项');
                  },
                  child: const Text('顺延'),
                ),
              ),
            ),
          const SizedBox(height: 8),
          QuickAddTask(
            hint: '加一项本$name计划',
            build: (title) => PlanTask(title: title, period: period, pkey: key),
          ),
          if (goals.isNotEmpty || parentGoals.isNotEmpty) ...[
            SectionTitle('这一$name对应的目标'),
            for (final g in {...goals, ...parentGoals}.take(6)) GoalTile(g, compact: true),
          ],
          SectionTitle('计划（${open.length}）'),
          if (open.isEmpty) EmptyHint('还没有计划。周一（或月初）花五分钟写下这一$name最重要的几件事', icon: Icons.checklist),
          for (final d in days) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
              child: Text(
                '${d.substring(5)} 周${wk[(parseDay(d)?.weekday ?? 1) - 1]}${d == fmtDate(DateTime.now()) ? '（今天）' : ''}',
                style: TextStyle(fontSize: 12, color: mutedColor(context)),
              ),
            ),
            for (final t in byDay[d]!) TaskTile(t),
          ],
          if (days.isNotEmpty && noDay.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
              child: Text('没排日子', style: TextStyle(fontSize: 12, color: mutedColor(context))),
            ),
          for (final t in noDay) TaskTile(t, showWhen: period == 'month'),
          if (done.isNotEmpty) ...[SectionTitle('已完成（${done.length}）'), for (final t in done) TaskTile(t)],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.edit_note),
              label: Text('写这一$name的复盘'),
              onPressed: () => app.openLink(LinkReview(period, s, key: key)),
            ),
          ),
          Text('${fmtDate(s)} – ${fmtDate(e)}', style: TextStyle(fontSize: 11, color: mutedColor(context))),
        ],
      ),
    );
  }
}

// ───────────────────────── 组件 ─────────────────────────

/// 快速添加一项计划：回车即加。
class QuickAddTask extends StatefulWidget {
  const QuickAddTask({super.key, required this.hint, required this.build});

  final String hint;
  final PlanTask Function(String title) build;

  @override
  State<QuickAddTask> createState() => _QuickAddTaskState();
}

class _QuickAddTaskState extends State<QuickAddTask> {
  final _ctl = TextEditingController();
  final _focus = FocusNode();
  bool _important = false;

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    final title = _ctl.text.trim();
    if (title.isEmpty) return;
    final t = widget.build(title)..important = _important;
    appOf(context, listen: false).planner.addTask(t);
    _ctl.clear();
    setState(() => _important = false);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _ctl,
    focusNode: _focus,
    textInputAction: TextInputAction.done,
    onSubmitted: (_) => _add(),
    decoration: InputDecoration(
      hintText: widget.hint,
      prefixIcon: IconButton(
        tooltip: _important ? '重要' : '标为重要',
        icon: Icon(_important ? Icons.star : Icons.star_border, color: _important ? Colors.amber.shade700 : null),
        onPressed: () => setState(() => _important = !_important),
      ),
      suffixIcon: IconButton(icon: const Icon(Icons.add), onPressed: _add),
      border: const OutlineInputBorder(),
      isDense: true,
    ),
  );
}

/// 一项计划。
class TaskTile extends StatelessWidget {
  const TaskTile(this.t, {super.key, this.showWhen = false, this.trailingAction});

  final PlanTask t;
  final bool showWhen;
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    final app = appOf(context, listen: false);
    final pl = app.planner;
    final today = fmtDate(DateTime.now());
    final goal = t.goal.isEmpty ? null : pl.goal(t.goal);
    final overdue = !t.done && t.dueOn.isNotEmpty && t.dueOn.compareTo(today) < 0;
    final late = !t.done && t.day.isNotEmpty && t.day.compareTo(today) < 0;
    final sub = [
      if (goal != null) '🎯 ${goal.title}',
      if (showWhen && t.day.isNotEmpty && t.day != today) '排在 ${t.day.substring(5)}',
      if (t.dueOn.isNotEmpty) '${overdue ? '已过期' : '截止'} ${t.dueOn.substring(5)}',
      if (late) '原定 ${t.day.substring(5)}',
      if (t.carried > 0) '顺延 ${t.carried} 次',
      if (t.source.isNotEmpty) '来自 ${t.source}',
    ];
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 2),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.only(left: 4, right: 4),
        leading: Checkbox(value: t.done, onChanged: (v) => pl.setDone(t.id, v ?? false)),
        title: Text(
          t.title,
          style: TextStyle(
            decoration: t.done ? TextDecoration.lineThrough : null,
            color: t.done ? mutedColor(context) : null,
            fontWeight: t.important && !t.done ? FontWeight.w600 : null,
          ),
        ),
        subtitle: sub.isEmpty
            ? null
            : Text(sub.join(' · '), style: TextStyle(fontSize: 12, color: overdue || late ? warnColor(context) : null)),
        onTap: () => editTask(context, t),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (t.important) Icon(Icons.star, size: 16, color: Colors.amber.shade700),
            if (t.link.isNotEmpty)
              IconButton(
                tooltip: '打开来源',
                icon: const Icon(Icons.open_in_new, size: 18),
                onPressed: () => openExternal(context, t.link),
              ),
            ?trailingAction,
            PopupMenuButton<String>(
              onSelected: (v) {
                final now = DateTime.now();
                switch (v) {
                  case 'today':
                    pl.saveTask(t..day = fmtDate(now));
                  case 'tomorrow':
                    final d = addDays(now, 1);
                    pl.saveTask(
                      t
                        ..day = fmtDate(d)
                        ..pkey = t.period == 'week' ? pl.weekKey(d) : t.pkey,
                    );
                  case 'next':
                    pl.saveTask(
                      t
                        ..pkey = shiftKey(t.period, t.pkey, 1)
                        ..day = ''
                        ..carried = t.carried + 1,
                    );
                  case 'important':
                    pl.saveTask(t..important = !t.important);
                  case 'delete':
                    pl.deleteTask(t.id);
                    toast(context, '已删除');
                }
              },
              itemBuilder: (_) => [
                if (!t.done) const PopupMenuItem(value: 'today', child: Text('排到今天')),
                if (!t.done) const PopupMenuItem(value: 'tomorrow', child: Text('排到明天')),
                if (!t.done) PopupMenuItem(value: 'next', child: Text(t.period == 'month' ? '移到下个月' : '移到下周')),
                PopupMenuItem(value: 'important', child: Text(t.important ? '取消重要' : '标为重要')),
                const PopupMenuItem(value: 'delete', child: Text('删除')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> editTask(BuildContext context, PlanTask t) =>
    showPanel<void>(context, title: t.id.isEmpty ? '添加计划' : '计划', builder: (c) => _TaskForm(t));

class _TaskForm extends StatefulWidget {
  const _TaskForm(this.t);

  final PlanTask t;

  @override
  State<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<_TaskForm> {
  late final title = TextEditingController(text: widget.t.title);
  late final notes = TextEditingController(text: widget.t.notes);
  late String goal = widget.t.goal;
  late String period = widget.t.period;
  late String day = widget.t.day;
  late String due = widget.t.dueOn;
  late bool important = widget.t.important;
  late bool done = widget.t.done;

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    super.dispose();
  }

  void _save() {
    final pl = appOf(context, listen: false).planner;
    if (title.text.trim().isEmpty) {
      toast(context, '写一下要做什么');
      return;
    }
    final t = widget.t;
    final periodChanged = t.period != period || t.pkey.isEmpty;
    t
      ..title = title.text
      ..notes = notes.text
      ..goal = goal
      ..period = period
      ..day = day
      ..dueOn = due
      ..important = important;
    final anchorDay = parseDay(day) ?? parseDay(due);
    if (periodChanged || (anchorDay != null && period == 'week' && day.isNotEmpty)) {
      final d = anchorDay ?? DateTime.now();
      t.pkey = period == 'month' ? pl.monthKey(d) : pl.weekKey(d);
    }
    if (done != t.done) {
      t
        ..done = done
        ..doneOn = done ? fmtDate(DateTime.now()) : '';
    }
    pl.saveTask(t);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = appOf(context, listen: false);
    final goals = app.planner.goals(includeClosed: false);
    if (goal.isNotEmpty && !goals.any((g) => g.id == goal)) {
      final g = app.planner.goal(goal);
      if (g != null) goals.add(g);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      shrinkWrap: true,
      children: [
        TextField(
          controller: title,
          autofocus: widget.t.id.isEmpty,
          decoration: const InputDecoration(labelText: '要做什么'),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: goals.any((g) => g.id == goal) ? goal : '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: '属于哪个目标'),
          items: [
            const DropdownMenuItem(value: '', child: Text('（不挂目标）')),
            for (final g in goals)
              DropdownMenuItem(
                value: g.id,
                child: Text('${horizonNames[g.horizon] ?? ''} · ${g.title}', overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => goal = v ?? ''),
        ),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'week', label: Text('周计划')),
            ButtonSegment(value: 'month', label: Text('月计划')),
          ],
          selected: {period},
          onSelectionChanged: (s) => setState(() => period = s.first),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.today_outlined, size: 18),
              label: Text(day.isEmpty ? '排到哪天' : '排在 $day'),
              onPressed: () async {
                final d = await pickDay(context, day);
                if (d != null) setState(() => day = d);
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.event_busy_outlined, size: 18),
              label: Text(due.isEmpty ? '截止日期' : '截止 $due'),
              onPressed: () async {
                final d = await pickDay(context, due);
                if (d != null) setState(() => due = d);
              },
            ),
            FilterChip(label: const Text('重要'), selected: important, onSelected: (v) => setState(() => important = v)),
            if (widget.t.id.isNotEmpty)
              FilterChip(label: const Text('已完成'), selected: done, onSelected: (v) => setState(() => done = v)),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: notes,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(labelText: '备注'),
        ),
        if (widget.t.source.isNotEmpty || widget.t.carried > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              [
                if (widget.t.source.isNotEmpty) '来自 ${widget.t.source}',
                if (widget.t.carried > 0) '已顺延 ${widget.t.carried} 次',
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: mutedColor(context)),
            ),
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (widget.t.id.isNotEmpty)
              TextButton(
                onPressed: () {
                  app.planner.deleteTask(widget.t.id);
                  Navigator.of(context).pop();
                },
                child: Text('删除', style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const Spacer(),
            FilledButton(onPressed: _save, child: const Text('保存')),
          ],
        ),
      ],
    );
  }
}
