import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/periods.dart';
import '../../core/plan.dart';
import '../../core/util.dart';
import '../../core/valuefmt.dart';
import '../../services/linkhub.dart';
import '../common.dart';
import '../theme.dart';
import 'goals_page.dart';

/// 回看：往年今日（同一天、同一周、同一个月写了什么），以及完成的目标、里程碑、回看过的决定组成的时间线。
class LookbackPage extends StatefulWidget {
  const LookbackPage({super.key});

  @override
  State<LookbackPage> createState() => _LookbackPageState();
}

class _LookbackPageState extends State<LookbackPage> {
  int? year;

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final repo = app.repo;
    final pl = app.planner;
    final now = DateTime.now();
    final anchors = repo.prefs.anchors;

    // 往年今日
    final memories = <(int, String, Entry)>[];
    for (var back = 1; back <= 10; back++) {
      final d = DateTime(now.year - back, now.month, now.day);
      for (final c in const ['day', 'week', 'month']) {
        final e = repo.entry(c, keyFor(c, d, anchors));
        if (e != null) memories.add((back, c, e));
      }
    }
    // 上个月和上一周同期（短期回看）
    final recent = <(String, Entry)>[];
    for (final (label, c, d) in [
      ('上周今天', 'day', addDays(now, -7)),
      ('上个月今天', 'day', DateTime(now.year, now.month - 1, now.day)),
      ('上周', 'week', addDays(now, -7)),
      ('上个月', 'month', DateTime(now.year, now.month - 1, 1)),
    ]) {
      final e = repo.entry(c, keyFor(c, d, anchors));
      if (e != null) recent.add((label, e));
    }

    // 时间线
    final events = <_Event>[];
    for (final g in pl.goals()) {
      if (g.status == 'done' && g.doneOn.isNotEmpty) {
        events.add(
          _Event(g.doneOn, Icons.flag, '完成${horizonNames[g.horizon]}目标', g.title, () => openGoal(context, g.id)),
        );
      }
    }
    for (final m in repo.milestones()) {
      if (m.completedOn.isNotEmpty) {
        events.add(_Event(m.completedOn, Icons.emoji_events_outlined, '里程碑', m.title, null));
      }
    }
    for (final d in repo.decisions()) {
      if (d.reviewedOn.isNotEmpty) {
        events.add(
          _Event(d.reviewedOn, Icons.gavel, '回看决定 · ${d.resultText}', d.title, () => app.openLink(LinkDecision(d.id))),
        );
      }
    }
    for (final c in const ['year', '3y', '5y', '10y']) {
      for (final e in repo.listEntries(cycle: c)) {
        final day = e.updated > 0 ? fmtDate(fromMs(e.updated)) : e.end;
        events.add(
          _Event(
            day,
            Icons.edit_note,
            '${cycleNames[c]}复盘',
            periodLabel(c, e.pkey),
            () => app.openLink(LinkReview(c, parseDay(e.start) ?? now, key: e.pkey)),
          ),
        );
      }
    }
    events.sort((a, b) => b.day.compareTo(a.day));
    final years = {for (final e in events) int.tryParse(e.day.substring(0, 4)) ?? now.year}.toList()
      ..sort((a, b) => b - a);
    final shown = year == null ? events : events.where((e) => e.day.startsWith('$year')).toList();

    Widget entryCard(String label, Entry e) {
      final t = repo.template(e.templateId);
      final out = outputText(t, e.answers);
      return Card(
        margin: const EdgeInsets.symmetric(vertical: 3),
        child: ListTile(
          title: Text('$label · ${periodShortLabel(e.cycle, e.pkey)}'),
          subtitle: Text(out.isEmpty ? '（没有写产出）' : out, maxLines: 4, overflow: TextOverflow.ellipsis),
          onTap: () => app.openLink(LinkReview(e.cycle, parseDay(e.start) ?? now, key: e.pkey)),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('回看')),
      body: PageBody(
        maxWidth: 860,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
          children: [
            SectionTitle('往年今日（${memories.length}）'),
            if (memories.isEmpty) const EmptyHint('往年的今天还没有复盘记录。坚持写下去，明年的今天就能看到', icon: Icons.history),
            for (final (back, c, e) in memories) entryCard('$back 年前的${cycleNames[c]}', e),
            if (recent.isNotEmpty) ...[
              const SectionTitle('最近同期'),
              for (final (label, e) in recent) entryCard(label, e),
            ],
            SectionTitle(
              '时间线',
              trailing: years.length < 2
                  ? null
                  : DropdownButton<int?>(
                      value: year,
                      underline: const SizedBox.shrink(),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('全部年份')),
                        for (final y in years) DropdownMenuItem(value: y, child: Text('$y 年')),
                      ],
                      onChanged: (v) => setState(() => year = v),
                    ),
            ),
            if (shown.isEmpty) const EmptyHint('完成的目标、里程碑、回看过的决定和年度复盘会排在这里', icon: Icons.timeline),
            for (final ev in shown)
              ListTile(
                dense: true,
                leading: Icon(ev.icon, color: Theme.of(context).colorScheme.primary),
                title: Text(ev.title),
                subtitle: Text('${ev.day} · ${ev.kind}', style: TextStyle(color: mutedColor(context))),
                onTap: ev.onTap,
              ),
          ],
        ),
      ),
    );
  }
}

class _Event {
  _Event(this.day, this.icon, this.kind, this.title, this.onTap);

  final String day;
  final IconData icon;
  final String kind;
  final String title;
  final VoidCallback? onTap;
}
