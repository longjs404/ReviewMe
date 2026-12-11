import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'model.dart';
import 'periods.dart';
import 'repo.dart';
import 'templates.dart';
import 'util.dart';

/// 导入 1.0 版（Python 复盘工具）的数据库 review.db。
///
/// 复盘记录按“周期:期间键”对应，重复导入只会覆盖成同样的内容；决定、里程碑、信号等按旧 ID 对应。
class LegacyImportResult {
  int templates = 0;
  int entries = 0;
  int drafts = 0;
  int decisions = 0;
  int milestones = 0;
  int signals = 0;
  int observations = 0;
  int aiNotes = 0;
  final List<String> warnings = [];

  String get summary =>
      '复盘记录 $entries 条、草稿 $drafts 份、模板版本 $templates 个、决定 $decisions 个、'
      '里程碑 $milestones 个、信号 $signals 条（观察 $observations 条）、AI 摘要 $aiNotes 条';
}

int _ms(Object? iso) {
  final s = asStr(iso).trim();
  if (s.isEmpty) return 0;
  try {
    return DateTime.parse(s).millisecondsSinceEpoch;
  } catch (_) {
    return 0;
  }
}

Object? _load(Object? s) {
  if (s == null) return null;
  try {
    return jsonDecode(asStr(s));
  } catch (_) {
    return s;
  }
}

/// 旧版的配置文件 config.json（Windows：%APPDATA%\ReviewTool\config.json）。
class LegacyConfig {
  LegacyConfig(this.m, this.path);

  final Map<String, dynamic> m;
  final String path;

  String get dataDir => asStr(m['data_dir']);
  String get dbName => asStr(m['db_name'], 'review.db');
  String get dbPath => dataDir.isEmpty ? '' : p.join(dataDir, dbName);

  static String? defaultConfigPath() {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData == null || appData.isEmpty) return null;
      return p.join(appData, 'ReviewTool', 'config.json');
    }
    final home = Platform.environment['HOME'];
    if (home == null) return null;
    if (Platform.isMacOS) return p.join(home, 'Library', 'Application Support', 'ReviewTool', 'config.json');
    return p.join(Platform.environment['XDG_CONFIG_HOME'] ?? p.join(home, '.config'), 'ReviewTool', 'config.json');
  }

  static LegacyConfig? load([String? path]) {
    final f = path ?? defaultConfigPath();
    if (f == null || !File(f).existsSync()) return null;
    try {
      return LegacyConfig(asMap(jsonDecode(File(f).readAsStringSync())), f);
    } catch (_) {
      return null;
    }
  }

  /// 找旧版数据库：配置里记的数据文件夹，或默认的“文档/复盘数据”。
  static String? findDatabase() {
    final cfg = load();
    if (cfg != null && cfg.dbPath.isNotEmpty && File(cfg.dbPath).existsSync()) return cfg.dbPath;
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home == null) return null;
    for (final docs in [
      p.join(home, 'Documents'),
      p.join(home, 'OneDrive', 'Documents'),
      p.join(home, 'OneDrive', '文档'),
      home,
    ]) {
      final f = p.join(docs, '复盘数据', 'review.db');
      if (File(f).existsSync()) return f;
    }
    return null;
  }

  /// 同步偏好里能沿用的部分。
  Map<String, dynamic> prefs() => {
    if (m['anchors'] is Map) 'anchors': asMap(m['anchors']),
    if (m['preset_tags'] is List) 'preset_tags': asList(m['preset_tags']),
    if (asStr(m['overseas_start']).isNotEmpty) 'overseas_start': asStr(m['overseas_start']),
    if (m['overseas_target_months'] != null) 'overseas_target_months': asInt(m['overseas_target_months'], 36),
    if (asStr(m['tenure_target']).isNotEmpty) 'tenure_target': asStr(m['tenure_target']),
    if (m['mood_threshold'] != null) 'mood_threshold': asDouble(m['mood_threshold'], 4),
    if (m['mood_days'] != null) 'mood_days': asInt(m['mood_days'], 14),
    if (m['side_share_limit'] != null) 'side_share_limit': asDouble(m['side_share_limit'], 0.1),
  };

  Map<String, dynamic> get reminders => asMap(m['reminders']);
  int get autosaveSeconds => asInt(m['autosave_seconds'], 30);

  /// 旧版各家大模型的设置：旧编号 → (新编号, 接口地址, 模型, Key)。
  List<(String, String, String, String)> aiProviders() {
    const map = {
      'claude': 'anthropic',
      'openai': 'openai',
      'deepseek': 'deepseek',
      'qwen': 'dashscope',
      'kimi': 'moonshot',
      'zhipu': 'zhipu',
      'gemini': 'gemini',
      'ollama': 'ollama',
      'custom': 'custom1',
    };
    final ai = asMap(m['ai']);
    final out = <(String, String, String, String)>[];
    final current = asStr(ai['provider']);
    final provs = asMap(ai['providers']);
    final ids = [current, ...provs.keys.where((k) => k != current)];
    for (final old in ids) {
      final nid = map[old];
      if (nid == null) continue;
      final v = asMap(provs[old]);
      final key = asStr(v['api_key']);
      if (key.isEmpty && old != 'ollama') continue;
      out.add((nid, asStr(v['base_url']), asStr(v['model']), key));
    }
    return out;
  }
}

String _canon(Object? questions) => jsonEncode(questions);

LegacyImportResult importLegacyDatabase(Repo repo, String dbPath) {
  if (!File(dbPath).existsSync()) throw FileSystemException('找不到文件', dbPath);
  final res = LegacyImportResult();
  final src = sqlite3.open(dbPath, mode: OpenMode.readOnly);
  try {
    final tables = {
      for (final r in src.select("SELECT name FROM sqlite_master WHERE type = 'table'")) asStr(r['name']),
    };
    if (!tables.contains('entries') || !tables.contains('templates')) {
      throw const FormatException('这不是复盘工具 1.0 的数据库（没有 entries 和 templates 表）');
    }
    final store = repo.store;
    store.db.tx(() {
      repo.dropSeededExtras();

      // 模板：和默认模板完全相同的版本对应到预置的默认模板，其余按旧 ID 导入
      final tplMap = <int, String>{};
      for (final r in src.select('SELECT * FROM templates ORDER BY cycle, version')) {
        final cycle = asStr(r['cycle']);
        if (!cycles.contains(cycle)) continue;
        final qs = _load(r['questions']);
        if (_canon(qs) == _canon(defaultQuestions(cycle))) {
          tplMap[asInt(r['id'])] = 'tpl-$cycle-default';
          continue;
        }
        final id = 'lg-tpl-${r['id']}';
        store.upsert(ET.template, id, {
          'cycle': cycle,
          'version': asInt(r['version']),
          'questions': qs,
          'note': asStr(r['note']),
          'created': _ms(r['created_at']),
          'deleted': false,
        });
        tplMap[asInt(r['id'])] = id;
        res.templates++;
      }

      // 复盘记录
      final answers = <int, Map<String, dynamic>>{};
      for (final a in src.select('SELECT entry_id, qid, value FROM answers')) {
        answers.putIfAbsent(asInt(a['entry_id']), () => {})[asStr(a['qid'])] = _load(a['value']);
      }
      final tags = <int, List<String>>{};
      if (tables.contains('entry_tags')) {
        for (final t in src.select('SELECT entry_id, tag FROM entry_tags ORDER BY tag')) {
          tags.putIfAbsent(asInt(t['entry_id']), () => []).add(asStr(t['tag']));
        }
      }
      for (final r in src.select('SELECT * FROM entries')) {
        final cycle = asStr(r['cycle']);
        final key = asStr(r['period_key']);
        if (!Period(cycle, key).valid) {
          res.warnings.add('跳过无法识别的期间：$cycle $key');
          continue;
        }
        final eid = asInt(r['id']);
        repo.saveEntry(
          cycle,
          key,
          answers[eid] ?? {},
          tags[eid] ?? const [],
          tplMap[asInt(r['template_id'])] ?? 'tpl-$cycle-default',
          created: _ms(r['created_at']),
          updated: _ms(r['updated_at']),
          clearDraft: false,
        );
        res.entries++;
      }

      // 草稿
      if (tables.contains('drafts')) {
        for (final r in src.select('SELECT * FROM drafts')) {
          final cycle = asStr(r['cycle']);
          final key = asStr(r['period_key']);
          if (!Period(cycle, key).valid) continue;
          final data = asMap(_load(r['data']));
          store.upsert(ET.draft, '$cycle:$key', {
            'cycle': cycle,
            'pkey': key,
            'template': tplMap[asInt(data['template_id'])] ?? 'tpl-$cycle-default',
            'answers': asMap(data['answers']),
            'tags': asList(data['tags']),
            'updated': _ms(r['updated_at']),
            'deleted': false,
          });
          res.drafts++;
        }
      }

      if (tables.contains('decisions')) {
        for (final r in src.select('SELECT * FROM decisions')) {
          final result = r['result'];
          final d = Decision(
            madeOn: asStr(r['made_on']),
            title: asStr(r['title']),
            context: asStr(r['context']),
            reasoning: asStr(r['reasoning']),
            expected: asStr(r['expected']),
            confidence: r['confidence'] == null ? null : asInt(r['confidence']),
            reviewOn: asStr(r['review_on']),
            outcome: asStr(r['outcome']),
            result: result == null ? null : asDouble(result),
            reviewedOn: asStr(r['reviewed_on']),
            tags: asStr(r['tags']),
          );
          store.upsert(ET.decision, 'lg-dec-${r['id']}', {
            ...d.toFields(),
            'created': _ms(r['created_at']),
            'deleted': false,
          });
          res.decisions++;
        }
      }

      if (tables.contains('milestones')) {
        for (final r in src.select('SELECT * FROM milestones')) {
          store.upsert(ET.milestone, 'lg-ms-${r['id']}', {
            'title': asStr(r['title']),
            'category': asStr(r['category']),
            'due_on': asStr(r['due_on']),
            'status': asStr(r['status'], '未开始'),
            'notes': asStr(r['notes']),
            'completed_on': asStr(r['completed_on']),
            'created': _ms(r['created_at']) + asInt(r['id']),
            'deleted': false,
          });
          res.milestones++;
        }
      }

      if (tables.contains('signals')) {
        for (final r in src.select('SELECT * FROM signals')) {
          store.upsert(ET.signal, 'lg-sig-${r['id']}', {
            'name': asStr(r['name']),
            'description': asStr(r['description']),
            'if_then': asStr(r['if_then']),
            'sort': asDouble(r['sort']),
            'deleted': false,
          });
          res.signals++;
        }
      }

      if (tables.contains('signal_obs')) {
        for (final r in src.select('SELECT * FROM signal_obs')) {
          store.upsert(ET.obs, 'lg-obs-${r['id']}', {
            'signal': 'lg-sig-${r['signal_id']}',
            'observed_on': asStr(r['observed_on']),
            'observation': asStr(r['observation']),
            'direction': asStr(r['direction'], '中性'),
            'strength': asInt(r['strength'], 2),
            'source': '',
            'created': _ms(r['created_at']),
            'deleted': false,
          });
          res.observations++;
        }
      }

      if (tables.contains('ai_notes')) {
        for (final r in src.select('SELECT * FROM ai_notes')) {
          store.upsert(ET.aiNote, 'lg-ai-${r['id']}', {
            'created': _ms(r['created_at']),
            'scope': asStr(r['scope']),
            'period_label': asStr(r['period_label']),
            'provider': asStr(r['provider']),
            'model': asStr(r['model']),
            'content': asStr(r['content']),
            'deleted': false,
          });
          res.aiNotes++;
        }
      }
    });
  } finally {
    src.close();
  }
  return res;
}
