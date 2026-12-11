import 'package:material_ui/material_ui.dart';

import '../../core/periods.dart';
import '../../core/model.dart';
import '../../core/plan.dart';
import '../../core/util.dart';
import '../common.dart';
import '../theme.dart';

/// 习惯：今天打卡、连续天数、本周完成、最近 16 周热力图。
class HabitsView extends StatelessWidget {
  const HabitsView({super.key});

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final pl = app.planner;
    final habits = pl.habits();
    final archived = pl.habits(includeArchived: true).where((h) => h.archived).toList();
    final today = DateTime.now();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'habit-add',
        onPressed: () => editHabit(context, Habit()),
        icon: const Icon(Icons.add),
        label: const Text('新习惯'),
      ),
      body: PageBody(
        maxWidth: 860,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
          children: [
            if (habits.isEmpty)
              const EmptyHint(
                '把想坚持的小事变成习惯：每天读一篇文献、运动 30 分钟、背 20 个单词……\n'
                '每周目标可以少于 7 天，留点余地更容易坚持。',
                icon: Icons.repeat,
              ),
            for (final h in habits) _HabitCard(h, pl.habitStats(h, today)),
            if (archived.isNotEmpty) ...[
              SectionTitle('已归档（${archived.length}）'),
              for (final h in archived)
                ListTile(
                  dense: true,
                  title: Text(h.name),
                  trailing: TextButton(onPressed: () => pl.saveHabit(h..archived = false), child: const Text('恢复')),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HabitCard extends StatelessWidget {
  const _HabitCard(this.h, this.st);

  final Habit h;
  final HabitStats st;

  @override
  Widget build(BuildContext context) {
    final pl = appOf(context, listen: false).planner;
    final today = dateOnly(DateTime.now());
    final todayKey = fmtDate(today);
    final doneToday = st.todayValue >= h.threshold;
    final weeks = isWide(context) ? 26 : 16;
    final start = addDays(today, -(today.weekday - 1) - (weeks - 1) * 7);
    final data = pl.checkins(h.id, fmtDate(start), todayKey);
    final goal = h.goal.isEmpty ? null : pl.goal(h.goal);
    final color = Theme.of(context).colorScheme.primary;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(h.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        [
                          '连续 ${st.streak} 天',
                          '本周 ${st.weekCount}/${h.weekTarget}',
                          '近 30 天 ${(st.rate30 * 100).round()}%',
                          '最长 ${st.best} 天',
                          if (goal != null) '🎯 ${goal.title}',
                        ].join(' · '),
                        style: TextStyle(fontSize: 12, color: mutedColor(context)),
                      ),
                    ],
                  ),
                ),
                if (h.isCount)
                  Text(
                    '${fmtNum(st.todayValue)}/${fmtNum(h.threshold)}${h.unit}',
                    style: TextStyle(color: doneToday ? okColor(context) : mutedColor(context)),
                  ),
                IconButton.filledTonal(
                  tooltip: doneToday ? '今天已完成（再点取消）' : '打卡',
                  isSelected: doneToday,
                  selectedIcon: const Icon(Icons.check),
                  icon: Icon(h.isCount ? Icons.add : Icons.check_box_outline_blank),
                  onPressed: () => pl.tapHabit(h, todayKey),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    switch (v) {
                      case 'edit':
                        await editHabit(context, h);
                      case 'yesterday':
                        pl.tapHabit(h, fmtDate(addDays(today, -1)));
                      case 'archive':
                        pl.saveHabit(h..archived = true);
                      case 'delete':
                        if (await confirm(context, '删除习惯', '删除“${h.name}”和它的打卡记录？', danger: true)) pl.deleteHabit(h.id);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('编辑')),
                    PopupMenuItem(value: 'yesterday', child: Text('补打昨天')),
                    PopupMenuItem(value: 'archive', child: Text('归档')),
                    PopupMenuItem(value: 'delete', child: Text('删除')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            // 热力图：每列一周（周一在上），点格子补打或取消
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var w = 0; w < weeks; w++)
                    Column(
                      children: [
                        for (var d = 0; d < 7; d++)
                          Builder(
                            builder: (_) {
                              final day = addDays(start, w * 7 + d);
                              final key = fmtDate(day);
                              final future = day.isAfter(today);
                              final v = data[key] ?? 0;
                              final ratio = (v / h.threshold).clamp(0.0, 1.0);
                              return GestureDetector(
                                onTap: future ? null : () => pl.tapHabit(h, key),
                                child: Tooltip(
                                  message: '$key${v > 0 ? ' · ${fmtNum(v)}${h.unit}' : ''}',
                                  child: Container(
                                    width: 13,
                                    height: 13,
                                    margin: const EdgeInsets.all(1.5),
                                    decoration: BoxDecoration(
                                      color: future
                                          ? Colors.transparent
                                          : v <= 0
                                          ? Theme.of(context).colorScheme.surfaceContainerHighest
                                          : color.withValues(alpha: 0.3 + 0.7 * ratio),
                                      borderRadius: BorderRadius.circular(3),
                                      border: key == todayKey ? Border.all(color: color, width: 1.5) : null,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一排小按钮：今天每个习惯打卡（规划页“今天”和日复盘用）。
class HabitChips extends StatelessWidget {
  const HabitChips({super.key, required this.habits, required this.day});

  final List<Habit> habits;
  final String day;

  @override
  Widget build(BuildContext context) {
    final pl = appOf(context, listen: false).planner;
    final values = pl.checkinsOn(day);
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final h in habits)
          FilterChip(
            label: Text(h.isCount ? '${h.name} ${fmtNum(values[h.id] ?? 0)}/${fmtNum(h.threshold)}${h.unit}' : h.name),
            selected: (values[h.id] ?? 0) >= h.threshold,
            onSelected: (_) => pl.tapHabit(h, day),
          ),
      ],
    );
  }
}

Future<void> editHabit(BuildContext context, Habit h) =>
    showPanel<void>(context, title: h.id.isEmpty ? '新习惯' : '编辑习惯', builder: (c) => _HabitForm(h));

class _HabitForm extends StatefulWidget {
  const _HabitForm(this.h);

  final Habit h;

  @override
  State<_HabitForm> createState() => _HabitFormState();
}

class _HabitFormState extends State<_HabitForm> {
  late final name = TextEditingController(text: widget.h.name);
  late final unit = TextEditingController(text: widget.h.unit);
  late final target = TextEditingController(text: fmtNum(widget.h.dailyTarget));
  late String kind = widget.h.kind;
  late int week = widget.h.weekTarget;
  late String goal = widget.h.goal;
  late String remind = widget.h.remind;

  @override
  void dispose() {
    name.dispose();
    unit.dispose();
    target.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pl = appOf(context, listen: false).planner;
    final goals = pl.goals(includeClosed: false);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      shrinkWrap: true,
      children: [
        TextField(
          controller: name,
          autofocus: widget.h.id.isEmpty,
          decoration: const InputDecoration(labelText: '习惯'),
        ),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'check', label: Text('打勾')),
            ButtonSegment(value: 'count', label: Text('计数')),
          ],
          selected: {kind},
          onSelectionChanged: (s) => setState(() => kind = s.first),
        ),
        if (kind == 'count') ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: target,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: '每天目标'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: unit,
                  decoration: const InputDecoration(labelText: '单位', hintText: '篇、个、分钟'),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            const Text('每周目标'),
            Expanded(
              child: Slider(
                value: week.toDouble(),
                min: 1,
                max: 7,
                divisions: 6,
                label: '$week 天',
                onChanged: (v) => setState(() => week = v.round()),
              ),
            ),
            Text('$week 天'),
          ],
        ),
        DropdownButtonFormField<String>(
          initialValue: goals.any((g) => g.id == goal) ? goal : '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: '服务于哪个目标'),
          items: [
            const DropdownMenuItem(value: '', child: Text('（无）')),
            for (final g in goals)
              DropdownMenuItem(
                value: g.id,
                child: Text(g.title, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => goal = v ?? ''),
        ),
        const SizedBox(height: 10),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('每天提醒'),
          subtitle: Text(remind.isEmpty ? '不提醒（还没打卡时才提醒）' : remind),
          trailing: remind.isEmpty
              ? const Icon(Icons.alarm_add)
              : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => remind = '')),
          onTap: () async {
            final parts = remind.split(':');
            final t = await showTimePicker(
              context: context,
              initialTime: TimeOfDay(
                hour: int.tryParse(parts.first) ?? 21,
                minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
              ),
            );
            if (t != null) setState(() => remind = '${two(t.hour)}:${two(t.minute)}');
          },
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty) {
                toast(context, '写一下习惯的名字');
                return;
              }
              pl.saveHabit(
                widget.h
                  ..name = name.text
                  ..kind = kind
                  ..unit = unit.text
                  ..dailyTarget = kind == 'count' ? (double.tryParse(target.text.trim()) ?? 1) : 1
                  ..weekTarget = week
                  ..goal = goal
                  ..remind = remind,
              );
              Navigator.of(context).pop();
            },
            child: const Text('保存'),
          ),
        ),
      ],
    );
  }
}
