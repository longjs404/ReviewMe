import 'package:material_ui/material_ui.dart';

import '../../ai/llm.dart';
import '../../core/model.dart';
import '../../core/plan.dart';
import '../../core/util.dart';
import '../common.dart';
import '../theme.dart';
import 'plan_page.dart';

/// 目标：按十年、五年、三年、年度、月度、本周分层，子目标挂在上一级下面。
class GoalsView extends StatefulWidget {
  const GoalsView({super.key});

  @override
  State<GoalsView> createState() => _GoalsViewState();
}

class _GoalsViewState extends State<GoalsView> with AutomaticKeepAliveClientMixin {
  bool showClosed = false;
  String area = '';

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final app = appOf(context);
    final pl = app.planner;
    final all = pl.goals(includeClosed: showClosed);
    final areas = {
      for (final g in pl.goals())
        if (g.area.isNotEmpty) g.area,
    }.toList()..sort();
    final list = area.isEmpty ? all : all.where((g) => g.area == area).toList();
    final ids = {for (final g in list) g.id};
    // 顶层：没有上级，或上级不在当前列表里
    final roots = list.where((g) => g.parent.isEmpty || !ids.contains(g.parent)).toList();
    final today = DateTime.now();
    final behind = list.where((g) => pl.behind(g, today)).toList();

    List<Widget> tree(Goal g, int depth) => [
      Padding(
        padding: EdgeInsets.only(left: depth * 18.0),
        child: GoalTile(g),
      ),
      for (final c in list.where((c) => c.parent == g.id)) ...tree(c, depth + 1),
    ];

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'goal-add',
        onPressed: () => editGoal(context, Goal()),
        icon: const Icon(Icons.add),
        label: const Text('新目标'),
      ),
      body: PageBody(
        maxWidth: 900,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  label: const Text('全部'),
                  selected: area.isEmpty,
                  onSelected: (_) => setState(() => area = ''),
                ),
                for (final a in areas)
                  ChoiceChip(label: Text(a), selected: area == a, onSelected: (_) => setState(() => area = a)),
                FilterChip(
                  label: const Text('显示已完成和放弃的'),
                  selected: showClosed,
                  onSelected: (v) => setState(() => showClosed = v),
                ),
              ],
            ),
            if (behind.isNotEmpty)
              Card(
                color: Theme.of(context).colorScheme.errorContainer.withValues(alpha: 0.4),
                child: ListTile(
                  leading: Icon(Icons.schedule, color: warnColor(context)),
                  title: Text('${behind.length} 个目标进度落后于时间'),
                  subtitle: Text(behind.map((g) => g.title).take(4).join('、')),
                ),
              ),
            if (list.isEmpty)
              const EmptyHint(
                '从最远的说起：十年后想成为什么样的人，三年里要拿到什么，今年要完成什么。\n'
                '每个目标可以拆成下一级的子目标，再拆成周计划。',
                icon: Icons.flag_outlined,
              ),
            for (final h in goalHorizons) ...[
              if (roots.any((g) => g.horizon == h)) SectionTitle(horizonNames[h]!),
              for (final g in roots.where((g) => g.horizon == h)) ...tree(g, 0),
            ],
          ],
        ),
      ),
    );
  }
}

/// 一个目标（进度条、到期、状态）。
class GoalTile extends StatelessWidget {
  const GoalTile(this.g, {super.key, this.compact = false});

  final Goal g;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final pl = appOf(context, listen: false).planner;
    final p = pl.goalProgress(g);
    final behind = pl.behind(g, DateTime.now());
    final closed = !g.active;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => openGoal(context, g.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (g.status == 'done') Icon(Icons.check_circle, size: 18, color: okColor(context)),
                  if (g.status == 'done') const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      g.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        decoration: g.status == 'dropped' ? TextDecoration.lineThrough : null,
                        color: closed ? mutedColor(context) : null,
                      ),
                    ),
                  ),
                  if (g.area.isNotEmpty && !compact)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(g.area, style: TextStyle(fontSize: 11, color: mutedColor(context))),
                    ),
                  if (compact)
                    Text(horizonNames[g.horizon] ?? '', style: TextStyle(fontSize: 11, color: mutedColor(context))),
                ],
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: p,
                color: behind ? warnColor(context) : null,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  '${(p * 100).round()}%',
                  pl.progressText(g),
                  if (g.dueOn.isNotEmpty) '截止 ${g.dueOn}',
                  if (behind) '落后于时间进度',
                  if (g.status != 'active') goalStatuses[g.status] ?? '',
                ].join(' · '),
                style: TextStyle(fontSize: 12, color: behind ? warnColor(context) : mutedColor(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void openGoal(BuildContext context, String id) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => GoalDetailPage(goalId: id)));

/// 目标详情：为什么、进度、子目标、计划项、关联习惯。
class GoalDetailPage extends StatelessWidget {
  const GoalDetailPage({super.key, required this.goalId});

  final String goalId;

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final pl = app.planner;
    final g = pl.goal(goalId);
    if (g == null) return Scaffold(appBar: AppBar(), body: const EmptyHint('这个目标已删除'));
    final kids = pl.childGoals(g.id);
    final tasks = pl.tasksOfGoal(g.id);
    final habits = pl.habits().where((h) => h.goal == g.id).toList();
    final path = pl.goalPath(g.parent);
    final p = pl.goalProgress(g);
    final child = childHorizon(g.horizon);
    return Scaffold(
      appBar: AppBar(
        title: Text(horizonNames[g.horizon] ?? '目标'),
        actions: [
          IconButton(tooltip: '编辑', icon: const Icon(Icons.edit_outlined), onPressed: () => editGoal(context, g)),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'delete') {
                final ok = await confirm(context, '删除目标', '删除“${g.title}”？子目标会挂到上一级，计划项保留。', danger: true);
                if (!ok || !context.mounted) return;
                pl.deleteGoal(g.id);
                Navigator.of(context).pop();
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('删除'))],
          ),
        ],
      ),
      body: PageBody(
        maxWidth: 820,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (path.isNotEmpty) Text(path, style: TextStyle(fontSize: 12, color: mutedColor(context))),
            Text(g.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: p, minHeight: 8, borderRadius: BorderRadius.circular(4)),
            const SizedBox(height: 6),
            Text(
              [
                '${(p * 100).round()}%',
                pl.progressText(g),
                if (g.startOn.isNotEmpty) '${g.startOn} 起',
                if (g.dueOn.isNotEmpty) '截止 ${g.dueOn}',
                goalStatuses[g.status] ?? g.status,
                if (g.area.isNotEmpty) g.area,
              ].join(' · '),
              style: TextStyle(color: mutedColor(context)),
            ),
            if (g.hasTarget && g.active) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add),
                    label: Text('+1${g.measure}'),
                    onPressed: () => pl.saveGoal(g..current = g.current + 1),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.edit),
                    label: const Text('更新数值'),
                    onPressed: () async {
                      final v = await promptText(context, '当前完成多少${g.measure}', initial: fmtNum(g.current));
                      final x = double.tryParse(v ?? '');
                      if (x != null) pl.saveGoal(g..current = x);
                    },
                  ),
                ],
              ),
            ],
            if (!g.hasTarget && kids.isEmpty && tasks.isEmpty && g.active)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    const Text('手填进度'),
                    Expanded(
                      child: Slider(
                        value: g.progress.clamp(0, 1),
                        divisions: 10,
                        label: '${(g.progress * 100).round()}%',
                        onChanged: (v) => pl.saveGoal(g..progress = v),
                      ),
                    ),
                  ],
                ),
              ),
            if (g.why.trim().isNotEmpty) ...[const SectionTitle('为什么要做'), SelectableText(g.why)],
            SectionTitle(
              '子目标（${kids.length}）',
              trailing: Wrap(
                children: [
                  if (child != null)
                    TextButton.icon(
                      icon: const Icon(Icons.auto_awesome, size: 18),
                      label: const Text('AI 拆解'),
                      onPressed: () => _aiBreakdown(context, g),
                    ),
                  if (child != null)
                    TextButton.icon(
                      icon: const Icon(Icons.add, size: 18),
                      label: Text('加${horizonNames[child]}目标'),
                      onPressed: () => editGoal(context, Goal(horizon: child, parent: g.id, area: g.area)),
                    ),
                ],
              ),
            ),
            for (final c in kids) GoalTile(c, compact: true),
            SectionTitle(
              '计划项（${tasks.where((t) => t.done).length}/${tasks.length}）',
              trailing: TextButton.icon(
                icon: const Icon(Icons.add, size: 18),
                label: const Text('加到本周计划'),
                onPressed: () => editTask(context, PlanTask(goal: g.id)),
              ),
            ),
            for (final t in tasks.take(30)) TaskTile(t, showWhen: true),
            if (habits.isNotEmpty) ...[
              const SectionTitle('相关习惯'),
              for (final h in habits)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.repeat),
                  title: Text(h.name),
                  subtitle: Text('每周 ${h.weekTarget} 天'),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// 让大模型把目标拆成下一级子目标和本周可做的计划项，勾选后加入。
  Future<void> _aiBreakdown(BuildContext context, Goal g) async {
    final app = appOf(context, listen: false);
    final pl = app.planner;
    final child = childHorizon(g.horizon)!;
    final existing = pl.childGoals(g.id).map((c) => c.title).join('；');
    final r = await guarded(context, () async {
      return app.llm.chatJson([
        const ChatMsg.system(
          '你是一个务实的规划助手。用户给你一个目标，请拆成下一级的子目标和这周就能开始做的具体计划项。'
          '子目标要可衡量、有截止日期；计划项要具体、一次能做完（半天以内）。不要空话。'
          '只输出 JSON：{"subgoals":[{"title":"…","due":"YYYY-MM-DD","target":数字或0,"measure":"单位或空"}],"tasks":[{"title":"…"}]}，'
          '子目标 3–5 个，计划项 3–6 个，用中文。',
        ),
        ChatMsg.user(
          '今天是 ${fmtDate(DateTime.now())}。\n目标（${horizonNames[g.horizon]}）：${g.title}\n'
          '${g.dueOn.isEmpty ? '' : '截止：${g.dueOn}\n'}'
          '${g.why.isEmpty ? '' : '为什么：${g.why}\n'}'
          '${pl.goalPath(g.parent).isEmpty ? '' : '上级目标：${pl.goalPath(g.parent)}\n'}'
          '${existing.isEmpty ? '' : '已有子目标：$existing\n'}'
          '请拆成${horizonNames[child]}子目标。',
        ),
      ]);
    });
    if (r == null || !context.mounted) return;
    final m = asMap(r);
    final subs = [for (final x in asList(m['subgoals'])) asMap(x)].where((x) => asStr(x['title']).isNotEmpty).toList();
    final tasks = [for (final x in asList(m['tasks'])) asMap(x)].where((x) => asStr(x['title']).isNotEmpty).toList();
    final pickS = List<bool>.filled(subs.length, true);
    final pickT = List<bool>.filled(tasks.length, true);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('AI 拆解建议'),
          content: SizedBox(
            width: 520,
            child: ListView(
              shrinkWrap: true,
              children: [
                if (subs.isNotEmpty) Text('${horizonNames[child]}子目标', style: Theme.of(c).textTheme.titleSmall),
                for (var i = 0; i < subs.length; i++)
                  CheckboxListTile(
                    dense: true,
                    value: pickS[i],
                    onChanged: (v) => setS(() => pickS[i] = v ?? false),
                    title: Text(asStr(subs[i]['title'])),
                    subtitle: Text(
                      [
                        if (asStr(subs[i]['due']).isNotEmpty) '截止 ${asStr(subs[i]['due'])}',
                        if (asDouble(subs[i]['target']) > 0)
                          '目标 ${fmtNum(asDouble(subs[i]['target']))}${asStr(subs[i]['measure'])}',
                      ].join(' · '),
                    ),
                  ),
                if (tasks.isNotEmpty) Text('本周计划项', style: Theme.of(c).textTheme.titleSmall),
                for (var i = 0; i < tasks.length; i++)
                  CheckboxListTile(
                    dense: true,
                    value: pickT[i],
                    onChanged: (v) => setS(() => pickT[i] = v ?? false),
                    title: Text(asStr(tasks[i]['title'])),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('加入选中的')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    var ns = 0, nt = 0;
    for (var i = 0; i < subs.length; i++) {
      if (!pickS[i]) continue;
      final due = asStr(subs[i]['due']);
      pl.saveGoal(
        Goal(
          title: asStr(subs[i]['title']),
          horizon: child,
          parent: g.id,
          area: g.area,
          dueOn: parseDay(due) == null ? '' : due,
          target: asDouble(subs[i]['target']),
          measure: asStr(subs[i]['measure']),
          startOn: fmtDate(DateTime.now()),
        ),
      );
      ns++;
    }
    for (var i = 0; i < tasks.length; i++) {
      if (!pickT[i]) continue;
      pl.addTask(PlanTask(title: asStr(tasks[i]['title']), goal: g.id));
      nt++;
    }
    toast(context, '已加入 $ns 个子目标、$nt 项本周计划');
  }
}

Future<void> editGoal(BuildContext context, Goal g) =>
    showPanel<void>(context, title: g.id.isEmpty ? '新目标' : '编辑目标', builder: (c) => _GoalForm(g));

class _GoalForm extends StatefulWidget {
  const _GoalForm(this.g);

  final Goal g;

  @override
  State<_GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends State<_GoalForm> {
  late final title = TextEditingController(text: widget.g.title);
  late final why = TextEditingController(text: widget.g.why);
  late final measure = TextEditingController(text: widget.g.measure);
  late final target = TextEditingController(text: widget.g.target > 0 ? fmtNum(widget.g.target) : '');
  late final current = TextEditingController(text: widget.g.current > 0 ? fmtNum(widget.g.current) : '');
  late final area = TextEditingController(text: widget.g.area);
  late String horizon = widget.g.horizon;
  late String parent = widget.g.parent;
  late String start = widget.g.startOn.isEmpty && widget.g.id.isEmpty ? fmtDate(DateTime.now()) : widget.g.startOn;
  late String due = widget.g.dueOn;
  late String status = widget.g.status;

  @override
  void dispose() {
    for (final c in [title, why, measure, target, current, area]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (title.text.trim().isEmpty) {
      toast(context, '目标写一句话');
      return;
    }
    final pl = appOf(context, listen: false).planner;
    final g = widget.g
      ..title = title.text
      ..why = why.text
      ..measure = measure.text
      ..target = double.tryParse(target.text.trim()) ?? 0
      ..current = double.tryParse(current.text.trim()) ?? 0
      ..area = area.text.trim()
      ..horizon = horizon
      ..parent = parent == widget.g.id ? '' : parent
      ..startOn = start
      ..dueOn = due
      ..status = status;
    pl.saveGoal(g);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final pl = appOf(context, listen: false).planner;
    final hi = goalHorizons.indexOf(horizon);
    // 上级只能是更长跨度的目标
    final parents = pl
        .goals(includeClosed: false)
        .where((x) => x.id != widget.g.id && goalHorizons.indexOf(x.horizon) < hi)
        .toList();
    final areas = {
      ...defaultGoalAreas,
      for (final x in pl.goals())
        if (x.area.isNotEmpty) x.area,
    }.toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      shrinkWrap: true,
      children: [
        TextField(
          controller: title,
          autofocus: widget.g.id.isEmpty,
          decoration: const InputDecoration(labelText: '目标'),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [for (final h in goalHorizons) ButtonSegment(value: h, label: Text(horizonNames[h]!))],
            selected: {horizon},
            onSelectionChanged: (s) => setState(() => horizon = s.first),
          ),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: parents.any((x) => x.id == parent) ? parent : '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: '上级目标'),
          items: [
            const DropdownMenuItem(value: '', child: Text('（无）')),
            for (final x in parents)
              DropdownMenuItem(
                value: x.id,
                child: Text('${horizonNames[x.horizon]} · ${x.title}', overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => parent = v ?? ''),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final a in areas)
              ChoiceChip(
                label: Text(a),
                selected: area.text == a,
                onSelected: (v) => setState(() => area.text = v ? a : ''),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.play_arrow_outlined, size: 18),
              label: Text(start.isEmpty ? '开始日期' : '$start 开始'),
              onPressed: () async {
                final d = await pickDay(context, start);
                if (d != null) setState(() => start = d);
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.flag_outlined, size: 18),
              label: Text(due.isEmpty ? '截止日期' : '截止 $due'),
              onPressed: () async {
                final d = await pickDay(context, due, last: DateTime(2080));
                if (d != null) setState(() => due = d);
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: target,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '目标数值（可空）', hintText: '例如 3'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: measure,
                decoration: const InputDecoration(labelText: '单位', hintText: '篇、小时、万字'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: current,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '已完成'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: why,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(labelText: '为什么要做（动力和衡量标准）'),
        ),
        if (widget.g.id.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            children: [
              for (final e in goalStatuses.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: status == e.key,
                  onSelected: (_) => setState(() => status = e.key),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(onPressed: _save, child: const Text('保存')),
        ),
      ],
    );
  }
}
