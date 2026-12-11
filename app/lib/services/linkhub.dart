import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../core/model.dart';
import '../core/periods.dart';
import '../core/plan.dart';
import '../core/repo.dart';
import '../core/summary.dart';
import '../core/util.dart';
import 'settings.dart';

/// 带时区的 ISO 8601：2026-12-11T12:06:00+08:00。
String isoWithOffset(DateTime t) {
  final l = t.toLocal();
  final off = l.timeZoneOffset;
  final sign = off.isNegative ? '-' : '+';
  final m = off.inMinutes.abs();
  return '${fmtDate(l)}T${two(l.hour)}:${two(l.minute)}:${two(l.second)}$sign${two(m ~/ 60)}:${two(m % 60)}';
}

/// reviewme:// 链接要打开的东西。
sealed class AppLink {
  const AppLink();

  static AppLink? parse(String raw) {
    final u = Uri.tryParse(raw.trim());
    if (u == null || u.scheme.toLowerCase() != 'reviewme') return null;
    final what = u.host.isNotEmpty ? u.host : u.path.replaceAll('/', '');
    switch (what.toLowerCase()) {
      case 'review':
        final cycle = u.queryParameters['period'] ?? 'day';
        if (!cycles.contains(cycle)) return null;
        final date = parseDay(u.queryParameters['date'] ?? '') ?? DateTime.now();
        final key = u.queryParameters['key'];
        return LinkReview(cycle, date, key: key);
      case 'decision':
        final id = u.queryParameters['id'] ?? '';
        return id.isEmpty ? null : LinkDecision(id);
      case 'quick':
        return const LinkQuick();
      case 'plan' || 'today':
        final period = what.toLowerCase() == 'today' ? 'day' : (u.queryParameters['period'] ?? 'week');
        if (!const ['day', 'week', 'month'].contains(period)) return null;
        return LinkPlan(period, parseDay(u.queryParameters['date'] ?? '') ?? DateTime.now());
      case 'goal':
        final id = u.queryParameters['id'] ?? '';
        return id.isEmpty ? null : LinkGoal(id);
    }
    return null;
  }
}

class LinkReview extends AppLink {
  const LinkReview(this.cycle, this.date, {this.key});

  final String cycle;
  final DateTime date;
  final String? key;
}

class LinkDecision extends AppLink {
  const LinkDecision(this.id);

  final String id;
}

class LinkQuick extends AppLink {
  const LinkQuick();
}

class LinkPlan extends AppLink {
  const LinkPlan(this.period, this.date);

  final String period;
  final DateTime date;
}

class LinkGoal extends AppLink {
  const LinkGoal(this.id);

  final String id;
}

/// 一次联动检查的结果。
class LinkHubResult {
  int activities = 0;
  int notes = 0;
  int inbox = 0;
  int failed = 0;
  int ownWritten = 0;

  bool get changed => activities + notes + inbox > 0;

  @override
  String toString() => '活动 $activities 条，附注 $notes 条，收件箱 $inbox 条，失败 $failed 条，写出 $ownWritten 个月';
}

/// LinkHub 联动（见 docs/LINKAGE.md）：读各软件的活动记录、处理发给 ReviewMe 的收件箱条目、写自己的活动记录。
class LinkHub {
  LinkHub(this.settings, this.repo, {required this.defaultDir, this.appVersion = ''});

  final LocalSettings settings;
  final Repo repo;
  final String defaultDir;
  final String appVersion;

  static const app = 'reviewme';
  static const accepts = ['review_note', 'signal', 'decision', 'task'];

  Map<String, dynamic> get _cfg => settings.section('linkhub');

  /// 手机上看不到联动目录，默认关；电脑上默认开。
  bool get enabled =>
      _cfg.containsKey('enabled') ? _cfg['enabled'] == true : !Platform.isAndroid && defaultDir.isNotEmpty;
  String get dir => asStr(_cfg['dir']).isEmpty ? defaultDir : asStr(_cfg['dir']);
  String lastStatus = '';
  DateTime? lastRun;

  void save(Map<String, dynamic> changes) => settings.setSection('linkhub', {..._cfg, ...changes});

  static void writeJsonAtomic(String path, Object json) {
    final f = File(path);
    f.parent.createSync(recursive: true);
    final tmp = File('$path.tmp');
    tmp.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(json), flush: true);
    if (f.existsSync()) {
      try {
        tmp.renameSync(path);
        return;
      } catch (_) {
        f.deleteSync();
      }
    }
    tmp.renameSync(path);
  }

  /// 检查一次：登记、读活动、处理收件箱、写自己的活动。
  LinkHubResult run({DateTime? now}) {
    final res = LinkHubResult();
    if (!enabled || dir.isEmpty) return res;
    final t = now ?? DateTime.now();
    try {
      Directory(dir).createSync(recursive: true);
      _register(t);
      res.activities = _importActivities();
      _processInbox(res, t);
      res.ownWritten = writeOwnActivity(now: t);
      writePlan(now: t);
      lastStatus = '${fmtTime(t)} 检查完成：$res';
    } catch (e) {
      lastStatus = '${fmtTime(t)} 联动出错：$e';
    }
    lastRun = t;
    return res;
  }

  void _register(DateTime t) {
    final path = p.join(dir, 'apps', '$app.json');
    final f = File(path);
    if (f.existsSync()) {
      try {
        final m = asMap(jsonDecode(f.readAsStringSync()));
        // 一天写一次就够
        if (asStr(m['app_version']) == appVersion && asStr(m['updated']).startsWith(fmtDate(t))) return;
      } catch (_) {}
    }
    writeJsonAtomic(path, {
      'format': 'linkhub-app',
      'version': 1,
      'app': app,
      'name': 'ReviewMe',
      'app_version': appVersion,
      'scheme': 'reviewme',
      'updated': isoWithOffset(t),
      'accepts': accepts,
    });
  }

  // ───────────────────────── 读活动 ─────────────────────────

  int _importActivities() {
    final root = Directory(p.join(dir, 'activity'));
    if (!root.existsSync()) return 0;
    final seen = asMap(_cfg['seen']);
    final next = <String, dynamic>{...seen};
    var n = 0;
    for (final appDir in root.listSync().whereType<Directory>()) {
      final appId = p.basename(appDir.path);
      if (appId == app) continue;
      for (final f in appDir.listSync().whereType<File>()) {
        final name = p.basename(f.path);
        if (!RegExp(r'^\d{4}-\d{2}\.json$').hasMatch(name)) continue;
        final rel = '$appId/$name';
        final stat = f.statSync();
        final mark = '${stat.modified.millisecondsSinceEpoch}:${stat.size}';
        if (seen[rel] == mark) continue;
        try {
          n += _importActivityFile(appId, f);
          next[rel] = mark;
        } catch (_) {
          // 文件正在写或格式不对：下次再试
        }
      }
    }
    save({'seen': next});
    return n;
  }

  int _importActivityFile(String appId, File f) {
    final m = asMap(jsonDecode(f.readAsStringSync()));
    if (m['format'] != 'linkhub-activity' || asInt(m['version']) != 1) return 0;
    final fileApp = asStr(m['app'], appId);
    var n = 0;
    repo.store.db.tx(() {
      for (final d in asMap(m['days']).entries) {
        if (parseDay(d.key) == null) continue;
        for (final raw in asList(d.value)) {
          final a = asMap(raw);
          final id = asStr(a['id']);
          if (id.isEmpty) continue;
          final eid = '$fileApp:$id';
          final fields = <String, Object?>{
            'app': fileApp,
            'day': d.key,
            'time': asStr(a['time']),
            'kind': asStr(a['kind']),
            'title': asStr(a['title']),
            'detail': asStr(a['detail']),
            'minutes': a['minutes'] == null ? 0.0 : asDouble(a['minutes']),
            'count': a['count'] == null ? 0 : asInt(a['count']),
            'link': asStr(a['link']),
            'refs': asList(a['refs']),
            'deleted': false,
          };
          final before = repo.store.lastSeq;
          repo.upsertActivity(eid, fields);
          if (repo.store.lastSeq != before) n++;
        }
      }
    });
    return n;
  }

  // ───────────────────────── 收件箱 ─────────────────────────

  void _processInbox(LinkHubResult res, DateTime t) {
    final box = Directory(p.join(dir, 'inbox', app));
    if (!box.existsSync()) return;
    final done = Directory(p.join(box.path, 'done'));
    final failed = Directory(p.join(box.path, 'failed'));
    final files = box.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      final name = p.basename(f.path);
      try {
        final m = asMap(jsonDecode(f.readAsStringSync()));
        final kind = handleItem(m);
        if (kind == 'review_note') {
          res.notes++;
        } else {
          res.inbox++;
        }
        done.createSync(recursive: true);
        _move(f, p.join(done.path, name));
      } on FormatException catch (e) {
        res.failed++;
        failed.createSync(recursive: true);
        _move(f, p.join(failed.path, name));
        File(p.join(failed.path, '${p.basenameWithoutExtension(name)}.error.txt')).writeAsStringSync(e.message);
      } on FileSystemException {
        // 别的软件还在写：下次再处理
      }
    }
    // done/ 里的条目保留 30 天
    if (done.existsSync()) {
      final cutoff = t.subtract(const Duration(days: 30));
      for (final f in done.listSync().whereType<File>()) {
        try {
          if (f.statSync().modified.isBefore(cutoff)) f.deleteSync();
        } catch (_) {}
      }
    }
  }

  static void _move(File f, String target) {
    final t = File(target);
    if (t.existsSync()) t.deleteSync();
    try {
      f.renameSync(target);
    } on FileSystemException {
      f.copySync(target);
      f.deleteSync();
    }
  }

  /// 处理一条收件箱条目，返回 kind。格式不对时抛 FormatException。
  String handleItem(Map<String, dynamic> m) {
    if (m['format'] != 'linkhub-item' || asInt(m['version']) != 1) {
      throw const FormatException('不是 linkhub-item v1 条目');
    }
    if (asStr(m['to']) != app) throw FormatException('条目是发给 ${m['to']} 的');
    final kind = asStr(m['kind']);
    final id = asStr(m['id']);
    if (id.isEmpty) throw const FormatException('缺少 id');
    final from = asStr(m['from']);
    final extra = asMap(m['extra']);
    final title = asStr(m['title']);
    final text = asStr(m['text']);
    final link = asStr(m['link']);
    switch (kind) {
      case 'review_note':
        final cycle = cycles.contains(asStr(extra['period'])) ? asStr(extra['period']) : 'day';
        final created = DateTime.tryParse(asStr(m['created']))?.toLocal();
        final date = parseDay(asStr(extra['date'])) ?? created ?? DateTime.now();
        final key = keyFor(cycle, date, repo.prefs.anchors);
        repo.addNote(id: 'lh-$from-$id', cycle: cycle, key: key, title: title, text: text, source: from, link: link);
      case 'signal' || 'decision' || 'task':
        repo.addInbox(
          id: 'lh-$from-$id',
          kind: kind,
          source: from,
          title: title,
          text: text,
          link: link,
          refs: asList(m['refs']),
          extra: extra,
          created: DateTime.tryParse(asStr(m['created']))?.millisecondsSinceEpoch,
        );
      default:
        throw FormatException('ReviewMe 不接收 $kind 条目');
    }
    return kind;
  }

  // ───────────────────────── 写自己的活动 ─────────────────────────

  /// 把提交过的复盘按提交日期写进 activity/reviewme/<月>.json。内容没变的月份不重写。返回写了几个月。
  int writeOwnActivity({DateTime? now}) {
    final byMonth = <String, Map<String, List<Map<String, dynamic>>>>{};
    for (final e in repo.listEntries(asc: true)) {
      final ts = e.updated > 0 ? e.updated : e.created;
      if (ts <= 0) continue;
      final t = fromMs(ts);
      final day = fmtDate(t);
      final month = day.substring(0, 7);
      final text = firstLine(_outputOf(e), max: 80);
      byMonth.putIfAbsent(month, () => {}).putIfAbsent(day, () => []).add({
        'id': 'review-${e.cycle}-${e.pkey}',
        'time': isoWithOffset(t),
        'kind': 'review',
        'title': '${periodLabel(e.cycle, e.pkey)}${text.isEmpty ? '' : '：$text'}',
        'detail': cycleNames[e.cycle],
        'period': e.cycle,
        'minutes': null,
        'count': 1,
        'refs': const [],
        'link': reviewLink(e.cycle, e.pkey),
      });
    }
    // 完成的计划项和习惯打卡（最近 13 个月）
    final pl = Planner(repo);
    final nowT = now ?? DateTime.now();
    final since = fmtDate(DateTime(nowT.year - 1, nowT.month - 1, 1));
    for (final tk in pl.doneBetween(since, fmtDate(nowT))) {
      if (parseDay(tk.doneOn) == null) continue;
      final goal = tk.goal.isEmpty ? null : pl.goal(tk.goal);
      byMonth.putIfAbsent(tk.doneOn.substring(0, 7), () => {}).putIfAbsent(tk.doneOn, () => []).add({
        'id': 'task-${tk.id}',
        'time': isoWithOffset(parseDay(tk.doneOn)!.add(const Duration(hours: 12))),
        'kind': 'task_done',
        'title': tk.title,
        'detail': goal?.title ?? '',
        'minutes': null,
        'count': 1,
        'refs': const [],
        'link': 'reviewme://plan?period=${tk.period}&date=${fmtDate(rangeOf(tk.period, tk.pkey).$1)}',
      });
    }
    final habits = {for (final h in pl.habits(includeArchived: true)) h.id: h};
    for (final r in repo.store.db.select(
      'SELECT habit, day, value FROM checkins WHERE deleted = 0 AND value > 0 AND day >= ? ORDER BY day',
      [since],
    )) {
      final h = habits[asStr(r['habit'])];
      final day = asStr(r['day']);
      if (h == null || parseDay(day) == null) continue;
      byMonth.putIfAbsent(day.substring(0, 7), () => {}).putIfAbsent(day, () => []).add({
        'id': 'habit-${h.id}-$day',
        'time': isoWithOffset(parseDay(day)!.add(const Duration(hours: 12))),
        'kind': 'habit',
        'title': h.name,
        'detail': h.isCount ? h.unit : '',
        'minutes': null,
        'count': h.isCount ? asDouble(r['value']).round() : 1,
        'refs': const [],
        'link': 'reviewme://plan?period=day&date=$day',
      });
    }
    final folder = p.join(dir, 'activity', app);
    final written = asMap(_cfg['own']);
    final next = <String, dynamic>{...written};
    var n = 0;
    for (final m in byMonth.entries) {
      final days = m.value;
      final sig = textHash(jsonEncode(days));
      final path = p.join(folder, '${m.key}.json');
      if (written[m.key] == sig && File(path).existsSync()) continue;
      writeJsonAtomic(path, {
        'format': 'linkhub-activity',
        'version': 1,
        'app': app,
        'month': m.key,
        'updated': isoWithOffset(now ?? DateTime.now()),
        'days': days,
      });
      next[m.key] = sig;
      n++;
    }
    if (n > 0) save({'own': next});
    return n;
  }

  /// 写 reviewme/plan.json：当前目标、本周计划和习惯，给别的软件显示。内容没变不重写。返回是否写了。
  bool writePlan({DateTime? now}) {
    final t = now ?? DateTime.now();
    final pl = Planner(repo);
    final today = fmtDate(t);
    final wk = pl.weekKey(t);
    final (ws, we) = rangeOf('week', wk);
    final items = pl.tasksFor('week', wk);
    final body = <String, dynamic>{
      'format': 'reviewme-plan',
      'version': 1,
      'today': today,
      'goals': [
        for (final g in pl.goals(includeClosed: false).where((g) => g.active))
          {
            'id': g.id,
            'title': g.title,
            'horizon': g.horizon,
            'area': g.area,
            'progress': double.parse(pl.goalProgress(g).toStringAsFixed(3)),
            'due': g.dueOn,
            'link': g.link,
          },
      ],
      'week': {
        'period': wk,
        'start': fmtDate(ws),
        'end': fmtDate(we),
        'done': items.where((x) => x.done).length,
        'total': items.length,
        'items': [
          for (final x in items)
            {
              'id': x.id,
              'title': x.title,
              'goal': x.goal.isEmpty ? '' : (pl.goal(x.goal)?.title ?? ''),
              'due': x.dueOn,
              'done': x.done,
              'today': x.day == today,
              'link': 'reviewme://plan?period=week&date=${fmtDate(ws)}',
            },
        ],
      },
      'habits': [
        for (final h in pl.habits())
          () {
            final st = pl.habitStats(h, t);
            return {
              'id': h.id,
              'name': h.name,
              'today': st.todayValue >= h.threshold,
              'week_count': st.weekCount,
              'week_target': h.weekTarget,
              'streak': st.streak,
            };
          }(),
      ],
    };
    final sig = textHash(jsonEncode(body));
    final path = p.join(dir, app, 'plan.json');
    if (_cfg['plan_sig'] == sig && File(path).existsSync()) return false;
    writeJsonAtomic(path, {...body, 'updated': isoWithOffset(t)});
    save({'plan_sig': sig});
    return true;
  }

  String _outputOf(Entry e) {
    final t = repo.template(e.templateId);
    if (t == null) return '';
    for (final q in t.outputs) {
      final v = asStr(e.answers[q.id]).trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  /// 别的软件登记过的信息（设置页显示）。
  List<Map<String, dynamic>> registeredApps() {
    final d = Directory(p.join(dir, 'apps'));
    if (!d.existsSync()) return const [];
    final out = <Map<String, dynamic>>[];
    for (final f in d.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
      try {
        final m = asMap(jsonDecode(f.readAsStringSync()));
        if (m['format'] == 'linkhub-app') out.add(m);
      } catch (_) {}
    }
    return out;
  }

  /// 测试用：随机 6 位。
  static String rand6() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final r = Random();
    return List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
  }
}
