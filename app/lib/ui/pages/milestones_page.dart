import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/periods.dart';
import '../../core/stats.dart';
import '../../core/util.dart';
import '../common.dart';
import '../theme.dart';

/// 里程碑：三年时间表里的关键节点；顶部是海外正式工作月数计数器和长聘目标倒计时。
class MilestonesPage extends StatelessWidget {
  const MilestonesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final prefs = app.repo.prefs;
    final today = dateOnly(DateTime.now());
    final ms = app.repo.milestones();
    final open = ms.where((m) => m.open).toList();
    final closed = ms.where((m) => !m.open).toList();
    final ov = overseasCounter(prefs.overseasStart, prefs.overseasTargetMonths, today);
    final tenure = parseDay(prefs.tenureTarget);

    Widget counter(String title, String value, String sub, {double? progress}) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 12, color: mutedColor(context))),
              const SizedBox(height: 4),
              Text(value, style: Theme.of(context).textTheme.headlineSmall),
              Text(sub, style: TextStyle(fontSize: 12, color: mutedColor(context))),
              if (progress != null) ...[
                const SizedBox(height: 6),
                LinearProgressIndicator(value: progress.clamp(0, 1)),
              ],
            ],
          ),
        ),
      ),
    );

    String ovValue() {
      if (ov == null) return '未设置';
      if (ov.notStartedAt(today)) return '尚未开始';
      return '${ov.months.toStringAsFixed(1)} 个月';
    }

    String ovSub() {
      if (ov == null) return '在 设置 › 常规 里填入海外入职日期后开始计数';
      if (ov.notStartedAt(today)) return '${fmtDate(ov.start)} 入职，目标 ${ov.target} 个月';
      if (ov.doneAt(today)) return '已满 ${ov.target} 个月（${fmtDate(ov.reach)}）';
      return '目标 ${ov.target} 个月，预计 ${fmtDate(ov.reach)} 达到';
    }

    final tenureDays = tenure?.difference(today).inDays;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => editMilestone(context, Milestone()),
        icon: const Icon(Icons.add),
        label: const Text('添加'),
      ),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
          children: [
            Row(
              children: [
                counter(
                  '海外正式工作',
                  ovValue(),
                  ovSub(),
                  progress: ov == null || ov.notStartedAt(today) ? null : ov.months / ov.target,
                ),
                const SizedBox(width: 8),
                counter(
                  '长聘目标倒计时',
                  tenureDays == null ? '未设置' : (tenureDays >= 0 ? '$tenureDays 天' : '已过 ${-tenureDays} 天'),
                  tenure == null
                      ? '在 设置 › 常规 里填写'
                      : '目标日期 ${prefs.tenureTarget}（约 ${(tenureDays! / 365.25).toStringAsFixed(1)} 年）',
                ),
              ],
            ),
            SectionTitle('进行中和未开始（${open.length}）'),
            for (final m in open) _MilestoneTile(m, today: today),
            if (closed.isNotEmpty)
              ExpansionTile(
                title: Text('已完成和已放弃（${closed.length}）'),
                tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                children: [for (final m in closed) _MilestoneTile(m, today: today)],
              ),
          ],
        ),
      ),
    );
  }
}

class _MilestoneTile extends StatelessWidget {
  const _MilestoneTile(this.m, {required this.today});

  final Milestone m;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final due = parseDay(m.dueOn);
    final overdue = m.open && due != null && due.isBefore(today);
    final soon = m.open && due != null && !overdue && due.difference(today).inDays <= 30;
    final app = appOf(context, listen: false);
    return Card(
      child: ListTile(
        leading: Icon(switch (m.status) {
          '已完成' => Icons.check_circle,
          '已放弃' => Icons.cancel_outlined,
          '进行中' => Icons.timelapse,
          _ => Icons.flag_outlined,
        }, color: m.status == '已完成' ? okColor(context) : (overdue ? warnColor(context) : null)),
        title: Text(m.title, style: TextStyle(decoration: m.status == '已放弃' ? TextDecoration.lineThrough : null)),
        subtitle: Text(
          [
            if (m.category.isNotEmpty) m.category,
            if (m.dueOn.isNotEmpty) '截止 ${m.dueOn}${overdue ? '（已逾期）' : (soon ? '（${dueLabel(m.dueOn)}）' : '')}',
            if (m.completedOn.isNotEmpty) '完成于 ${m.completedOn}',
            if (m.notes.isNotEmpty) firstLine(m.notes, max: 40),
          ].join('　'),
          style: TextStyle(color: overdue ? warnColor(context) : null),
        ),
        trailing: m.open
            ? IconButton(
                tooltip: '标记完成',
                icon: const Icon(Icons.done),
                onPressed: () => app.repo.saveMilestone(
                  m
                    ..status = '已完成'
                    ..completedOn = fmtDate(DateTime.now()),
                ),
              )
            : null,
        onTap: () => editMilestone(context, m),
      ),
    );
  }
}

Future<void> editMilestone(BuildContext context, Milestone m) =>
    showPanel<void>(context, title: m.id.isEmpty ? '添加里程碑' : '里程碑', builder: (c) => _MilestoneForm(m));

class _MilestoneForm extends StatefulWidget {
  const _MilestoneForm(this.m);

  final Milestone m;

  @override
  State<_MilestoneForm> createState() => _MilestoneFormState();
}

class _MilestoneFormState extends State<_MilestoneForm> {
  late final title = TextEditingController(text: widget.m.title);
  late final category = TextEditingController(text: widget.m.category);
  late final notes = TextEditingController(text: widget.m.notes);
  late String due = widget.m.dueOn;
  late String status = widget.m.status;
  late String completed = widget.m.completedOn;

  @override
  void dispose() {
    title.dispose();
    category.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = appOf(context, listen: false);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      shrinkWrap: true,
      children: [
        TextField(
          controller: title,
          decoration: const InputDecoration(labelText: '标题'),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: category,
                decoration: const InputDecoration(labelText: '类别（科研、求职、阶段、决策…）'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: InputDecorator(
                decoration: const InputDecoration(labelText: '截止日期'),
                child: InkWell(
                  onTap: () async {
                    final r = await pickDay(context, due);
                    if (r != null) setState(() => due = r);
                  },
                  child: Text(due.isEmpty ? '点击选择' : due),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          children: [
            for (final s in milestoneStatuses)
              ChoiceChip(
                label: Text(s),
                selected: status == s,
                onSelected: (_) => setState(() {
                  status = s;
                  if (s == '已完成' && completed.isEmpty) completed = fmtDate(DateTime.now());
                  if (s != '已完成') completed = '';
                }),
              ),
          ],
        ),
        if (status == '已完成')
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: InputDecorator(
              decoration: const InputDecoration(labelText: '完成日期'),
              child: InkWell(
                onTap: () async {
                  final r = await pickDay(context, completed);
                  if (r != null) setState(() => completed = r);
                },
                child: Text(completed),
              ),
            ),
          ),
        const SizedBox(height: 10),
        TextField(
          controller: notes,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(labelText: '备注'),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (widget.m.id.isNotEmpty)
              TextButton(
                onPressed: () async {
                  if (await confirm(context, '删除里程碑', '删除“${widget.m.title}”？', danger: true, ok: '删除')) {
                    app.repo.deleteMilestone(widget.m.id);
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                child: const Text('删除'),
              ),
            const Spacer(),
            FilledButton(
              onPressed: () {
                if (title.text.trim().isEmpty) return;
                app.repo.saveMilestone(
                  widget.m
                    ..title = title.text.trim()
                    ..category = category.text.trim()
                    ..dueOn = due
                    ..status = status
                    ..completedOn = completed
                    ..notes = notes.text,
                );
                Navigator.pop(context);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ],
    );
  }
}
