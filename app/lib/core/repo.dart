import 'dart:convert';

import 'model.dart';
import 'periods.dart';
import 'store.dart';
import 'templates.dart';
import 'util.dart';

/// 同步的偏好（所有设备共用）：长周期起算年份、常用标签、海外入职日期、阈值等。
class Prefs {
  Prefs(this.m);

  final Map<String, dynamic> m;

  Map<String, int> get anchors {
    final a = asMap(m['anchors']);
    return {for (final c in defaultAnchors.keys) c: asInt(a[c], defaultAnchors[c]!)};
  }

  List<String> get presetTags => m.containsKey('preset_tags')
      ? [for (final t in asList(m['preset_tags'])) asStr(t)]
      : const ['MLP', '可微分模型', '博后申请', '副业', '健康', '学习', '人际'];
  String get overseasStart => asStr(m['overseas_start']);
  int get overseasTargetMonths => asInt(m['overseas_target_months'], 36);
  String get tenureTarget => asStr(m['tenure_target'], '2037-12-31');
  double get moodThreshold => asDouble(m['mood_threshold'], 4);
  int get moodDays => asInt(m['mood_days'], 14);
  double get sideShareLimit => asDouble(m['side_share_limit'], 0.10);
}

/// 复盘数据的读写（界面、统计、导出、联动都从这里取数据）。
class Repo {
  Repo(this.store);

  final NoteStore store;

  List<Map<String, Object?>> _q(String sql, [List<Object?> args = const []]) => [
    for (final r in store.db.select(sql, args)) Map<String, Object?>.from(r),
  ];

  int get _now => store.clock.nowMs();

  // ───────────────────────── 预置数据 ─────────────────────────

  /// 默认模板、初始信号和里程碑（每台设备都会写一遍，ID 固定，所以不会重复）。
  void seedDefaults() {
    if (store.db.meta('seeded') == '1') return;
    store.db.tx(() {
      for (final c in cycles) {
        store.seed(ET.template, 'tpl-$c-default', {
          'cycle': c,
          'version': 1,
          'questions': defaultQuestions(c),
          'note': '默认模板',
          'created': 0,
        });
      }
      final sigs = defaultSignals;
      for (var i = 0; i < sigs.length; i++) {
        final (name, desc, ifThen) = sigs[i];
        store.seed(ET.signal, 'sig-default-$i', {'name': name, 'description': desc, 'if_then': ifThen, 'sort': i});
      }
      final ms = defaultMilestones;
      for (var i = 0; i < ms.length; i++) {
        final (title, cat, due) = ms[i];
        store.seed(ET.milestone, 'ms-default-$i', {
          'title': title,
          'category': cat,
          'due_on': due,
          'status': '未开始',
          'notes': '',
          'created': 0,
        });
      }
    });
    store.db.setMeta('seeded', '1');
  }

  /// 导入旧版数据前，去掉本机预置的信号和里程碑（旧版里有用户自己改过的版本）。
  void dropSeededExtras() {
    for (final r in _q("SELECT id FROM signals WHERE id LIKE 'sig-default-%' AND deleted = 0")) {
      store.delete(ET.signal, asStr(r['id']));
    }
    for (final r in _q("SELECT id FROM milestones WHERE id LIKE 'ms-default-%' AND deleted = 0")) {
      store.delete(ET.milestone, asStr(r['id']));
    }
  }

  // ───────────────────────── 偏好 ─────────────────────────

  Prefs get prefs => Prefs(asMap(store.setting('prefs')));

  void savePrefs(Map<String, dynamic> changes) => store.setSetting('prefs', {...prefs.m, ...changes});

  // ───────────────────────── 模板 ─────────────────────────

  Template? template(String id) {
    if (id.isEmpty) return null;
    final r = store.rawRow(ET.template, id);
    return r == null ? null : Template.fromRow(r);
  }

  List<Template> templatesFor(String cycle) => [
    for (final r in _q('SELECT * FROM templates WHERE cycle = ? AND deleted = 0 ORDER BY created, version', [cycle]))
      Template.fromRow(r),
  ];

  /// 当前使用的模板：最后保存的版本。
  Template activeTemplate(String cycle) {
    final list = templatesFor(cycle);
    if (list.isNotEmpty) return list.last;
    return Template(
      id: 'tpl-$cycle-default',
      cycle: cycle,
      version: 1,
      questions: [for (final q in defaultQuestions(cycle)) Question(q)],
    );
  }

  /// 保存新版本，返回 ID。
  String saveTemplate(String cycle, List<Map<String, dynamic>> questions, {String note = ''}) {
    final maxV = templatesFor(cycle).fold<int>(0, (a, t) => t.version > a ? t.version : a);
    return store.create(ET.template, {
      'cycle': cycle,
      'version': maxV + 1,
      'questions': questions,
      'note': note,
      'created': _now,
    });
  }

  // ───────────────────────── 复盘记录 ─────────────────────────

  Entry? entry(String cycle, String key) => entryById('$cycle:$key');

  Entry? entryById(String id) {
    final r = store.rawRow(ET.entry, id);
    if (r == null || asBool(r['deleted'])) return null;
    return Entry.fromRow(r);
  }

  String saveEntry(
    String cycle,
    String key,
    Map<String, dynamic> answers,
    List<String> tags,
    String templateId, {
    int? created,
    int? updated,
    bool clearDraft = true,
  }) {
    final (s, e) = rangeOf(cycle, key);
    final id = '$cycle:$key';
    final ts = updated ?? _now;
    final old = store.rawRow(ET.entry, id);
    final clean = <String, dynamic>{
      for (final a in answers.entries)
        if (!_blank(a.value)) a.key: a.value,
    };
    final cleanTags = {for (final t in tags) t.trim()}.where((t) => t.isNotEmpty).toList()..sort();
    store.db.tx(() {
      final fields = <String, Object?>{
        'cycle': cycle,
        'pkey': key,
        'start': fmtDate(s),
        'end': fmtDate(e),
        'template': templateId,
        'answers': clean,
        'tags': cleanTags,
        'updated': ts,
        'deleted': false,
        if (old == null || asBool(old['deleted']) || asInt(old['created']) == 0) 'created': created ?? ts,
      };
      store.upsert(ET.entry, id, fields);
      if (clearDraft && store.rawRow(ET.draft, id) != null) store.update(ET.draft, id, {'deleted': true});
    });
    return id;
  }

  static bool _blank(Object? v) => v == null || (v is String && v.trim().isEmpty);

  void deleteEntry(String id) => store.delete(ET.entry, id);

  List<Entry> listEntries({
    String? cycle,
    String? start,
    String? end,
    String? tag,
    String? text,
    bool asc = false,
    int? limit,
  }) {
    final where = ['deleted = 0'];
    final args = <Object?>[];
    if (cycle != null) {
      where.add('cycle = ?');
      args.add(cycle);
    }
    if (start != null) {
      where.add('"end" >= ?');
      args.add(start);
    }
    if (end != null) {
      where.add('start <= ?');
      args.add(end);
    }
    var rows = _q(
      'SELECT * FROM entries WHERE ${where.join(' AND ')} ORDER BY start ${asc ? 'ASC' : 'DESC'}, cycle',
      args,
    );
    var list = rows.map(Entry.fromRow).toList();
    if (tag != null && tag.isNotEmpty) list = list.where((e) => e.tags.contains(tag)).toList();
    final t = text?.trim().toLowerCase() ?? '';
    if (t.isNotEmpty) {
      list = list.where((e) {
        if (e.tags.any((x) => x.toLowerCase().contains(t))) return true;
        return jsonEncode(e.answers).toLowerCase().contains(t);
      }).toList();
    }
    if (limit != null && list.length > limit) list = list.sublist(0, limit);
    return list;
  }

  /// 期间键 → submitted / draft。用于日历着色。
  Map<String, String> periodStatus(String cycle, String start, String end) {
    final out = <String, String>{};
    for (final r in _q('SELECT pkey FROM entries WHERE cycle = ? AND deleted = 0 AND "end" >= ? AND start <= ?', [
      cycle,
      start,
      end,
    ])) {
      out[asStr(r['pkey'])] = 'submitted';
    }
    for (final r in _q('SELECT pkey FROM drafts WHERE cycle = ? AND deleted = 0', [cycle])) {
      final k = asStr(r['pkey']);
      if (out.containsKey(k)) continue;
      try {
        final (s, e) = rangeOf(cycle, k);
        if (fmtDate(e).compareTo(start) >= 0 && fmtDate(s).compareTo(end) <= 0) out[k] = 'draft';
      } catch (_) {}
    }
    return out;
  }

  /// 某道题在一段时间内各期的答案：期间键 → 值。
  Map<String, Object?> answerValues(String cycle, String qid, String start, String end) {
    final out = <String, Object?>{};
    for (final e in listEntries(cycle: cycle, start: start, end: end)) {
      if (e.answers.containsKey(qid)) out[e.pkey] = e.answers[qid];
    }
    return out;
  }

  List<String> allTags() {
    final counts = <String, int>{};
    for (final r in _q('SELECT tags FROM entries WHERE deleted = 0')) {
      final v = asStr(r['tags']);
      if (v.isEmpty) continue;
      try {
        for (final t in asList(jsonDecode(v))) {
          counts[asStr(t)] = (counts[asStr(t)] ?? 0) + 1;
        }
      } catch (_) {}
    }
    final list = counts.keys.toList()
      ..sort((a, b) {
        final c = counts[b]!.compareTo(counts[a]!);
        return c != 0 ? c : a.compareTo(b);
      });
    return list;
  }

  String? firstEntryDate(String cycle) {
    final r = _q('SELECT MIN(start) AS s FROM entries WHERE cycle = ? AND deleted = 0', [cycle]);
    final s = asStr(r.first['s']);
    return s.isEmpty ? null : s;
  }

  int entryCount() => asInt(_q('SELECT COUNT(*) AS n FROM entries WHERE deleted = 0').first['n']);

  // ───────────────────────── 草稿 ─────────────────────────

  Draft? draft(String cycle, String key) {
    final r = store.rawRow(ET.draft, '$cycle:$key');
    if (r == null || asBool(r['deleted'])) return null;
    return Draft.fromRow(r);
  }

  void saveDraft(String cycle, String key, Map<String, dynamic> answers, List<String> tags, String templateId) {
    store.upsert(ET.draft, '$cycle:$key', {
      'cycle': cycle,
      'pkey': key,
      'template': templateId,
      'answers': answers,
      'tags': tags,
      'updated': _now,
      'deleted': false,
    });
  }

  void deleteDraft(String cycle, String key) {
    if (draft(cycle, key) != null) store.update(ET.draft, '$cycle:$key', {'deleted': true});
  }

  // ───────────────────────── 决定 ─────────────────────────

  List<Decision> decisions() => [
    for (final r in _q('SELECT * FROM decisions WHERE deleted = 0 ORDER BY made_on DESC, created DESC'))
      Decision.fromRow(r),
  ];

  Decision? decision(String id) {
    final r = store.rawRow(ET.decision, id);
    if (r == null || asBool(r['deleted'])) return null;
    return Decision.fromRow(r);
  }

  String saveDecision(Decision d) {
    if (d.id.isEmpty) {
      return store.create(ET.decision, {...d.toFields(), 'created': d.created > 0 ? d.created : _now});
    }
    store.update(ET.decision, d.id, d.toFields());
    return d.id;
  }

  void deleteDecision(String id) => store.delete(ET.decision, id);

  List<Decision> decisionsDue(String today) =>
      decisions().where((d) => d.reviewOn.isNotEmpty && d.reviewOn.compareTo(today) <= 0 && !d.reviewed).toList()
        ..sort((a, b) => a.reviewOn.compareTo(b.reviewOn));

  // ───────────────────────── 里程碑 ─────────────────────────

  List<Milestone> milestones() {
    final list = [for (final r in _q('SELECT * FROM milestones WHERE deleted = 0')) Milestone.fromRow(r)];
    list.sort((a, b) {
      if (a.dueOn.isEmpty != b.dueOn.isEmpty) return a.dueOn.isEmpty ? 1 : -1;
      final c = a.dueOn.compareTo(b.dueOn);
      return c != 0 ? c : a.created.compareTo(b.created);
    });
    return list;
  }

  String saveMilestone(Milestone m) {
    if (m.id.isEmpty) return store.create(ET.milestone, {...m.toFields(), 'created': _now});
    store.update(ET.milestone, m.id, m.toFields());
    return m.id;
  }

  void deleteMilestone(String id) => store.delete(ET.milestone, id);

  // ───────────────────────── 信号 ─────────────────────────

  List<Signal> signals() => [
    for (final r in _q(
      'SELECT s.*, (SELECT COUNT(*) FROM observations o WHERE o.signal = s.id AND o.deleted = 0) AS n '
      'FROM signals s WHERE s.deleted = 0 ORDER BY s.sort, s.id',
    ))
      Signal.fromRow(r),
  ];

  String saveSignal(Signal s) {
    final fields = {'name': s.name, 'description': s.description, 'if_then': s.ifThen};
    if (s.id.isEmpty) {
      final maxSort = signals().fold<double>(0, (a, x) => x.sort > a ? x.sort : a);
      return store.create(ET.signal, {...fields, 'sort': maxSort + 1});
    }
    store.update(ET.signal, s.id, fields);
    return s.id;
  }

  void deleteSignal(String id) => store.delete(ET.signal, id);

  String? signalIdByName(String name) {
    final n = name.trim();
    if (n.isEmpty) return null;
    for (final s in signals()) {
      if (s.name == n) return s.id;
    }
    for (final s in signals()) {
      if (s.name.contains(n) || n.contains(s.name)) return s.id;
    }
    return null;
  }

  List<Observation> observations({String? signalId, String? start, String? end}) {
    final where = ['o.deleted = 0'];
    final args = <Object?>[];
    if (signalId != null) {
      where.add('o.signal = ?');
      args.add(signalId);
    }
    if (start != null) {
      where.add('o.observed_on >= ?');
      args.add(start);
    }
    if (end != null) {
      where.add('o.observed_on <= ?');
      args.add(end);
    }
    return [
      for (final r in _q(
        'SELECT o.*, s.name AS signal_name FROM observations o LEFT JOIN signals s ON s.id = o.signal '
        'WHERE ${where.join(' AND ')} ORDER BY o.observed_on DESC, o.created DESC',
        args,
      ))
        Observation.fromRow(r),
    ];
  }

  String addObservation(Observation o) => store.create(ET.obs, {
    'signal': o.signalId,
    'observed_on': o.observedOn,
    'observation': o.observation,
    'direction': o.direction,
    'strength': o.strength,
    'source': o.source,
    'created': o.created > 0 ? o.created : _now,
  });

  void updateObservation(Observation o) => store.update(ET.obs, o.id, {
    'signal': o.signalId,
    'observed_on': o.observedOn,
    'observation': o.observation,
    'direction': o.direction,
    'strength': o.strength,
  });

  void deleteObservation(String id) => store.delete(ET.obs, id);

  // ───────────────────────── AI 摘要 ─────────────────────────

  String addAiNote({
    required String scope,
    required String periodLabel,
    required String provider,
    required String model,
    required String content,
    int? created,
  }) => store.create(ET.aiNote, {
    'created': created ?? _now,
    'scope': scope,
    'period_label': periodLabel,
    'provider': provider,
    'model': model,
    'content': content,
  });

  List<AiNote> aiNotes({String? periodLabel}) => [
    for (final r
        in periodLabel == null
            ? _q('SELECT * FROM ai_notes WHERE deleted = 0 ORDER BY created DESC')
            : _q('SELECT * FROM ai_notes WHERE deleted = 0 AND period_label = ? ORDER BY created DESC', [periodLabel]))
      AiNote.fromRow(r),
  ];

  void deleteAiNote(String id) => store.delete(ET.aiNote, id);

  // ───────────────────────── 附注、收件箱、活动 ─────────────────────────

  String addNote({
    required String cycle,
    required String key,
    required String title,
    required String text,
    String source = '',
    String link = '',
    String? id,
  }) {
    final nid = id ?? store.newId();
    store.upsert(ET.note, nid, {
      'cycle': cycle,
      'pkey': key,
      'title': title,
      'text': text,
      'source': source,
      'link': link,
      'created': _now,
      'deleted': false,
    });
    return nid;
  }

  /// 落在 [start, end] 里的附注（日附注按日期，其他周期按期间开始日期）。
  List<PeriodNote> notesFor(String cycle, String key) => [
    for (final r in _q('SELECT * FROM notes WHERE deleted = 0 AND cycle = ? AND pkey = ? ORDER BY created', [
      cycle,
      key,
    ]))
      PeriodNote.fromRow(r),
  ];

  List<PeriodNote> dayNotesBetween(String start, String end) => [
    for (final r in _q(
      "SELECT * FROM notes WHERE deleted = 0 AND cycle = 'day' AND pkey >= ? AND pkey <= ? ORDER BY pkey, created",
      [start, end],
    ))
      PeriodNote.fromRow(r),
  ];

  void deleteNote(String id) => store.delete(ET.note, id);

  List<InboxItem> inbox({bool pendingOnly = true}) => [
    for (final r in _q(
      'SELECT * FROM inbox WHERE deleted = 0 ${pendingOnly ? "AND status = 'pending'" : ''} ORDER BY created DESC',
    ))
      InboxItem.fromRow(r),
  ];

  int get inboxCount =>
      asInt(_q("SELECT COUNT(*) AS n FROM inbox WHERE deleted = 0 AND status = 'pending'").first['n']);

  String addInbox({
    required String id,
    required String kind,
    required String source,
    required String title,
    required String text,
    String link = '',
    List<dynamic> refs = const [],
    Map<String, dynamic> extra = const {},
    int? created,
  }) {
    if (store.rawRow(ET.inbox, id) != null) return id;
    return store.create(ET.inbox, {
      'kind': kind,
      'source': source,
      'title': title,
      'text': text,
      'link': link,
      'refs': refs,
      'extra': extra,
      'created': created ?? _now,
      'status': 'pending',
    }, id: id);
  }

  void setInboxStatus(String id, String status) => store.update(ET.inbox, id, {'status': status});

  /// 导入一条外部活动（字段没变就不写）。
  void upsertActivity(String id, Map<String, Object?> fields) => store.upsert(ET.activity, id, fields);

  List<Activity> activities(String start, String end, {String? app}) => [
    for (final r in _q(
      'SELECT * FROM activities WHERE deleted = 0 AND day >= ? AND day <= ? ${app == null ? '' : 'AND app = ?'} '
      'ORDER BY day, time',
      [start, end, ?app],
    ))
      Activity.fromRow(r),
  ];
}
