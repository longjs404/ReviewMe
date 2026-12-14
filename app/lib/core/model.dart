import 'dart:convert';

import 'util.dart';

/// 实体类型。
abstract final class ET {
  static const template = 'template';
  static const entry = 'entry';
  static const draft = 'draft';
  static const decision = 'decision';
  static const milestone = 'milestone';
  static const signal = 'signal';
  static const obs = 'obs';
  static const aiNote = 'ai_note';
  static const note = 'note';
  static const inbox = 'inbox';
  static const activity = 'activity';
  static const setting = 'setting';
  static const goal = 'goal';
  static const task = 'task';
  static const habit = 'habit';
  static const checkin = 'checkin';
}

/// 字段类型。`mvr` 是长文本：保留每个版本，两台设备同时修改时能看到两个版本。
enum FT { text, int, real, bool, json, mvr }

class EntitySpec {
  const EntitySpec(this.type, this.table, this.fields);

  final String type;
  final String table;
  final Map<String, FT> fields;

  bool isMvr(String f) => fields[f] == FT.mvr;
}

/// 所有实体的字段。改动（op）只记录字段的新值；表结构由这里生成，加字段时老数据自动兼容。
const specs = <String, EntitySpec>{
  // 题目模板：每次保存生成一个新版本（新实体），已提交的记录仍按填写时的版本显示
  ET.template: EntitySpec(ET.template, 'templates', {
    'cycle': FT.text,
    'version': FT.int,
    'questions': FT.json,
    'note': FT.text,
    'created': FT.int,
    'deleted': FT.bool,
  }),
  // 已提交的复盘。ID 固定为 周期:期间键，两台设备提交同一期会合并成一条
  ET.entry: EntitySpec(ET.entry, 'entries', {
    'cycle': FT.text,
    'pkey': FT.text,
    'start': FT.text,
    'end': FT.text,
    'template': FT.text,
    'answers': FT.json,
    'tags': FT.json,
    'created': FT.int,
    'updated': FT.int,
    'deleted': FT.bool,
  }),
  // 草稿（同步，手机上开头、电脑上写完）
  ET.draft: EntitySpec(ET.draft, 'drafts', {
    'cycle': FT.text,
    'pkey': FT.text,
    'template': FT.text,
    'answers': FT.json,
    'tags': FT.json,
    'updated': FT.int,
    'deleted': FT.bool,
  }),
  ET.decision: EntitySpec(ET.decision, 'decisions', {
    'made_on': FT.text,
    'title': FT.text,
    'context': FT.mvr,
    'reasoning': FT.mvr,
    'expected': FT.mvr,
    'confidence': FT.int, // 0–100，-1 表示没填
    'review_on': FT.text,
    'outcome': FT.mvr,
    'result': FT.text, // '' 待回看；1 应验；0.5 部分应验；0 未应验
    'reviewed_on': FT.text,
    'tags': FT.text,
    'created': FT.int,
    'deleted': FT.bool,
  }),
  ET.milestone: EntitySpec(ET.milestone, 'milestones', {
    'title': FT.text,
    'category': FT.text,
    'due_on': FT.text,
    'status': FT.text,
    'notes': FT.mvr,
    'completed_on': FT.text,
    'created': FT.int,
    'deleted': FT.bool,
  }),
  ET.signal: EntitySpec(ET.signal, 'signals', {
    'name': FT.text,
    'description': FT.text,
    'if_then': FT.text,
    'sort': FT.real,
    'deleted': FT.bool,
  }),
  ET.obs: EntitySpec(ET.obs, 'observations', {
    'signal': FT.text,
    'observed_on': FT.text,
    'observation': FT.mvr,
    'direction': FT.text,
    'strength': FT.int,
    'source': FT.text,
    'created': FT.int,
    'deleted': FT.bool,
  }),
  ET.aiNote: EntitySpec(ET.aiNote, 'ai_notes', {
    'created': FT.int,
    'scope': FT.text,
    'period_label': FT.text,
    'provider': FT.text,
    'model': FT.text,
    'content': FT.text,
    'deleted': FT.bool,
  }),
  // 附注：别的软件发来的、记入某一期复盘的一条内容（LinkHub review_note）
  ET.note: EntitySpec(ET.note, 'notes', {
    'cycle': FT.text,
    'pkey': FT.text,
    'title': FT.text,
    'text': FT.text,
    'source': FT.text,
    'link': FT.text,
    'created': FT.int,
    'deleted': FT.bool,
  }),
  // 收件箱：别的软件发来、等用户确认的信号观察和决定草稿
  ET.inbox: EntitySpec(ET.inbox, 'inbox', {
    'kind': FT.text,
    'source': FT.text,
    'title': FT.text,
    'text': FT.text,
    'link': FT.text,
    'refs': FT.json,
    'extra': FT.json,
    'created': FT.int,
    'status': FT.text, // pending / accepted / dismissed
    'deleted': FT.bool,
  }),
  // 别的软件的活动记录（电脑端从联动目录导入，随同步到手机）
  ET.activity: EntitySpec(ET.activity, 'activities', {
    'app': FT.text,
    'day': FT.text,
    'time': FT.text,
    'kind': FT.text,
    'title': FT.text,
    'detail': FT.text,
    'minutes': FT.real,
    'count': FT.int,
    'link': FT.text,
    'refs': FT.json,
    'deleted': FT.bool,
  }),
  ET.setting: EntitySpec(ET.setting, 'settings_synced', {'value': FT.json}),
  // 目标：从十年到一周逐级拆解。进度可以按数值（current/target）、子目标、计划项或手填
  ET.goal: EntitySpec(ET.goal, 'goals', {
    'title': FT.text,
    'horizon': FT.text, // 10y 5y 3y year month week
    'parent': FT.text,
    'area': FT.text,
    'why': FT.mvr,
    'measure': FT.text, // 单位，例如“篇”
    'target': FT.real,
    'current': FT.real,
    'progress': FT.real, // 手填进度 0–1（没有数值、子目标和计划项时用）
    'start_on': FT.text,
    'due_on': FT.text,
    'status': FT.text, // active done paused dropped
    'done_on': FT.text,
    'sort': FT.real,
    'created': FT.int,
    'deleted': FT.bool,
  }),
  // 计划项（待办）：属于某一周或某个月，可以排到某一天，可以挂在目标下
  ET.task: EntitySpec(ET.task, 'tasks', {
    'title': FT.text,
    'notes': FT.text,
    'goal': FT.text,
    'period': FT.text, // week month
    'pkey': FT.text,
    'day': FT.text, // 排到哪天做
    'due_on': FT.text,
    'important': FT.bool,
    'done': FT.bool,
    'done_on': FT.text,
    'carried': FT.int, // 从上一期顺延过几次
    'source': FT.text,
    'link': FT.text,
    'sort': FT.real,
    'created': FT.int,
    'deleted': FT.bool,
  }),
  // 习惯：每天打卡（勾选或计数），每周目标天数
  ET.habit: EntitySpec(ET.habit, 'habits', {
    'name': FT.text,
    'goal': FT.text,
    'kind': FT.text, // check count
    'unit': FT.text,
    'daily_target': FT.real,
    'week_target': FT.int,
    'remind': FT.text, // HH:MM，空为不提醒
    'sort': FT.real,
    'archived': FT.bool,
    'created': FT.int,
    'deleted': FT.bool,
  }),
  // 打卡：ID 固定为 习惯ID:日期，两台设备打同一天会合并
  ET.checkin: EntitySpec(ET.checkin, 'checkins', {
    'habit': FT.text,
    'day': FT.text,
    'value': FT.real,
    'note': FT.text,
    'deleted': FT.bool,
  }),
};

Object? _json(Object? v) {
  if (v is! String || v.isEmpty) return null;
  try {
    return jsonDecode(v);
  } catch (_) {
    return null;
  }
}

/// 一道题。
class Question {
  Question(this.m);

  final Map<String, dynamic> m;

  String get id => asStr(m['id']);
  String get label => asStr(m['label']);
  String get type => asStr(m['type'], 'text');
  bool get required => m['required'] == true;
  bool get isOutput => m['role'] == 'output';
  String get help => asStr(m['help']);
  List<String> get options => [for (final o in asList(m['options'])) asStr(o)];
  List<String> get categories => [for (final o in asList(m['categories'])) asStr(o)];
  String get sourceQid => asStr(m['source_qid']);
  String get suffix => asStr(m['suffix']);
}

class Template {
  Template({
    required this.id,
    required this.cycle,
    required this.version,
    required this.questions,
    this.note = '',
    this.created = 0,
  });

  factory Template.fromRow(Map<String, Object?> r) => Template(
    id: asStr(r['id']),
    cycle: asStr(r['cycle']),
    version: asInt(r['version']),
    questions: [for (final q in asList(_json(r['questions']))) Question(asMap(q))],
    note: asStr(r['note']),
    created: asInt(r['created']),
  );

  final String id;
  final String cycle;
  final int version;
  final List<Question> questions;
  final String note;
  final int created;

  List<Question> get outputs => questions.where((q) => q.isOutput).toList();

  Question? question(String id) {
    for (final q in questions) {
      if (q.id == id) return q;
    }
    return null;
  }
}

class Entry {
  Entry({
    required this.id,
    required this.cycle,
    required this.pkey,
    required this.start,
    required this.end,
    required this.templateId,
    required this.answers,
    required this.tags,
    required this.created,
    required this.updated,
  });

  factory Entry.fromRow(Map<String, Object?> r) => Entry(
    id: asStr(r['id']),
    cycle: asStr(r['cycle']),
    pkey: asStr(r['pkey']),
    start: asStr(r['start']),
    end: asStr(r['end']),
    templateId: asStr(r['template']),
    answers: asMap(_json(r['answers'])),
    tags: [for (final t in asList(_json(r['tags']))) asStr(t)],
    created: asInt(r['created']),
    updated: asInt(r['updated']),
  );

  final String id;
  final String cycle;
  final String pkey;
  final String start;
  final String end;
  final String templateId;
  final Map<String, dynamic> answers;
  final List<String> tags;
  final int created;
  final int updated;
}

class Draft {
  Draft({
    required this.cycle,
    required this.pkey,
    required this.templateId,
    required this.answers,
    required this.tags,
    required this.updated,
  });

  factory Draft.fromRow(Map<String, Object?> r) => Draft(
    cycle: asStr(r['cycle']),
    pkey: asStr(r['pkey']),
    templateId: asStr(r['template']),
    answers: asMap(_json(r['answers'])),
    tags: [for (final t in asList(_json(r['tags']))) asStr(t)],
    updated: asInt(r['updated']),
  );

  final String cycle;
  final String pkey;
  final String templateId;
  final Map<String, dynamic> answers;
  final List<String> tags;
  final int updated;
}

class Decision {
  Decision({
    this.id = '',
    this.madeOn = '',
    this.title = '',
    this.context = '',
    this.reasoning = '',
    this.expected = '',
    this.confidence,
    this.reviewOn = '',
    this.outcome = '',
    this.result,
    this.reviewedOn = '',
    this.tags = '',
    this.created = 0,
  });

  factory Decision.fromRow(Map<String, Object?> r) {
    final c = asInt(r['confidence'], -1);
    final res = asStr(r['result']);
    return Decision(
      id: asStr(r['id']),
      madeOn: asStr(r['made_on']),
      title: asStr(r['title']),
      context: asStr(r['context']),
      reasoning: asStr(r['reasoning']),
      expected: asStr(r['expected']),
      confidence: c < 0 ? null : c,
      reviewOn: asStr(r['review_on']),
      outcome: asStr(r['outcome']),
      result: res.isEmpty ? null : double.tryParse(res),
      reviewedOn: asStr(r['reviewed_on']),
      tags: asStr(r['tags']),
      created: asInt(r['created']),
    );
  }

  String id;
  String madeOn;
  String title;
  String context;
  String reasoning;
  String expected;
  int? confidence;
  String reviewOn;
  String outcome;
  double? result;
  String reviewedOn;
  String tags;
  int created;

  Map<String, Object?> toFields() => {
    'made_on': madeOn,
    'title': title,
    'context': context,
    'reasoning': reasoning,
    'expected': expected,
    'confidence': confidence ?? -1,
    'review_on': reviewOn,
    'outcome': outcome,
    'result': result == null ? '' : fmtNum(result!),
    'reviewed_on': reviewedOn,
    'tags': tags,
  };

  bool get reviewed => result != null;

  String get resultText {
    final r = result;
    if (r == null) return '待回看';
    return r >= 0.99 ? '应验' : (r > 0 ? '部分应验' : '未应验');
  }
}

const milestoneStatuses = ['未开始', '进行中', '已完成', '已放弃'];

class Milestone {
  Milestone({
    this.id = '',
    this.title = '',
    this.category = '',
    this.dueOn = '',
    this.status = '未开始',
    this.notes = '',
    this.completedOn = '',
    this.created = 0,
  });

  factory Milestone.fromRow(Map<String, Object?> r) => Milestone(
    id: asStr(r['id']),
    title: asStr(r['title']),
    category: asStr(r['category']),
    dueOn: asStr(r['due_on']),
    status: asStr(r['status'], '未开始'),
    notes: asStr(r['notes']),
    completedOn: asStr(r['completed_on']),
    created: asInt(r['created']),
  );

  String id;
  String title;
  String category;
  String dueOn;
  String status;
  String notes;
  String completedOn;
  int created;

  bool get open => status != '已完成' && status != '已放弃';

  Map<String, Object?> toFields() => {
    'title': title,
    'category': category,
    'due_on': dueOn,
    'status': status,
    'notes': notes,
    'completed_on': completedOn,
  };
}

const signalDirections = ['利好', '中性', '利空'];

class Signal {
  Signal({this.id = '', this.name = '', this.description = '', this.ifThen = '', this.sort = 0, this.obsCount = 0});

  factory Signal.fromRow(Map<String, Object?> r) => Signal(
    id: asStr(r['id']),
    name: asStr(r['name']),
    description: asStr(r['description']),
    ifThen: asStr(r['if_then']),
    sort: asDouble(r['sort']),
    obsCount: asInt(r['n']),
  );

  String id;
  String name;
  String description;
  String ifThen;
  double sort;
  int obsCount;
}

class Observation {
  Observation({
    this.id = '',
    this.signalId = '',
    this.signalName = '',
    this.observedOn = '',
    this.observation = '',
    this.direction = '中性',
    this.strength = 2,
    this.source = '',
    this.created = 0,
  });

  factory Observation.fromRow(Map<String, Object?> r) => Observation(
    id: asStr(r['id']),
    signalId: asStr(r['signal']),
    signalName: asStr(r['signal_name']),
    observedOn: asStr(r['observed_on']),
    observation: asStr(r['observation']),
    direction: asStr(r['direction'], '中性'),
    strength: asInt(r['strength'], 2),
    source: asStr(r['source']),
    created: asInt(r['created']),
  );

  String id;
  String signalId;
  String signalName;
  String observedOn;
  String observation;
  String direction;
  int strength;
  String source;
  int created;
}

class AiNote {
  AiNote({
    required this.id,
    required this.created,
    required this.scope,
    required this.periodLabel,
    required this.provider,
    required this.model,
    required this.content,
  });

  factory AiNote.fromRow(Map<String, Object?> r) => AiNote(
    id: asStr(r['id']),
    created: asInt(r['created']),
    scope: asStr(r['scope']),
    periodLabel: asStr(r['period_label']),
    provider: asStr(r['provider']),
    model: asStr(r['model']),
    content: asStr(r['content']),
  );

  final String id;
  final int created;
  final String scope;
  final String periodLabel;
  final String provider;
  final String model;
  final String content;
}

class PeriodNote {
  PeriodNote({
    required this.id,
    required this.cycle,
    required this.pkey,
    required this.title,
    required this.text,
    required this.source,
    required this.link,
    required this.created,
  });

  factory PeriodNote.fromRow(Map<String, Object?> r) => PeriodNote(
    id: asStr(r['id']),
    cycle: asStr(r['cycle']),
    pkey: asStr(r['pkey']),
    title: asStr(r['title']),
    text: asStr(r['text']),
    source: asStr(r['source']),
    link: asStr(r['link']),
    created: asInt(r['created']),
  );

  final String id;
  final String cycle;
  final String pkey;
  final String title;
  final String text;
  final String source;
  final String link;
  final int created;
}

class InboxItem {
  InboxItem({
    required this.id,
    required this.kind,
    required this.source,
    required this.title,
    required this.text,
    required this.link,
    required this.refs,
    required this.extra,
    required this.created,
    required this.status,
  });

  factory InboxItem.fromRow(Map<String, Object?> r) => InboxItem(
    id: asStr(r['id']),
    kind: asStr(r['kind']),
    source: asStr(r['source']),
    title: asStr(r['title']),
    text: asStr(r['text']),
    link: asStr(r['link']),
    refs: asList(_json(r['refs'])),
    extra: asMap(_json(r['extra'])),
    created: asInt(r['created']),
    status: asStr(r['status'], 'pending'),
  );

  final String id;
  final String kind;
  final String source;
  final String title;
  final String text;
  final String link;
  final List<dynamic> refs;
  final Map<String, dynamic> extra;
  final int created;
  final String status;
}

class Activity {
  Activity({
    required this.id,
    required this.app,
    required this.day,
    required this.time,
    required this.kind,
    required this.title,
    required this.detail,
    required this.minutes,
    required this.count,
    required this.link,
    required this.refs,
  });

  factory Activity.fromRow(Map<String, Object?> r) => Activity(
    id: asStr(r['id']),
    app: asStr(r['app']),
    day: asStr(r['day']),
    time: asStr(r['time']),
    kind: asStr(r['kind']),
    title: asStr(r['title']),
    detail: asStr(r['detail']),
    minutes: asDouble(r['minutes']),
    count: asInt(r['count']),
    link: asStr(r['link']),
    refs: asList(_json(r['refs'])),
  );

  final String id;
  final String app;
  final String day;
  final String time;
  final String kind;
  final String title;
  final String detail;
  final double minutes;
  final int count;
  final String link;
  final List<dynamic> refs;
}

/// 数字显示：整数不带小数点。
String fmtNum(num x) {
  if (x == x.roundToDouble()) return x.toInt().toString();
  var s = x.toStringAsFixed(2);
  s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  return s;
}

/// 长文本字段的一个版本（两台设备同时修改时并存）。
class TextVersion {
  const TextVersion({
    required this.op,
    required this.hlc,
    required this.hash,
    required this.parents,
    required this.value,
    required this.device,
  });

  final String op;
  final String hlc;
  final String hash;
  final List<String> parents;
  final String value;
  final String device;

  DateTime get time => fromMs(int.tryParse(hlc.split('-').first) ?? 0);
}
