import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/plan.dart';
import '../../core/summary.dart';
import '../../core/util.dart';
import '../common.dart';
import '../theme.dart';
import 'decisions_page.dart';
import 'signals_page.dart';

/// 收件箱：别的软件经 LinkHub 发来的信号观察和决定草稿，确认后记入；记入某期复盘的内容直接显示在那一期的汇总栏里。
class InboxPage extends StatelessWidget {
  const InboxPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final items = app.repo.inbox();
    return Scaffold(
      appBar: AppBar(title: const Text('收件箱')),
      body: items.isEmpty
          ? const EmptyHint(
              '没有待处理的条目。\nLitDesk、ResearchNote、HydroSpeak 等软件发来的待办、信号观察和决定草稿会出现在这里；'
              '记入某天复盘的内容直接显示在那一天的汇总栏里。',
            )
          : PageBody(
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: items.length,
                itemBuilder: (c, i) => _InboxCard(items[i]),
              ),
            ),
    );
  }
}

class _InboxCard extends StatelessWidget {
  const _InboxCard(this.it);

  final InboxItem it;

  @override
  Widget build(BuildContext context) {
    final app = appOf(context, listen: false);
    final isSignal = it.kind == 'signal';
    final isTask = it.kind == 'task';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(isTask ? Icons.checklist : (isSignal ? Icons.sensors : Icons.gavel), size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${isTask ? '待办' : (isSignal ? '信号观察' : '决定草稿')}　来自 ${appName(it.source)}　${fmtShort(fromMs(it.created))}',
                    style: TextStyle(fontSize: 12, color: mutedColor(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (it.title.isNotEmpty) Text(it.title, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (it.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: SelectableText(it.text)),
            if (isTask)
              Text(
                [
                  if (asStr(it.extra['due']).isNotEmpty) '截止：${it.extra['due']}',
                  if (asStr(it.extra['goal']).isNotEmpty) '目标：${it.extra['goal']}',
                  {'day': '今天', 'month': '月计划'}[asStr(it.extra['period'])] ?? '周计划',
                ].join('　'),
                style: TextStyle(fontSize: 12, color: mutedColor(context)),
              )
            else if (isSignal)
              Text(
                [
                  if (asStr(it.extra['signal']).isNotEmpty) '信号：${it.extra['signal']}',
                  if (asStr(it.extra['direction']).isNotEmpty) '方向：${it.extra['direction']}',
                  if (it.extra['strength'] != null) '强度：${it.extra['strength']}',
                ].join('　'),
                style: TextStyle(fontSize: 12, color: mutedColor(context)),
              )
            else
              Text(
                [
                  if (it.extra['confidence'] != null) '把握度：${(asDouble(it.extra['confidence']) * 100).round()}%',
                  if (asStr(it.extra['review_date']).isNotEmpty) '回看：${it.extra['review_date']}',
                ].join('　'),
                style: TextStyle(fontSize: 12, color: mutedColor(context)),
              ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (it.link.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => openExternal(context, it.link),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('打开来源'),
                  ),
                const Spacer(),
                TextButton(onPressed: () => app.repo.setInboxStatus(it.id, 'dismissed'), child: const Text('忽略')),
                const SizedBox(width: 6),
                FilledButton(
                  onPressed: () =>
                      isTask ? _acceptTask(context) : (isSignal ? _acceptSignal(context) : _acceptDecision(context)),
                  child: Text(isTask ? '加入计划' : (isSignal ? '记为观察' : '记为决定')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _acceptTask(BuildContext context) {
    final app = appOf(context, listen: false);
    final pl = app.planner;
    final period = asStr(it.extra['period'], 'week');
    final due = parseDay(asStr(it.extra['due'])) == null ? '' : asStr(it.extra['due']);
    final goalName = asStr(it.extra['goal']).trim();
    final goal = goalName.isEmpty
        ? null
        : pl.goals(includeClosed: false).where((g) => g.title == goalName || g.title.contains(goalName)).firstOrNull;
    final now = DateTime.now();
    final anchor = parseDay(due) ?? now;
    final when = anchor.isBefore(now) ? now : anchor;
    final t = PlanTask(
      title: it.title.isEmpty ? firstLine(it.text, max: 60) : it.title,
      notes: it.text,
      goal: goal?.id ?? '',
      period: period == 'month' ? 'month' : 'week',
      day: period == 'day' ? fmtDate(now) : '',
      dueOn: due,
      source: appName(it.source),
      link: it.link,
    );
    t.pkey = t.period == 'month' ? pl.monthKey(when) : pl.weekKey(when);
    pl.addTask(t);
    app.repo.setInboxStatus(it.id, 'accepted');
    toast(
      context,
      '已加入${t.period == 'month' ? '月' : '周'}计划${goal == null && goalName.isNotEmpty ? '（没找到目标“$goalName”，可以在计划里再挂上）' : ''}',
    );
  }

  void _acceptSignal(BuildContext context) {
    final app = appOf(context, listen: false);
    final sid = app.repo.signalIdByName(asStr(it.extra['signal'])) ?? '';
    final dir = asStr(it.extra['direction']);
    final text = [if (it.title.isNotEmpty) it.title, if (it.text.isNotEmpty) it.text].join('\n');
    editObservation(
      context,
      Observation(
        signalId: sid,
        observedOn: fmtDate(fromMs(it.created > 0 ? it.created : DateTime.now().millisecondsSinceEpoch)),
        observation: text,
        direction: signalDirections.contains(dir) ? dir : '中性',
        strength: asInt(it.extra['strength'], 2).clamp(1, 3),
        source: it.source,
      ),
      onSaved: () => app.repo.setInboxStatus(it.id, 'accepted'),
    );
  }

  void _acceptDecision(BuildContext context) {
    final app = appOf(context, listen: false);
    final c = it.extra['confidence'];
    editDecision(
      context,
      Decision(
        madeOn: fmtDate(DateTime.now()),
        title: it.title,
        reasoning: it.text,
        confidence: c == null ? null : (asDouble(c) <= 1 ? (asDouble(c) * 100).round() : asInt(c)),
        reviewOn: asStr(it.extra['review_date']),
        tags: appName(it.source),
      ),
      onSaved: () => app.repo.setInboxStatus(it.id, 'accepted'),
    );
  }
}
