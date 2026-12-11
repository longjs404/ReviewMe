import 'package:material_ui/material_ui.dart';

import '../../core/periods.dart';
import '../../core/stats.dart';
import '../../core/templates.dart';
import '../../core/valuefmt.dart';
import '../common.dart';
import '../theme.dart';
import '../widgets/charts.dart';

/// 趋势：专注时长（当日与 7 日均值）、睡眠/运动/情绪的 7 日均值、每周时间分配和副业占比。
class TrendsPage extends StatefulWidget {
  const TrendsPage({super.key});

  @override
  State<TrendsPage> createState() => _TrendsPageState();
}

class _TrendsPageState extends State<TrendsPage> {
  int days = 90;

  static const _allocColors = [
    Color(0xFF2E6A86),
    Color(0xFF6A9F58),
    Color(0xFFD08C3A),
    Color(0xFFB0473F),
    Color(0xFF9AA5A8),
  ];

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final repo = app.repo;
    final today = dateOnly(DateTime.now());
    final start = addDays(today, -(days - 1));
    final rows = dailySeries(repo, start, today);
    final labels = [for (final r in rows) '${r.date.month}/${r.date.day}'];
    final focus = [for (final r in rows) r.focus];
    final weeks = weeklyAllocSeries(repo, start, today);
    final limit = repo.prefs.sideShareLimit;
    final over = weeks.where((w) => w.share != null && w.share! > limit).toList();
    final cats = allocCategories;
    final scheme = Theme.of(context).colorScheme;

    Widget card(String title, Widget child, {String? note}) => Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            if (note != null) Text(note, style: TextStyle(fontSize: 12, color: mutedColor(context))),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );

    final focusVals = focus.whereType<double>().toList();
    return PageBody(
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            children: [
              const Expanded(child: Text('时间范围')),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 30, label: Text('30 天')),
                  ButtonSegment(value: 90, label: Text('90 天')),
                  ButtonSegment(value: 180, label: Text('半年')),
                  ButtonSegment(value: 365, label: Text('一年')),
                ],
                selected: {days},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => days = s.first),
              ),
            ],
          ),
          const SizedBox(height: 8),
          card(
            '专注时长（小时）',
            SimpleChart(
              xLabels: labels,
              series: [
                ChartSeries('当日', scheme.primary.withValues(alpha: 0.45), focus, bar: true),
                ChartSeries('7 日均值', scheme.primary, rollingMean(focus)),
              ],
            ),
            note: focusVals.isEmpty
                ? '这段时间还没有专注时长记录'
                : '合计 ${fmt1(focusVals.reduce((a, b) => a + b), 0)} 小时，记录 ${focusVals.length} 天，平均每天 ${fmt1(mean(focusVals))} 小时',
          ),
          card(
            '睡眠、运动、情绪（7 日均值，1–10 分）',
            SimpleChart(
              xLabels: labels,
              yMax: 10,
              series: [
                ChartSeries('睡眠', const Color(0xFF2E6A86), rollingMean([for (final r in rows) r.sleep])),
                ChartSeries('运动', const Color(0xFF6A9F58), rollingMean([for (final r in rows) r.exercise])),
                ChartSeries('情绪', const Color(0xFFD08C3A), rollingMean([for (final r in rows) r.mood])),
              ],
            ),
          ),
          card(
            '每周时间分配（小时）与副业占比',
            SimpleChart(
              xLabels: [for (final w in weeks) w.label],
              rightMax: 0.5,
              hLine: limit,
              series: [
                for (var i = 0; i < cats.length; i++)
                  ChartSeries(cats[i], _allocColors[i % _allocColors.length], [
                    for (final w in weeks) w.has ? w.values[cats[i]] : null,
                  ], bar: true),
                ChartSeries('副业占比（右轴）', warnColor(context), [for (final w in weeks) w.share], rightAxis: true),
              ],
            ),
            note: over.isEmpty
                ? '虚线是副业占比上限 ${pct(limit)}'
                : '虚线是副业占比上限 ${pct(limit)}；超过上限的周：${over.map((w) => periodShortLabel('week', w.key)).join('、')}',
          ),
        ],
      ),
    );
  }
}
