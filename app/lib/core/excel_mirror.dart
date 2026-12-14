import 'dart:typed_data';

import 'model.dart';
import 'periods.dart';
import 'plan.dart';
import 'repo.dart';
import 'templates.dart';
import 'util.dart';
import 'valuefmt.dart';
import 'xlsx.dart';

/// 复盘记录.xlsx：与 1.0 版相同的表结构（每个周期一张表，一期一行，一题一列；另有决策日志、里程碑、信号观察、AI摘要）。
const _intro = [
  '复盘记录（由 ReviewMe 自动生成）',
  '',
  '这份 Excel 是数据的镜像：每次在 ReviewMe 里提交复盘，都会重新生成整个文件。',
  '在这里直接修改的内容不会写回 ReviewMe，下次生成时会被覆盖。',
  '',
  '工作表说明：',
  '日/周/月/年/三年/五年/十年复盘：每个期间一行，一道题一列。时间分配按类别拆成多列，便于计算。',
  '决策日志、里程碑、信号观察、AI摘要：对应 ReviewMe 中的同名页面。',
  '目标、计划、习惯打卡：对应 ReviewMe 规划页的目标、周/月计划和习惯。',
  '“_字段映射”是隐藏的辅助表，记录每列对应的题目。',
];

class _QCol {
  _QCol(
    this.header,
    this.q,
    this.sub, {
    this.width = 22,
    this.numeric = false,
    this.wrap = false,
    this.percent = false,
  });

  final String header;
  final Question q;
  final String sub;
  final double width;
  final bool numeric;
  final bool wrap;
  final bool percent;
}

List<_QCol> _questionColumns(Repo repo, String cycle, List<Entry> entries) {
  final active = repo.activeTemplate(cycle);
  final ordered = <Question>[];
  final seen = <String>{};
  final tplIds = <String>[
    active.id,
    ...{for (final e in entries) e.templateId}.where((id) => id != active.id),
  ];
  for (final id in tplIds) {
    final t = id == active.id ? active : repo.template(id);
    for (final q in t?.questions ?? const <Question>[]) {
      if (seen.add(q.id)) ordered.add(q);
    }
  }
  final cols = <_QCol>[];
  for (final q in ordered) {
    switch (q.type) {
      case 'alloc':
        final base = q.label.replaceAll('（小时）', '').replaceAll('(小时)', '');
        for (final c in q.categories.isEmpty ? allocCategories : q.categories) {
          cols.add(_QCol('$base-$c（小时）', q, c, width: 11, numeric: true));
        }
        cols.add(_QCol('$base-副业占比', q, '__share', width: 11, numeric: true, percent: true));
      case 'score' || 'hours' || 'number':
        cols.add(_QCol(q.label + (q.suffix.isEmpty ? '' : '（${q.suffix}）'), q, '', width: 11, numeric: true));
      case 'longtext' || 'carryover':
        cols.add(_QCol(q.label, q, '', width: 42, wrap: true));
      default:
        cols.add(_QCol(q.label, q, '', wrap: true));
    }
  }
  return cols;
}

Object? _cellValue(_QCol c, Entry e) {
  final v = e.answers[c.q.id];
  if (isEmptyValue(v)) return null;
  if (c.q.type == 'alloc') {
    if (v is! Map) return null;
    final m = asMap(v);
    if (c.sub == '__share') {
      final s = sideShare(m);
      return s == null ? null : (s * 10000).round() / 10000;
    }
    final x = m[c.sub];
    return x == null || asStr(x).isEmpty ? null : asDouble(x);
  }
  if (c.numeric) return v is num ? v.toDouble() : double.tryParse(asStr(v));
  return displayValue(c.q, v);
}

String _ts(int ms) => ms <= 0 ? '' : fmtDateTime(fromMs(ms));

Uint8List buildExcelMirror(Repo repo) {
  final sheets = <XlsxSheet>[
    XlsxSheet(
      '说明',
      const [XlsxColumn('', width: 100)],
      [
        for (final l in _intro) [l],
      ],
      plain: true,
    ),
  ];
  final mapping = <List<Object?>>[];
  const base = [
    XlsxColumn('期间', width: 26),
    XlsxColumn('期间键', width: 14),
    XlsxColumn('开始日期', width: 12),
    XlsxColumn('结束日期', width: 12),
    XlsxColumn('标签', width: 16),
    XlsxColumn('模板版本', width: 9),
    XlsxColumn('更新时间', width: 19),
  ];
  for (final cycle in cycles) {
    final entries = repo.listEntries(cycle: cycle, asc: true);
    final qcols = _questionColumns(repo, cycle, entries);
    final versions = <String, int>{};
    final rows = <List<Object?>>[];
    for (final e in entries) {
      final ver = versions.putIfAbsent(e.templateId, () => repo.template(e.templateId)?.version ?? 0);
      rows.add([
        periodLabel(cycle, e.pkey),
        e.pkey,
        e.start,
        e.end,
        e.tags.join('，'),
        ver == 0 ? '' : ver,
        _ts(e.updated),
        for (final c in qcols) _cellValue(c, e),
      ]);
    }
    final name = cycleNames[cycle]!;
    sheets.add(
      XlsxSheet(
        name,
        [...base, for (final c in qcols) XlsxColumn(c.header, width: c.width, wrap: c.wrap, percent: c.percent)],
        rows,
        freeze: 'C2',
      ),
    );
    for (var i = 0; i < qcols.length; i++) {
      mapping.add([name, base.length + i + 1, qcols[i].q.id, qcols[i].sub, qcols[i].q.type, qcols[i].header]);
    }
  }
  sheets.add(
    XlsxSheet(
      '决策日志',
      const [
        XlsxColumn('决定日期', width: 12),
        XlsxColumn('决定', width: 30, wrap: true),
        XlsxColumn('背景', width: 36, wrap: true),
        XlsxColumn('理由', width: 36, wrap: true),
        XlsxColumn('预期结果', width: 36, wrap: true),
        XlsxColumn('把握度（%）', width: 11),
        XlsxColumn('回看日期', width: 12),
        XlsxColumn('实际结果', width: 36, wrap: true),
        XlsxColumn('应验程度', width: 10),
        XlsxColumn('回看于', width: 12),
        XlsxColumn('标签', width: 16),
      ],
      [
        for (final d in repo.decisions().reversed)
          [
            d.madeOn,
            d.title,
            d.context,
            d.reasoning,
            d.expected,
            d.confidence,
            d.reviewOn,
            d.outcome,
            d.result,
            d.reviewedOn,
            d.tags,
          ],
      ],
      freeze: 'C2',
    ),
  );
  sheets.add(
    XlsxSheet(
      '里程碑',
      const [
        XlsxColumn('标题', width: 44, wrap: true),
        XlsxColumn('类别', width: 10),
        XlsxColumn('截止日期', width: 12),
        XlsxColumn('状态', width: 10),
        XlsxColumn('完成日期', width: 12),
        XlsxColumn('备注', width: 40, wrap: true),
      ],
      [
        for (final m in repo.milestones()) [m.title, m.category, m.dueOn, m.status, m.completedOn, m.notes],
      ],
    ),
  );
  sheets.add(
    XlsxSheet(
      '信号观察',
      const [
        XlsxColumn('日期', width: 12),
        XlsxColumn('信号', width: 18),
        XlsxColumn('方向', width: 8),
        XlsxColumn('强度', width: 8),
        XlsxColumn('观察', width: 60, wrap: true),
      ],
      [
        for (final o in repo.observations().reversed)
          [o.observedOn, o.signalName, o.direction, o.strength, o.observation],
      ],
      freeze: 'C2',
    ),
  );
  sheets.add(
    XlsxSheet(
      'AI摘要',
      const [
        XlsxColumn('时间', width: 19),
        XlsxColumn('范围', width: 10),
        XlsxColumn('期间', width: 22),
        XlsxColumn('服务商', width: 14),
        XlsxColumn('模型', width: 18),
        XlsxColumn('内容', width: 80, wrap: true),
      ],
      [
        for (final n in repo.aiNotes().reversed)
          [_ts(n.created), n.scope, n.periodLabel, n.provider, n.model, n.content],
      ],
      freeze: 'C2',
    ),
  );
  final pl = Planner(repo);
  final goalTitle = {for (final g in pl.goals()) g.id: g.title};
  sheets.add(
    XlsxSheet(
      '目标',
      const [
        XlsxColumn('跨度', width: 8),
        XlsxColumn('目标', width: 40, wrap: true),
        XlsxColumn('上级目标', width: 30, wrap: true),
        XlsxColumn('领域', width: 8),
        XlsxColumn('进度', width: 8, percent: true),
        XlsxColumn('数值', width: 14),
        XlsxColumn('开始', width: 11),
        XlsxColumn('截止', width: 11),
        XlsxColumn('状态', width: 8),
        XlsxColumn('完成日期', width: 11),
        XlsxColumn('为什么', width: 50, wrap: true),
      ],
      [
        for (final h in goalHorizons)
          for (final g in pl.goals().where((g) => g.horizon == h))
            [
              horizonNames[g.horizon],
              g.title,
              goalTitle[g.parent] ?? '',
              g.area,
              pl.goalProgress(g),
              g.hasTarget ? '${fmtNum(g.current)}/${fmtNum(g.target)}${g.measure}' : '',
              g.startOn,
              g.dueOn,
              goalStatuses[g.status] ?? g.status,
              g.doneOn,
              g.why,
            ],
      ],
      freeze: 'C2',
    ),
  );
  sheets.add(
    XlsxSheet(
      '计划',
      const [
        XlsxColumn('周期', width: 6),
        XlsxColumn('期间', width: 24),
        XlsxColumn('计划', width: 40, wrap: true),
        XlsxColumn('目标', width: 30, wrap: true),
        XlsxColumn('排在', width: 11),
        XlsxColumn('截止', width: 11),
        XlsxColumn('重要', width: 6),
        XlsxColumn('完成', width: 6),
        XlsxColumn('完成日期', width: 11),
        XlsxColumn('顺延次数', width: 8),
        XlsxColumn('来源', width: 12),
        XlsxColumn('备注', width: 40, wrap: true),
      ],
      [
        for (final r in repo.store.db.select('SELECT * FROM tasks WHERE deleted = 0 ORDER BY pkey DESC, done, sort'))
          () {
            final t = PlanTask.fromRow(Map<String, Object?>.from(r));
            return [
              t.period == 'month' ? '月' : '周',
              t.pkey.isEmpty ? '' : periodShortLabel(t.period, t.pkey),
              t.title,
              goalTitle[t.goal] ?? '',
              t.day,
              t.dueOn,
              t.important ? '是' : '',
              t.done ? '是' : '',
              t.doneOn,
              t.carried,
              t.source,
              t.notes,
            ];
          }(),
      ],
      freeze: 'D2',
    ),
  );
  final habits = pl.habits(includeArchived: true);
  final habitName = {for (final h in habits) h.id: h.name};
  sheets.add(
    XlsxSheet(
      '习惯打卡',
      const [
        XlsxColumn('日期', width: 11),
        XlsxColumn('习惯', width: 24),
        XlsxColumn('数值', width: 8),
        XlsxColumn('备注', width: 40, wrap: true),
      ],
      [
        for (final r in repo.store.db.select(
          'SELECT * FROM checkins WHERE deleted = 0 AND value > 0 ORDER BY day DESC',
        ))
          if (habitName.containsKey(r['habit']))
            [asStr(r['day']), habitName[r['habit']], asDouble(r['value']), asStr(r['note'])],
      ],
      freeze: 'C2',
    ),
  );
  sheets.add(
    XlsxSheet(
      '_字段映射',
      const [
        XlsxColumn('工作表'),
        XlsxColumn('列号'),
        XlsxColumn('题目ID'),
        XlsxColumn('子项'),
        XlsxColumn('题型'),
        XlsxColumn('表头'),
      ],
      mapping,
      hidden: true,
    ),
  );
  return buildXlsx(sheets);
}
