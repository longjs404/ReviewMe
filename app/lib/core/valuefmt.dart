import 'model.dart';
import 'templates.dart';
import 'util.dart';

/// 答案的显示、拆分与解析（界面、Excel、报告、大模型共用）。
final _bullet = RegExp(r'^\s*(?:[-*•·]|\d+[.、)）]|[（(]\d+[)）]|[一二三四五六七八九十]+[、.])\s*');

bool isEmptyValue(Object? v) {
  if (v == null) return true;
  if (v is String) return v.trim().isEmpty;
  if (v is List) return v.isEmpty;
  if (v is Map) return v.isEmpty;
  return false;
}

String fmtValueNum(Object? x) {
  final f = x is num ? x.toDouble() : double.tryParse(asStr(x));
  if (f == null) return asStr(x);
  return fmtNum(f);
}

/// 把多行文本拆成条目，去掉常见的编号和项目符号。
List<String> splitItems(Object? text, {int limit = 12}) {
  if (text == null) return const [];
  if (text is List) return [for (final t in text) asStr(t)].take(limit).toList();
  final items = <String>[];
  for (var line in asStr(text).split('\n')) {
    line = line.replaceFirst(_bullet, '').trim();
    if (line.isNotEmpty) items.add(line);
  }
  return items.take(limit).toList();
}

double allocTotal(Map<String, dynamic>? v) {
  var t = 0.0;
  for (final x in (v ?? const {}).values) {
    t += asDouble(x);
  }
  return t;
}

double? sideShare(Map<String, dynamic>? v) {
  final total = allocTotal(v);
  if (total <= 0) return null;
  return asDouble((v ?? const {})[sideCategory]) / total;
}

String pct(double x) => '${(x * 100).round()}%';

/// 纯文本显示。
String displayValue(Question q, Object? v) {
  if (isEmptyValue(v)) return '';
  switch (q.type) {
    case 'check':
      return asBool(v) ? '是' : '否';
    case 'alloc':
      if (v is! Map) return asStr(v);
      final m = asMap(v);
      final cats = q.categories.isEmpty ? allocCategories : q.categories;
      final parts = [
        for (final c in cats)
          if (asDouble(m[c]) > 0) '$c ${fmtValueNum(m[c])}h',
      ];
      var text = parts.join('；');
      final share = sideShare(m);
      if (share != null) text += '（合计 ${fmtValueNum(allocTotal(m))}h，副业占比 ${pct(share)}）';
      return text;
    case 'carryover':
      if (v is! List) return asStr(v);
      return [for (final it in v) '${asBool(asMap(it)['done']) ? '✓' : '✗'} ${asStr(asMap(it)['item'])}'].join('\n');
    case 'score':
    case 'hours':
    case 'number':
      final suffix = q.suffix.isNotEmpty ? q.suffix : (q.type == 'hours' ? 'h' : '');
      return fmtValueNum(v) + suffix;
  }
  return asStr(v);
}

(int, int) carryoverDoneRatio(Object? v) {
  if (v is! List) return (0, 0);
  return (v.where((it) => asBool(asMap(it)['done'])).length, v.length);
}

List<Map<String, dynamic>> parseCarryover(String text) {
  final items = <Map<String, dynamic>>[];
  for (var line in text.split('\n')) {
    line = line.trim();
    if (line.isEmpty) continue;
    final done = line.startsWith('✓');
    if (line.startsWith('✓') || line.startsWith('✗')) line = line.substring(1).trim();
    items.add({'item': line, 'done': done});
  }
  return items;
}

/// 一条记录的产出题文字。
String outputText(Template? t, Map<String, dynamic> answers) {
  if (t == null) return '';
  return [for (final q in t.outputs) displayValue(q, answers[q.id])].where((s) => s.isNotEmpty).join('\n');
}
