import 'package:material_ui/material_ui.dart';

import '../../core/periods.dart';
import '../../core/stats.dart';
import '../../core/util.dart';
import '../../services/linkhub.dart';
import '../common.dart';
import '../theme.dart';

/// 日历：哪天填了、哪天没填。颜色越深当天专注时间越长；小圆点是草稿。点一天打开或补填。
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);

  void _shift(int d) => setState(() => month = DateTime(month.year, month.month + d));

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final repo = app.repo;
    final today = dateOnly(DateTime.now());
    final (cur, longest) = streaks(repo, today);
    final (d1, d2) = completion(repo, 'day', today, 30);
    final (w1, w2) = completion(repo, 'week', today, 12);
    final (m1, m2) = completion(repo, 'month', today, today.month);
    final first = month;
    final last = DateTime(month.year, month.month + 1, 0);
    final gridStart = addDays(first, 1 - first.weekday);
    final gridEnd = addDays(last, 7 - last.weekday);
    final rows = dailySeries(repo, gridStart, gridEnd);
    final weekStatus = repo.periodStatus('week', fmtDate(gridStart), fmtDate(gridEnd));
    final scheme = Theme.of(context).colorScheme;

    Widget stat(String label, String value) => Expanded(
      child: Column(
        children: [
          Text(value, style: Theme.of(context).textTheme.titleLarge),
          Text(
            label,
            style: TextStyle(fontSize: 12, color: mutedColor(context)),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );

    String rate(int a, int b) => b == 0 ? '—' : '$a/$b';

    final weeks = <List<DayRow>>[];
    for (var i = 0; i < rows.length; i += 7) {
      weeks.add(rows.sublist(i, i + 7));
    }

    return PageBody(
      maxWidth: 760,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  stat('当前连续', '$cur 天'),
                  stat('最长连续', '$longest 天'),
                  stat('近 30 天日复盘', rate(d1, d2)),
                  stat('近 12 周周复盘', rate(w1, w2)),
                  stat('今年月复盘', rate(m1, m2)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
              Expanded(
                child: Text(
                  '${month.year}年${month.month}月',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right)),
              TextButton(
                onPressed: () => setState(() => month = DateTime(today.year, today.month)),
                child: const Text('本月'),
              ),
            ],
          ),
          Row(
            children: [
              for (final w in const ['一', '二', '三', '四', '五', '六', '日'])
                Expanded(
                  child: Center(
                    child: Text(w, style: TextStyle(color: mutedColor(context), fontSize: 12)),
                  ),
                ),
              const SizedBox(width: 36),
            ],
          ),
          const SizedBox(height: 4),
          for (final wk in weeks)
            Row(
              children: [
                for (final r in wk)
                  Expanded(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Tooltip(
                          message: r.status == 'submitted'
                              ? '已提交${r.focus == null ? '' : '，专注 ${fmt1(r.focus)} 小时'}'
                              : (r.status == 'draft' ? '草稿' : '未填写'),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => app.openLink(LinkReview('day', r.date)),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                color: r.status == 'submitted' ? heatColor(context, r.focus) : null,
                                border: Border.all(
                                  color: r.date == today ? scheme.primary : scheme.outlineVariant,
                                  width: r.date == today ? 2 : 1,
                                ),
                              ),
                              child: Stack(
                                children: [
                                  Center(
                                    child: Text(
                                      '${r.date.day}',
                                      style: TextStyle(
                                        color: r.date.month != month.month
                                            ? scheme.outline
                                            : (r.status == 'submitted' && (r.focus ?? 0) > 4 ? scheme.onPrimary : null),
                                        fontWeight: r.date == today ? FontWeight.bold : null,
                                      ),
                                    ),
                                  ),
                                  if (r.status == 'draft')
                                    Positioned(
                                      right: 5,
                                      top: 5,
                                      child: Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(color: scheme.tertiary, shape: BoxShape.circle),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                SizedBox(
                  width: 36,
                  child: () {
                    final wk0 = keyFor('week', wk.first.date);
                    final st = weekStatus[wk0];
                    return IconButton(
                      tooltip:
                          '${periodShortLabel('week', wk0)}周复盘：${st == 'submitted' ? '已提交' : (st == 'draft' ? '草稿' : '未填写')}',
                      onPressed: () => app.openLink(LinkReview('week', wk.first.date)),
                      icon: Icon(
                        st == 'submitted'
                            ? Icons.check_circle
                            : (st == 'draft' ? Icons.edit_note : Icons.radio_button_unchecked),
                        size: 18,
                        color: st == 'submitted' ? okColor(context) : mutedColor(context),
                      ),
                    );
                  }(),
                ),
              ],
            ),
          const SizedBox(height: 12),
          Text(
            '格子颜色越深，当天专注时间越长；右上角小圆点表示草稿；最右一列是周复盘。点一天打开或补填。',
            style: TextStyle(fontSize: 12, color: mutedColor(context)),
          ),
        ],
      ),
    );
  }
}
