import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reviewme/core/db.dart';
import 'package:reviewme/core/excel_mirror.dart';
import 'package:reviewme/core/legacy_import.dart';
import 'package:reviewme/core/model.dart';
import 'package:reviewme/core/periods.dart';
import 'package:reviewme/core/report.dart';
import 'package:reviewme/core/docx.dart';
import 'package:reviewme/core/repo.dart';
import 'package:reviewme/core/stats.dart';
import 'package:reviewme/core/store.dart';
import 'package:reviewme/core/summary.dart';
import 'package:reviewme/core/util.dart';
import 'package:reviewme/core/valuefmt.dart';
import 'package:reviewme/services/reminders.dart';
import 'package:sqlite3/sqlite3.dart';

Repo newRepo(String device, {Clock clock = const Clock()}) {
  final db = AppDatabase.memory();
  final repo = Repo(NoteStore(db, deviceId: device, clock: clock));
  repo.seedDefaults();
  return repo;
}

/// 按 1.0 版的表结构造一个旧数据库。
String makeLegacyDb(String dir) {
  final path = p.join(dir, 'review.db');
  final db = sqlite3.open(path);
  db.execute('''
CREATE TABLE templates(id INTEGER PRIMARY KEY, cycle TEXT NOT NULL, version INTEGER NOT NULL,
    questions TEXT NOT NULL, note TEXT, created_at TEXT NOT NULL, UNIQUE(cycle, version));
CREATE TABLE entries(id INTEGER PRIMARY KEY, cycle TEXT NOT NULL, period_key TEXT NOT NULL,
    start_date TEXT NOT NULL, end_date TEXT NOT NULL, template_id INTEGER REFERENCES templates(id),
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, UNIQUE(cycle, period_key));
CREATE TABLE answers(entry_id INTEGER NOT NULL, qid TEXT NOT NULL, value TEXT, PRIMARY KEY(entry_id, qid));
CREATE TABLE entry_tags(entry_id INTEGER NOT NULL, tag TEXT NOT NULL, PRIMARY KEY(entry_id, tag));
CREATE TABLE drafts(cycle TEXT NOT NULL, period_key TEXT NOT NULL, data TEXT NOT NULL,
    updated_at TEXT NOT NULL, PRIMARY KEY(cycle, period_key));
CREATE TABLE decisions(id INTEGER PRIMARY KEY, made_on TEXT, title TEXT NOT NULL, context TEXT,
    reasoning TEXT, expected TEXT, confidence INTEGER, review_on TEXT,
    outcome TEXT, result REAL, reviewed_on TEXT, tags TEXT, created_at TEXT, updated_at TEXT);
CREATE TABLE milestones(id INTEGER PRIMARY KEY, title TEXT NOT NULL, category TEXT, due_on TEXT,
    status TEXT DEFAULT '未开始', notes TEXT, completed_on TEXT, created_at TEXT, updated_at TEXT);
CREATE TABLE signals(id INTEGER PRIMARY KEY, name TEXT NOT NULL, description TEXT, if_then TEXT, sort INTEGER DEFAULT 0);
CREATE TABLE signal_obs(id INTEGER PRIMARY KEY, signal_id INTEGER NOT NULL, observed_on TEXT, observation TEXT,
    direction TEXT, strength INTEGER, created_at TEXT);
CREATE TABLE ai_notes(id INTEGER PRIMARY KEY, created_at TEXT, scope TEXT, period_label TEXT,
    provider TEXT, model TEXT, content TEXT);
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
''');
  final repo = newRepo('tmp');
  final dayQs = repo.activeTemplate('day').questions.map((q) => q.m).toList();
  db.execute("INSERT INTO templates VALUES(1, 'day', 1, ?, '默认模板', '2026-09-01T10:00:00')", [jsonEncode(dayQs)]);
  final custom = [
    ...dayQs,
    {'id': 'gratitude', 'label': '今天感谢谁', 'type': 'text'},
  ];
  db.execute("INSERT INTO templates VALUES(2, 'day', 2, ?, '加了一题', '2026-10-01T10:00:00')", [jsonEncode(custom)]);
  final weekQs = repo.activeTemplate('week').questions.map((q) => q.m).toList();
  db.execute("INSERT INTO templates VALUES(3, 'week', 1, ?, '默认模板', '2026-09-01T10:00:00')", [jsonEncode(weekQs)]);
  db.execute(
    "INSERT INTO entries VALUES(1, 'day', '2026-10-05', '2026-10-05', '2026-10-05', 2, '2026-10-05T22:31:00', '2026-10-05T22:40:00')",
  );
  for (final (q, v) in [
    ('main_done', '完成'),
    ('focus_hours', 5.5),
    ('mood', 7),
    ('next_first', '写方法部分'),
    ('gratitude', '导师'),
    (
      'prev_first',
      [
        {'item': '跑模型', 'done': true},
      ],
    ),
  ]) {
    db.execute('INSERT INTO answers VALUES(1, ?, ?)', [q, jsonEncode(v)]);
  }
  db.execute("INSERT INTO entry_tags VALUES(1, 'MLP')");
  db.execute(
    "INSERT INTO entries VALUES(2, 'week', '2026-W41', '2026-10-05', '2026-10-11', 3, '2026-10-09T17:00:00', '2026-10-09T17:10:00')",
  );
  db.execute("INSERT INTO answers VALUES(2, 'alloc', ?)", [
    jsonEncode({'主线科研': 30, '学新能力': 5, '建立联系': 2, '副业积累': 6, '休息': 7}),
  ]);
  db.execute("INSERT INTO answers VALUES(2, 'next_top3', ?)", [jsonEncode('1. 投稿\n2. 改图\n3. 发邮件')]);
  db.execute("INSERT INTO drafts VALUES('day', '2026-10-06', ?, '2026-10-06T21:00:00')", [
    jsonEncode({
      'answers': {'main_task': '草稿内容'},
      'tags': ['草稿'],
      'template_id': 2,
    }),
  ]);
  db.execute(
    "INSERT INTO decisions VALUES(1, '2026-09-10', '先投 Nature', '背景', '理由', '预期', 70, '2026-11-10', '被拒', 0, '2026-11-12', '', '2026-09-10T10:00:00', '2026-11-12T10:00:00')",
  );
  db.execute(
    "INSERT INTO milestones VALUES(1, 'MLP 稿件投出 Nature', '科研', '2026-12-31', '进行中', '改过的', '', '2026-09-01T10:00:00', '')",
  );
  db.execute("INSERT INTO signals VALUES(1, '高校长聘规则', '说明', '调整', 0)");
  db.execute("INSERT INTO signal_obs VALUES(1, 1, '2026-10-01', '某校取消长聘', '利空', 2, '2026-10-01T09:00:00')");
  db.execute(
    "INSERT INTO ai_notes VALUES(1, '2026-10-12T10:00:00', 'week', '2026年第41周', 'DeepSeek', 'deepseek-chat', '分析内容')",
  );
  db.close();
  return path;
}

void main() {
  test('周期：键、范围、翻页、标签', () {
    expect(keyFor('week', DateTime(2026, 12, 11)), '2026-W50');
    expect(keyFor('week', DateTime(2027, 1, 1)), '2026-W53');
    expect(rangeOf('week', '2026-W50'), (DateTime(2026, 12, 7), DateTime(2026, 12, 13)));
    expect(keyFor('3y', DateTime(2026, 5, 1)), '2024-2026');
    expect(keyFor('3y', DateTime(2027, 5, 1)), '2027-2029');
    expect(keyFor('10y', DateTime(2030, 5, 1)), '2028-2037');
    expect(shiftKey('month', '2026-12', 1), '2027-01');
    expect(shiftKey('month', '2026-01', -1), '2025-12');
    expect(shiftKey('week', '2026-W53', 1), '2027-W01');
    expect(shiftKey('5y', '2027-2031', 1), '2032-2036');
    expect(periodLabel('day', '2026-12-11'), '2026年12月11日 星期五');
    expect(periodLabel('week', '2026-W50'), '2026年第50周（12月7日–12月13日）');
    expect(keysInRange('month', DateTime(2026, 11, 15), DateTime(2027, 1, 2)), ['2026-11', '2026-12', '2027-01']);
    expect(isBlockEndYear('3y', 2029), isTrue);
    expect(isBlockEndYear('3y', 2028), isFalse);
  });

  test('提交、草稿、承接、统计', () {
    final repo = newRepo('dev1');
    final t = repo.activeTemplate('day');
    expect(t.outputs.map((q) => q.id), ['next_first']);
    repo.saveDraft('day', '2026-12-10', {'main_task': '写论文'}, ['MLP'], t.id);
    expect(repo.periodStatus('day', '2026-12-01', '2026-12-31'), {'2026-12-10': 'draft'});
    repo.saveEntry(
      'day',
      '2026-12-10',
      {'focus_hours': 6, 'mood': 3, 'next_first': '改图', 'main_task': ' '},
      ['MLP'],
      t.id,
    );
    expect(repo.draft('day', '2026-12-10'), isNull);
    final e = repo.entry('day', '2026-12-10')!;
    expect(e.answers.containsKey('main_task'), isFalse);
    expect(repo.periodStatus('day', '2026-12-01', '2026-12-31'), {'2026-12-10': 'submitted'});
    repo.saveEntry('day', '2026-12-11', {'focus_hours': 4, 'mood': 3, 'next_first': 'x'}, [], t.id);
    expect(streaks(repo, DateTime(2026, 12, 11)), (2, 2));
    expect(streaks(repo, DateTime(2026, 12, 12)), (2, 2));
    final rows = dailySeries(repo, DateTime(2026, 12, 7), DateTime(2026, 12, 13));
    expect(rows.where((r) => r.focus != null).length, 2);
    expect(repo.listEntries(text: '改图').length, 1);
    expect(repo.listEntries(tag: 'MLP').length, 1);
    expect(repo.allTags(), ['MLP']);
    final sum = buildSummary(repo, 'week', '2026-W50', today: DateTime(2026, 12, 11));
    expect(summaryText(sum), contains('已提交 2/7 天'));
    expect(summaryText(sum), contains('专注合计 10.0 小时'));
    repo.deleteEntry(e.id);
    expect(repo.entry('day', '2026-12-10'), isNull);
    expect(repo.listEntries().length, 1);
  });

  test('值的显示', () {
    final alloc = Question({'id': 'alloc', 'type': 'alloc', 'label': '分配'});
    expect(displayValue(alloc, {'主线科研': 30, '副业积累': 10}), '主线科研 30h；副业积累 10h（合计 40h，副业占比 25%）');
    final co = Question({'id': 'c', 'type': 'carryover', 'label': 'c'});
    expect(
      displayValue(co, [
        {'item': 'A', 'done': true},
        {'item': 'B', 'done': false},
      ]),
      '✓ A\n✗ B',
    );
    expect(splitItems('1. 投稿\n2、改图\n- 发邮件'), ['投稿', '改图', '发邮件']);
    expect(displayValue(Question({'type': 'hours'}), 5.0), '5h');
  });

  test('决策校准', () {
    final c = calibration([
      Decision(confidence: 80, result: 1),
      Decision(confidence: 80, result: 0),
      Decision(confidence: 60, result: 1),
      Decision(confidence: 90),
    ]);
    expect(c.n, 3);
    expect(c.brier!, closeTo((0.04 + 0.64 + 0.16) / 3, 1e-9));
    expect(c.text, contains('已回看 3 个决定'));
  });

  test('情绪关怀', () {
    final repo = newRepo('dev1');
    final t = repo.activeTemplate('day');
    final today = DateTime(2026, 12, 14);
    for (var i = 0; i < 12; i++) {
      repo.saveEntry('day', fmtDate(addDays(today, -i)), {'mood': 3, 'next_first': 'x'}, [], t.id);
    }
    expect(moodAlert(repo, today), isTrue);
    expect(moodAlert(repo, today, threshold: 2), isFalse);
  });

  test('两台设备的预置数据不重复，修改不会被后装的设备盖掉', () {
    final a = newRepo('deva');
    final s0 = a.signals().first;
    a.saveSignal(s0..name = '改过的名字');
    final b = newRepo('devb');
    // b 后装，自己写了预置；同步时两边交换全部改动
    b.store.importOps(a.store.allOps());
    a.store.importOps(b.store.allOps());
    expect(b.signals().length, 6);
    expect(b.signals().first.name, '改过的名字');
    expect(a.signals().first.name, '改过的名字');
    expect(b.templatesFor('day').length, 1);
  });

  test('导入 1.0 版数据库', () {
    final dir = Directory.systemTemp.createTempSync('rm_legacy');
    final path = makeLegacyDb(dir.path);
    final repo = newRepo('dev1');
    final res = importLegacyDatabase(repo, path);
    expect(res.entries, 2);
    expect(res.drafts, 1);
    expect(res.templates, 1, reason: '与默认相同的模板不重复导入');
    expect(res.decisions, 1);
    final e = repo.entry('day', '2026-10-05')!;
    expect(e.answers['focus_hours'], 5.5);
    expect(e.answers['prev_first'], [
      {'item': '跑模型', 'done': true},
    ]);
    expect(e.tags, ['MLP']);
    expect(repo.template(e.templateId)!.question('gratitude')!.label, '今天感谢谁');
    expect(repo.activeTemplate('day').id, 'lg-tpl-2');
    expect(repo.activeTemplate('week').id, 'tpl-week-default');
    expect(repo.draft('day', '2026-10-06')!.answers['main_task'], '草稿内容');
    expect(repo.decisions().single.result, 0);
    expect(repo.decisions().single.confidence, 70);
    expect(repo.milestones().single.notes, '改过的', reason: '预置里程碑换成旧版的');
    expect(repo.signals().single.obsCount, 1);
    expect(repo.observations().single.signalName, '高校长聘规则');
    expect(repo.aiNotes().single.content, '分析内容');
    // 再导入一次不重复
    importLegacyDatabase(repo, path);
    expect(repo.listEntries().length, 2);
    expect(repo.decisions().length, 1);
    expect(repo.milestones().length, 1);
    // 周复盘的副业占比
    final w = repo.entry('week', '2026-W41')!;
    expect(sideShare(asMap(w.answers['alloc'])), closeTo(0.12, 1e-9));
    expect(sideShareExceeded(w.answers['alloc'], 0.1), isTrue);
  });

  test('年度报告、Excel 镜像、大模型材料', () {
    final dir = Directory.systemTemp.createTempSync('rm_report');
    final repo = newRepo('dev1');
    importLegacyDatabase(repo, makeLegacyDb(dir.path));
    final blocks = buildYearReport(repo, 2026, aiNote: '总结一段\n\n第二段', today: DateTime(2026, 12, 11));
    final md = blocksToMarkdown(blocks);
    expect(md, contains('# 2026 年度复盘报告'));
    expect(md, contains('| 2026-09-10 | 先投 Nature | 70% | 2026-11-10 | 未应验 |'));
    expect(md, contains('AI 摘要'));
    final docx = buildDocx(blocks, title: '2026 年度复盘报告');
    final za = ZipDecoder().decodeBytes(docx);
    expect(za.findFile('word/document.xml'), isNotNull);
    final xlsx = buildExcelMirror(repo);
    final x = ZipDecoder().decodeBytes(xlsx);
    final wb = utf8.decode(x.findFile('xl/workbook.xml')!.content);
    expect(wb, contains('日复盘'));
    expect(wb, contains('_字段映射'));
    final s2 = utf8.decode(x.findFile('xl/worksheets/sheet2.xml')!.content);
    expect(s2, contains('今天感谢谁'));
    expect(s2, contains('<v>5.5</v>'));
    final scope = buildScopeText(repo, 'week', '2026-W41', today: DateTime(2026, 12, 11));
    expect(scope, contains('期间内的日复盘（1 条）'));
    expect(scope, contains('今天感谢谁：导师'));
  });

  test('提醒：只在还没提交时提醒', () {
    final repo = newRepo('dev1');
    final t = repo.activeTemplate('day');
    final now = DateTime(2026, 12, 11, 12, 0);
    repo.saveEntry('day', '2026-12-11', {'next_first': 'x'}, [], t.id);
    repo.saveDecision(Decision(title: '换方向', madeOn: '2026-12-01', reviewOn: '2026-12-05', confidence: 60));
    final plan = planReminders(repo, ReminderSettings({}), now, days: 21);
    final keys = plan.map((r) => r.payload).toList();
    expect(keys.contains('review:day:2026-12-11'), isFalse);
    expect(keys.contains('review:day:2026-12-12'), isTrue);
    expect(keys.contains('review:week:2026-W50'), isTrue);
    expect(keys.contains('review:month:2026-12'), isTrue);
    expect(keys.where((k) => k.startsWith('decision:')).length, 1);
    final yearly = plan.where((r) => r.payload == 'review:year:2026').toList();
    expect(yearly.length, 4);
  });
}
