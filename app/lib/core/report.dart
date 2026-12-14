import 'docx.dart';
import 'model.dart';
import 'periods.dart';
import 'plan_summary.dart';
import 'repo.dart';
import 'stats.dart';
import 'summary.dart';
import 'templates.dart';
import 'util.dart';
import 'valuefmt.dart';

/// 某一期及其下级记录的文字（给大模型分析）。
String entryText(Repo repo, Entry e) {
  final t = repo.template(e.templateId);
  final lines = ['【${cycleNames[e.cycle]}｜${periodLabel(e.cycle, e.pkey)}】'];
  if (e.tags.isNotEmpty) lines.add('标签：${e.tags.join('、')}');
  for (final q in t?.questions ?? const <Question>[]) {
    final v = e.answers[q.id];
    if (!isEmptyValue(v)) lines.add('- ${q.label}：${displayValue(q, v)}');
  }
  return lines.join('\n');
}

String buildScopeText(Repo repo, String cycle, String key, {DateTime? today}) {
  final now = today ?? DateTime.now();
  final (s, e) = rangeOf(cycle, key);
  final parts = ['复盘范围：${cycleNames[cycle]} ${periodLabel(cycle, key)}'];
  final main = repo.entry(cycle, key);
  final draft = repo.draft(cycle, key);
  if (main != null) {
    parts.add(entryText(repo, main));
  } else if (draft != null) {
    parts.add(
      entryText(
        repo,
        Entry(
          id: '',
          cycle: cycle,
          pkey: key,
          start: '',
          end: '',
          templateId: draft.templateId,
          answers: draft.answers,
          tags: draft.tags,
          created: 0,
          updated: 0,
        ),
      ).replaceFirst('】', '】（草稿）'),
    );
  } else {
    parts.add('（这一期的复盘还没有提交）');
  }
  final child = childCycle[cycle];
  if (child != null) {
    final kids = repo.listEntries(cycle: child, start: fmtDate(s), end: fmtDate(e), asc: true);
    if (kids.isNotEmpty) {
      parts.add('\n===== 期间内的${cycleNames[child]}（${kids.length} 条）=====');
      for (final k in kids) {
        if (child == 'day' || child == 'week' || child == 'month') {
          parts.add(entryText(repo, k));
        } else {
          parts.add(
            '${periodLabel(child, k.pkey)}：${outputText(repo.template(k.templateId), k.answers).replaceAll('\n', '；')}',
          );
        }
      }
    }
  }
  if (cycle == 'week' || cycle == 'month' || cycle == 'year') {
    final end = e.isAfter(now) ? dateOnly(now) : e;
    final rows = dailySeries(repo, s, end.isBefore(s) ? s : end);
    final focus = rows.fold<double>(0, (a, r) => a + (r.focus ?? 0));
    final moods = rows.map((r) => r.mood).whereType<double>().toList();
    parts.add(
      '\n===== 日记录统计 =====\n日复盘提交 ${rows.where((r) => r.status == 'submitted').length}/${rows.length} 天；'
      '专注合计 ${focus.toStringAsFixed(1)} 小时；'
      '${moods.isEmpty ? '没有情绪评分' : '情绪均分 ${(moods.reduce((a, b) => a + b) / moods.length).toStringAsFixed(1)}'}',
    );
  }
  if (cycle == 'year' || multiYears.containsKey(cycle)) {
    final decs = repo
        .decisions()
        .where((d) => d.madeOn.compareTo(fmtDate(s)) >= 0 && d.madeOn.compareTo(fmtDate(e)) <= 0)
        .toList();
    if (decs.isNotEmpty) {
      parts.add('\n===== 决策日志 =====');
      for (final d in decs) {
        parts.add('- ${d.madeOn} ${d.title}（把握度 ${d.confidence ?? '—'}%，${d.reviewed ? '结果 ${d.resultText}' : '待回看'}）');
      }
    }
    final obs = repo.observations(start: fmtDate(s), end: fmtDate(e));
    if (obs.isNotEmpty) {
      parts.add('\n===== 长期信号观察 =====');
      for (final o in obs) {
        parts.add('- ${o.observedOn} ${o.signalName}（${o.direction}）：${o.observation}');
      }
    }
  }
  final plan = planText(repo, cycle, key);
  if (plan.trim().isNotEmpty) parts.add('\n===== 计划、目标与习惯 =====\n$plan');
  final acts = activityBlocks(repo, cycle, s, e);
  if (acts.isNotEmpty) parts.add('\n===== 其他软件的活动 =====\n${summaryText(acts.skip(1).toList())}');
  final notes = repo.notesFor(cycle, key);
  if (notes.isNotEmpty) {
    parts.add('\n===== 别的软件记入的内容 =====');
    for (final n in notes) {
      parts.add('- ${n.title.isEmpty ? '' : '${n.title}：'}${n.text}');
    }
  }
  return parts.join('\n');
}

const systemPrompt = '''你是一位严谨、坦诚的复盘教练，服务对象是一位做“AI + 水文气象”方向的科研工作者。
请基于用户提供的复盘记录说话，不要编造记录里没有的事实。
要求：
1. 不奉承，不空泛鼓励；指出记录中的模式、前后矛盾和遗漏。
2. 区分“能控制的因素”和“环境造成的因素”，既不把一切归咎于个人，也不全推给环境。
3. 结合时间分配、专注时长、承接计划的完成情况等数据说话。
4. 最后给出不超过 3 条具体、可执行的建议。
5. 如果记录中出现持续的低落或焦虑，请温和地建议对方找信任的人聊聊或寻求专业支持。
用中文、Markdown 输出，控制在 800 字以内。''';

const reportPrompt = '''你是一位严谨、坦诚的复盘教练。请根据用户提供的全年复盘材料，起草一份年度报告初稿。
结构：一、年度概况（用数据说话）；二、做得好的地方；三、主要问题与原因（区分可控与环境因素）；
四、对长期信号的判断；五、明年的三个重点。
不奉承，不编造材料中没有的事实；材料不足时直接说明。用中文、Markdown 输出，控制在 1500 字以内。''';

// ───────────────────────── 年度报告 ─────────────────────────

List<DocBlock> buildYearReport(Repo repo, int year, {String? aiNote, DateTime? today}) {
  final now = today ?? DateTime.now();
  final s = DateTime(year, 1, 1), e = DateTime(year, 12, 31);
  final ys = '$year';
  final out = <DocBlock>[DocHeading('$year 年度复盘报告', level: 0)];

  out.add(const DocHeading('一、年复盘'));
  final ye = repo.entry('year', ys);
  if (ye != null) {
    final t = repo.template(ye.templateId);
    for (final q in t?.questions ?? const <Question>[]) {
      final v = ye.answers[q.id];
      if (isEmptyValue(v)) continue;
      out.add(DocPara(q.label, bold: true));
      out.add(DocPara(displayValue(q, v)));
    }
  } else {
    out.add(const DocPara('这一年还没有提交年复盘。'));
  }

  out.add(const DocHeading('二、数据概览'));
  final rows = dailySeries(repo, s, year == now.year ? dateOnly(now) : e);
  final sub = rows.where((r) => r.status == 'submitted').length;
  var longest = 0, run = 0;
  for (final r in rows) {
    run = r.status == 'submitted' ? run + 1 : 0;
    if (run > longest) longest = run;
  }
  final weeks = weeklyAllocSeries(repo, s, e).where((w) => w.has).toList();
  final months = repo.listEntries(cycle: 'month', start: fmtDate(s), end: fmtDate(e), asc: true);
  final focus = rows.fold<double>(0, (a, r) => a + (r.focus ?? 0));
  final overview = <List<String>>[
    ['指标', '数值'],
    ['日复盘提交天数', '$sub / ${rows.length}'],
    ['最长连续记录', '$longest 天'],
    ['专注时长合计', '${fmt1(focus, 0)} 小时'],
    [
      '睡眠 / 运动 / 情绪 均分',
      '${fmt1(mean(rows.map((r) => r.sleep)))} / ${fmt1(mean(rows.map((r) => r.exercise)))} / ${fmt1(mean(rows.map((r) => r.mood)))}',
    ],
    ['周复盘次数', '${repo.listEntries(cycle: 'week', start: fmtDate(s), end: fmtDate(e)).length}'],
    ['月复盘次数', '${months.length}'],
  ];
  if (weeks.isNotEmpty) {
    overview.add([
      '周均时间分配',
      [for (final c in allocCategories) '$c ${fmt1(mean(weeks.map((w) => w.values[c])))}h'].join('；'),
    ]);
    overview.add(['副业占比（周均）', pct(mean(weeks.map((w) => w.share)) ?? 0)]);
  }
  out.add(DocTable(overview));

  out.add(const DocHeading('三、各月产出'));
  if (months.isEmpty) out.add(const DocPara('今年没有月复盘记录。'));
  for (final m in months) {
    final cause = asStr(m.answers['deviation_cause']);
    out.add(DocHeading('${periodLabel('month', m.pkey)}${cause.isEmpty ? '' : '（偏差来自：$cause）'}', level: 2));
    final items = splitItems(outputText(repo.template(m.templateId), m.answers));
    if (items.isEmpty) out.add(const DocPara('（无产出记录）'));
    for (final it in items) {
      out.add(DocPara(it, bullet: true));
    }
  }

  out.add(const DocHeading('四、决策日志'));
  final all = repo.decisions();
  final decs = all.where((d) => d.madeOn.startsWith(ys)).toList().reversed.toList();
  if (decs.isEmpty) {
    out.add(const DocPara('今年没有记录决定。'));
  } else {
    out.add(
      DocTable([
        ['日期', '决定', '把握度', '回看日期', '结果'],
        for (final d in decs) [d.madeOn, d.title, '${d.confidence ?? '—'}%', d.reviewOn, d.resultText],
      ]),
    );
  }
  out.add(DocPara('今年回看的决定：${calibration(all.where((d) => d.reviewedOn.startsWith(ys)).toList()).text}'));

  out.add(const DocHeading('五、里程碑'));
  final ms = repo.milestones();
  final cutoff = fmtDate(now.isBefore(e) ? now : e);
  final openMs = ms.where((m) => m.open && m.dueOn.isNotEmpty).toList();
  final done = ms.where((m) => m.completedOn.startsWith(ys)).toList();
  final overdue = openMs.where((m) => m.dueOn.compareTo(cutoff) < 0).toList();
  final remaining = openMs.where((m) => m.dueOn.compareTo(cutoff) >= 0 && m.dueOn.compareTo(fmtDate(e)) <= 0).toList();
  final upcoming = openMs.where((m) => m.dueOn.compareTo(fmtDate(e)) > 0).take(5).toList();
  out.add(DocPara('今年完成 ${done.length} 个：${done.isEmpty ? '无' : done.map((m) => m.title).join('；')}'));
  if (overdue.isNotEmpty) out.add(DocPara('已过截止日期仍未完成：${overdue.map((m) => '${m.title}（${m.dueOn}）').join('；')}'));
  if (remaining.isNotEmpty) out.add(DocPara('今年剩余的节点：${remaining.map((m) => '${m.title}（${m.dueOn}）').join('；')}'));
  if (upcoming.isNotEmpty) out.add(DocPara('之后的节点：${upcoming.map((m) => '${m.title}（${m.dueOn}）').join('；')}'));

  out.add(const DocHeading('六、长期信号观察'));
  final obs = repo.observations(start: fmtDate(s), end: fmtDate(e)).reversed.toList();
  if (obs.isEmpty) {
    out.add(const DocPara('今年没有记录信号观察。'));
  } else {
    out.add(
      DocTable([
        ['日期', '信号', '方向', '观察'],
        for (final o in obs) [o.observedOn, o.signalName, o.direction, o.observation],
      ]),
    );
  }

  final planPart = planBlocks(repo, 'year', ys, today: now);
  if (planPart.isNotEmpty) {
    out.add(const DocHeading('七、目标、计划与习惯'));
    out.addAll(_sumToDoc(planPart));
  }
  final n1 = planPart.isNotEmpty ? '八' : '七', n2 = planPart.isNotEmpty ? '九' : '八';

  final acts = activityBlocks(repo, 'year', s, e);
  if (acts.isNotEmpty) {
    out.add(DocHeading('$n1、其他软件的活动'));
    for (final b in acts.skip(1)) {
      if (b case SumTable(:final headers, :final rows)) out.add(DocTable([headers, ...rows]));
    }
  }

  if (aiNote != null && aiNote.trim().isNotEmpty) {
    out.add(DocHeading('${acts.isNotEmpty ? n2 : n1}、AI 摘要（仅供参考）'));
    for (final para in aiNote.split('\n\n')) {
      if (para.trim().isNotEmpty) out.add(DocPara(para.trim()));
    }
  }
  return out;
}

List<DocBlock> _sumToDoc(List<SumBlock> blocks) => [
  for (final b in blocks)
    switch (b) {
      SumHeading(:final text) => DocHeading(text, level: 2),
      SumPara(:final text) => DocPara(text),
      SumTable(:final headers, :final rows) => DocTable([headers, ...rows]),
    },
];

/// 计划与习惯部分的纯文本（给大模型）。
String planText(Repo repo, String cycle, String key) {
  final lines = <String>[];
  for (final b in planBlocks(repo, cycle, key)) {
    switch (b) {
      case SumHeading(:final text):
        lines.add('【$text】');
      case SumPara(:final text):
        lines.add(text);
      case SumTable(:final headers, :final rows):
        lines.add(headers.join(' | '));
        for (final r in rows) {
          lines.add(r.join(' | '));
        }
    }
  }
  return lines.join('\n');
}

String blocksToMarkdown(List<DocBlock> blocks) {
  final out = <String>[];
  for (final b in blocks) {
    switch (b) {
      case DocHeading(:final text, :final level):
        out.add('${'#' * (level + 1)} $text\n');
      case DocPara(:final text, :final bold, :final bullet):
        if (bullet) {
          out.add('- $text');
        } else if (bold) {
          out.add('**$text**  ');
        } else {
          out.add('${text.replaceAll('\n', '  \n')}\n');
        }
      case DocTable(:final rows):
        if (rows.isEmpty) continue;
        String cell(String c) => c.replaceAll('|', '／').replaceAll('\n', ' ');
        out.add('| ${rows.first.map(cell).join(' | ')} |');
        out.add('|${'---|' * rows.first.length}');
        for (final r in rows.skip(1)) {
          out.add('| ${r.map(cell).join(' | ')} |');
        }
        out.add('');
    }
  }
  return out.join('\n');
}
