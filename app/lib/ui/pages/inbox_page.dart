import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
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
              '没有待处理的条目。\nLitDesk、ResearchNote 等软件发来的信号观察和决定草稿会出现在这里；'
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(isSignal ? Icons.sensors : Icons.gavel, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${isSignal ? '信号观察' : '决定草稿'}　来自 ${appName(it.source)}　${fmtShort(fromMs(it.created))}',
                    style: TextStyle(fontSize: 12, color: mutedColor(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (it.title.isNotEmpty) Text(it.title, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (it.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: SelectableText(it.text)),
            if (isSignal)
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
                  onPressed: () => isSignal ? _acceptSignal(context) : _acceptDecision(context),
                  child: Text(isSignal ? '记为观察' : '记为决定'),
                ),
              ],
            ),
          ],
        ),
      ),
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
