import 'model.dart';
import 'periods.dart';
import 'plan_summary.dart';
import 'repo.dart';
import 'stats.dart';
import 'util.dart';
import 'valuefmt.dart';

/// 汇总栏的内容块（界面渲染，也给大模型和报告用）。
sealed class SumBlock {
  const SumBlock();
}

class SumHeading extends SumBlock {
  const SumHeading(this.text);

  final String text;
}

enum Tone { normal, muted, warn, ok }

class SumPara extends SumBlock {
  const SumPara(this.text, {this.tone = Tone.normal, this.link = ''});

  final String text;
  final Tone tone;

  /// 可点击时打开的链接（reviewme:// 或别的软件的链接）。
  final String link;
}

class SumTable extends SumBlock {
  const SumTable(this.headers, this.rows, {this.links = const []});

  final List<String> headers;
  final List<List<String>> rows;

  /// 每行点开的链接（可空）。
  final List<String> links;
}

const appNames = {
  'jobfinder': 'JobFinder 求职',
  'interviewmate': 'InterviewMate 面试',
  'litdesk': 'LitDesk 文献',
  'researchnote': 'ResearchNote 会议',
  'hydrospeak': 'HydroSpeak 英语',
  'reviewme': 'ReviewMe',
};

const activityKinds = {
  'job_shared': '求职跟进',
  'paper_added': '新加入文献',
  'paper_read': '读完文献',
  'note': '写要点',
  'comparison': '文献对比',
  'meeting': '会议',
  'discussion': '文献讨论',
  'todo_done': '完成事项',
  'practice': '英语练习',
  'sentence': '收藏句子',
  'review': '复习',
  'words': '背单词',
  'daily_log': '科研日志',
  'question_resolved': '问题解答',
  'task_done': '完成计划',
  'habit': '习惯打卡',
};

String appName(String app) => appNames[app] ?? app;

String kindName(String app, String kind) {
  if (app == 'hydrospeak' && kind == 'review') return '复习卡片';
  if (app == 'reviewme' && kind == 'review') return '提交复盘';
  return activityKinds[kind] ?? kind;
}

String reviewLink(String cycle, String key) {
  final (s, _) = rangeOf(cycle, key);
  return 'reviewme://review?period=$cycle&date=${fmtDate(s)}';
}

List<SumBlock> buildSummary(Repo repo, String cycle, String key, {DateTime? today}) {
  final t = today ?? DateTime.now();
  final (s, e) = rangeOf(cycle, key);
  final out = <SumBlock>[];
  switch (cycle) {
    case 'day':
      out.addAll(_daySide(repo, key, t));
    case 'week':
      out.addAll(_weekSummary(repo, s, e));
    case 'month':
      out.addAll(_monthSummary(repo, s, e));
    case 'year':
      out.addAll(_yearSummary(repo, s, e));
    default:
      out.addAll(_multiSummary(repo, cycle, s, e));
  }
  out.addAll(planBlocks(repo, cycle, key, today: t));
  out.addAll(_notesBlocks(repo, cycle, key, s, e));
  out.addAll(activityBlocks(repo, cycle, s, e));
  return out;
}

List<SumBlock> _daySide(Repo repo, String key, DateTime today) {
  final d = parseDay(key)!;
  final wk = keyFor('week', d);
  final (ws, we) = rangeOf('week', wk);
  final status = repo.periodStatus('day', fmtDate(ws), fmtDate(we));
  final n = status.values.where((v) => v == 'submitted').length;
  final out = <SumBlock>[const SumHeading('本周进度'), SumPara('本周已提交 $n/7 天日复盘。')];
  final soon = fmtDate(addDays(d, 30));
  final ms = repo.milestones().where((m) => m.open && m.dueOn.isNotEmpty && m.dueOn.compareTo(soon) <= 0).toList();
  if (ms.isNotEmpty) {
    out.add(const SumHeading('临近和逾期的里程碑'));
    for (final m in ms.take(6)) {
      final overdue = m.dueOn.compareTo(fmtDate(d)) < 0;
      out.add(SumPara('${m.title}（${m.dueOn}${overdue ? '，已逾期' : ''}）', tone: overdue ? Tone.warn : Tone.normal));
    }
  }
  final due = repo.decisionsDue(fmtDate(d.isAfter(today) ? d : today));
  if (due.isNotEmpty) {
    out.add(const SumHeading('待回看的决定'));
    for (final x in due.take(5)) {
      out.add(SumPara('${x.title}（应在 ${x.reviewOn} 回看）', link: 'reviewme://decision?id=${x.id}'));
    }
  }
  out.add(const SumPara('每日反省要轻：一行记录就够，别把它变成每晚的自我审判。', tone: Tone.muted));
  return out;
}

List<SumBlock> _weekSummary(Repo repo, DateTime s, DateTime e) {
  final rows = dailySeries(repo, s, e);
  final entries = {for (final x in repo.listEntries(cycle: 'day', start: fmtDate(s), end: fmtDate(e))) x.pkey: x};
  final submitted = rows.where((r) => r.status == 'submitted').length;
  final focus = rows.fold<double>(0, (a, r) => a + (r.focus ?? 0));
  final out = <SumBlock>[
    const SumHeading('本周日复盘汇总'),
    SumPara(
      '已提交 $submitted/7 天。专注合计 ${fmt1(focus)} 小时；睡眠均分 ${fmt1(mean(rows.map((r) => r.sleep)))}，'
      '运动 ${fmt1(mean(rows.map((r) => r.exercise)))}，情绪 ${fmt1(mean(rows.map((r) => r.mood)))}。',
    ),
  ];
  final table = <List<String>>[];
  final links = <String>[];
  for (final r in rows) {
    final ent = entries[r.key];
    links.add(reviewLink('day', r.key));
    if (ent == null) {
      table.add([periodShortLabel('day', r.key), r.status == 'draft' ? '草稿' : '未记录', '', '', '']);
      continue;
    }
    final a = ent.answers;
    var main = asStr(a['main_done']);
    final prev = a['prev_first'];
    if (prev is List && prev.isNotEmpty) {
      final (dn, tn) = carryoverDoneRatio(prev);
      main += '（昨日计划 $dn/$tn）';
    }
    table.add([
      periodShortLabel('day', r.key),
      main,
      fmt1(r.focus),
      '${fmt1(r.sleep, 0)}/${fmt1(r.exercise, 0)}/${fmt1(r.mood, 0)}',
      asStr(a['next_first']),
    ]);
  }
  out.add(SumTable(const ['日期', '主线', '专注', '睡/动/情', '明天第一件事'], table, links: links));
  return out;
}

List<SumBlock> _monthSummary(Repo repo, DateTime s, DateTime e) {
  final rows = dailySeries(repo, s, e);
  final submitted = rows.where((r) => r.status == 'submitted').length;
  final focus = rows.fold<double>(0, (a, r) => a + (r.focus ?? 0));
  final out = <SumBlock>[
    const SumHeading('本月数据'),
    SumPara('日复盘提交 $submitted/${rows.length} 天；专注合计 ${fmt1(focus)} 小时；情绪均分 ${fmt1(mean(rows.map((r) => r.mood)))}。'),
    const SumHeading('各周产出'),
  ];
  final weeks = repo.listEntries(cycle: 'week', start: fmtDate(s), end: fmtDate(e), asc: true);
  final limit = repo.prefs.sideShareLimit;
  if (weeks.isEmpty) out.add(const SumPara('本月还没有周复盘。', tone: Tone.muted));
  for (final w in weeks) {
    final alloc = w.answers['alloc'];
    final share = alloc is Map ? sideShare(asMap(alloc)) : null;
    final shareText = share == null ? '' : '　副业占比 ${pct(share)}';
    final text = outputText(repo.template(w.templateId), w.answers);
    out.add(
      SumPara(
        '${periodShortLabel('week', w.pkey)}$shareText\n${text.isEmpty ? '（无产出记录）' : text}',
        tone: share != null && share > limit ? Tone.warn : Tone.normal,
        link: reviewLink('week', w.pkey),
      ),
    );
  }
  return out;
}

List<SumBlock> _yearSummary(Repo repo, DateTime s, DateTime e) {
  final rows = dailySeries(repo, s, e);
  final submitted = rows.where((r) => r.status == 'submitted').length;
  final weeks = repo.listEntries(cycle: 'week', start: fmtDate(s), end: fmtDate(e));
  final focus = rows.fold<double>(0, (a, r) => a + (r.focus ?? 0));
  final out = <SumBlock>[
    const SumHeading('全年数据'),
    SumPara(
      '日复盘 $submitted 天，周复盘 ${weeks.length} 次；专注合计 ${fmt1(focus, 0)} 小时；'
      '睡眠 ${fmt1(mean(rows.map((r) => r.sleep)))}，运动 ${fmt1(mean(rows.map((r) => r.exercise)))}，'
      '情绪 ${fmt1(mean(rows.map((r) => r.mood)))}。',
    ),
    const SumHeading('各月产出'),
  ];
  final months = repo.listEntries(cycle: 'month', start: fmtDate(s), end: fmtDate(e), asc: true);
  if (months.isEmpty) out.add(const SumPara('今年还没有月复盘。', tone: Tone.muted));
  for (final m in months) {
    final cause = asStr(m.answers['deviation_cause']);
    out.add(
      SumPara(
        '${periodShortLabel('month', m.pkey)}${cause.isEmpty ? '' : '　偏差来自：$cause'}\n'
        '${outputText(repo.template(m.templateId), m.answers)}',
        link: reviewLink('month', m.pkey),
      ),
    );
  }
  final y = '${s.year}';
  final decs = repo.decisions().where((d) => d.madeOn.startsWith(y)).length;
  final msDone = repo.milestones().where((m) => m.completedOn.startsWith(y)).length;
  final obs = repo.observations(start: fmtDate(s), end: fmtDate(e));
  out.add(const SumHeading('其他'));
  out.add(SumPara('今年记录决定 $decs 个；完成里程碑 $msDone 个；信号观察 ${obs.length} 条。'));
  if (obs.isNotEmpty) {
    out.add(
      SumTable(
        const ['信号', '方向', '观察'],
        [
          for (final o in obs.take(12)) [o.signalName, o.direction, o.observation],
        ],
      ),
    );
  }
  return out;
}

List<SumBlock> _multiSummary(Repo repo, String cycle, DateTime s, DateTime e) {
  final years = repo.listEntries(cycle: 'year', start: fmtDate(s), end: fmtDate(e), asc: true);
  final out = <SumBlock>[SumHeading('${s.year}–${e.year} 年各年复盘')];
  if (years.isEmpty) out.add(const SumPara('这一期间还没有年复盘。', tone: Tone.muted));
  for (final y in years) {
    final works = asStr(y.answers['top_works']);
    out.add(
      SumPara(
        '${y.pkey} 年\n成绩单：${works.isEmpty ? '—' : works}\n'
        '下一年目标：${outputText(repo.template(y.templateId), y.answers).isEmpty ? '—' : outputText(repo.template(y.templateId), y.answers)}',
        link: reviewLink('year', y.pkey),
      ),
    );
  }
  if (cycle == '5y' || cycle == '10y') {
    final sub = repo.listEntries(cycle: cycle == '5y' ? '3y' : '5y', start: fmtDate(s), end: fmtDate(e), asc: true);
    for (final x in sub) {
      out.add(SumPara('${cycleNames[x.cycle]} ${x.pkey}\n${outputText(repo.template(x.templateId), x.answers)}'));
    }
  }
  final cal = calibration(
    repo.decisions().where((d) => d.madeOn.compareTo(fmtDate(s)) >= 0 && d.madeOn.compareTo(fmtDate(e)) <= 0).toList(),
  );
  out.add(const SumHeading('这一期间的决策校准'));
  out.add(SumPara(cal.text));
  return out;
}

List<SumBlock> _notesBlocks(Repo repo, String cycle, String key, DateTime s, DateTime e) {
  final notes = [
    ...repo.notesFor(cycle, key),
    if (cycle == 'week' || cycle == 'month') ...repo.dayNotesBetween(fmtDate(s), fmtDate(e)),
  ];
  if (notes.isEmpty) return const [];
  return [
    const SumHeading('别的软件记入的内容'),
    for (final n in notes)
      SumPara(
        '${n.cycle == 'day' && cycle != 'day' ? '${periodShortLabel('day', n.pkey)} ' : ''}'
        '${n.title.isEmpty ? '' : '${n.title}：'}${n.text}${n.source.isEmpty ? '' : '（来自 ${appName(n.source)}）'}',
        link: n.link,
      ),
  ];
}

/// 联动：别的软件在这段时间里做了什么。
List<SumBlock> activityBlocks(Repo repo, String cycle, DateTime s, DateTime e) {
  final acts = repo.activities(fmtDate(s), fmtDate(e)).where((a) => a.app != 'reviewme').toList();
  if (acts.isEmpty) return const [];
  final out = <SumBlock>[const SumHeading('其他软件的活动')];
  if (cycle == 'day') {
    final byApp = <String, List<Activity>>{};
    for (final a in acts) {
      byApp.putIfAbsent(a.app, () => []).add(a);
    }
    for (final e in byApp.entries) {
      out.add(SumPara(appName(e.key), tone: Tone.muted));
      for (final a in e.value) {
        final extra = [
          if (a.minutes > 0) '${fmtNum(a.minutes)} 分钟',
          if (a.count > 1) '${a.count} 个',
          if (a.detail.isNotEmpty) a.detail,
        ].join('，');
        final title = a.title.isEmpty ? kindName(a.app, a.kind) : '${kindName(a.app, a.kind)}：${a.title}';
        out.add(SumPara('$title${extra.isEmpty ? '' : '（$extra）'}', link: a.link));
      }
    }
    return out;
  }
  // 周以上：按软件和类型汇总次数、数量和时长
  final agg = <(String, String), (int, int, double)>{};
  for (final a in acts) {
    final k = (a.app, a.kind);
    final (n, c, m) = agg[k] ?? (0, 0, 0.0);
    agg[k] = (n + 1, c + (a.count > 0 ? a.count : 1), m + a.minutes);
  }
  final rows = <List<String>>[];
  for (final e in agg.entries) {
    final (n, c, m) = e.value;
    rows.add([appName(e.key.$1), kindName(e.key.$1, e.key.$2), '$n', c == n ? '' : '$c', m > 0 ? fmtNum(m) : '']);
  }
  out.add(SumTable(const ['软件', '活动', '次数', '数量', '分钟'], rows));
  if (cycle == 'week') {
    final titled = acts
        .where((a) => a.title.isNotEmpty && (a.kind == 'paper_read' || a.kind == 'comparison' || a.kind == 'meeting'))
        .toList();
    if (titled.isNotEmpty) {
      out.add(const SumPara('本周读完、对比和会议：', tone: Tone.muted));
      for (final a in titled.take(15)) {
        out.add(SumPara('${periodShortLabel('day', a.day)} ${kindName(a.app, a.kind)}：${a.title}', link: a.link));
      }
    }
  }
  return out;
}

/// 汇总的纯文本（给大模型）。
String summaryText(List<SumBlock> blocks) {
  final b = StringBuffer();
  for (final x in blocks) {
    switch (x) {
      case SumHeading(:final text):
        b.writeln('\n【$text】');
      case SumPara(:final text):
        b.writeln(text);
      case SumTable(:final headers, :final rows):
        b.writeln(headers.join(' | '));
        for (final r in rows) {
          b.writeln(r.join(' | '));
        }
    }
  }
  return b.toString().trim();
}
