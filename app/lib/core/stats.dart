import 'dart:math' as math;

import 'model.dart';
import 'periods.dart';
import 'repo.dart';
import 'templates.dart';
import 'util.dart';
import 'valuefmt.dart';

double? _f(Object? x) {
  if (x == null) return null;
  if (x is num) return x.toDouble();
  return double.tryParse(asStr(x));
}

double? mean(Iterable<double?> xs) {
  final v = xs.whereType<double>().toList();
  if (v.isEmpty) return null;
  return v.reduce((a, b) => a + b) / v.length;
}

String fmt1(double? x, [int nd = 1]) => x == null ? '—' : x.toStringAsFixed(nd);

/// 某天的日记录数据。
class DayRow {
  DayRow(this.date, this.status, this.focus, this.sleep, this.exercise, this.mood);

  final DateTime date;
  final String? status;
  final double? focus;
  final double? sleep;
  final double? exercise;
  final double? mood;

  String get key => fmtDate(date);
}

List<DayRow> dailySeries(Repo repo, DateTime start, DateTime end) {
  final s = fmtDate(start), e = fmtDate(end);
  final entries = {for (final x in repo.listEntries(cycle: 'day', start: s, end: e)) x.pkey: x};
  final status = repo.periodStatus('day', s, e);
  final out = <DayRow>[];
  for (var d = dateOnly(start); !d.isAfter(end); d = addDays(d, 1)) {
    final k = fmtDate(d);
    final a = entries[k]?.answers ?? const {};
    out.add(
      DayRow(
        d,
        status[k],
        _f(a[metricIds['focus']]),
        _f(a[metricIds['sleep']]),
        _f(a[metricIds['exercise']]),
        _f(a[metricIds['mood']]),
      ),
    );
  }
  return out;
}

class WeekAlloc {
  WeekAlloc(this.key, this.start, this.values, this.share, this.has);

  final String key;
  final DateTime start;
  final Map<String, double> values;
  final double? share;
  final bool has;

  String get label => periodShortLabel('week', key);
}

List<WeekAlloc> weeklyAllocSeries(Repo repo, DateTime start, DateTime end) {
  final keys = keysInRange('week', start, end);
  final vals = repo.answerValues('week', metricIds['alloc']!, fmtDate(start), fmtDate(end));
  return [
    for (final k in keys)
      () {
        final v = vals[k];
        final m = v is Map ? asMap(v) : <String, dynamic>{};
        return WeekAlloc(
          k,
          rangeOf('week', k).$1,
          {for (final c in allocCategories) c: asDouble(m[c])},
          v is Map ? sideShare(m) : null,
          allocTotal(m) > 0,
        );
      }(),
  ];
}

/// 当前连续记录天数和最长连续记录。
(int, int) streaks(Repo repo, DateTime today) {
  final first = repo.firstEntryDate('day');
  if (first == null) return (0, 0);
  final start = parseDay(first)!;
  final status = repo.periodStatus('day', first, fmtDate(today));
  final done = {
    for (final e in status.entries)
      if (e.value == 'submitted') e.key,
  };
  var longest = 0, run = 0;
  for (var d = start; !d.isAfter(today); d = addDays(d, 1)) {
    if (done.contains(fmtDate(d))) {
      run++;
      longest = math.max(longest, run);
    } else {
      run = 0;
    }
  }
  var cur = 0;
  var d = done.contains(fmtDate(today)) ? dateOnly(today) : addDays(today, -1);
  while (done.contains(fmtDate(d))) {
    cur++;
    d = addDays(d, -1);
  }
  return (cur, longest);
}

/// 最近 [lookback] 个期间（含当前）里提交了几个。
(int, int) completion(Repo repo, String cycle, DateTime today, int lookback) {
  final key = keyFor(cycle, today);
  var keys = [for (var i = 0; i < lookback; i++) shiftKey(cycle, key, -i)];
  final first = repo.firstEntryDate(cycle);
  if (first != null) keys = keys.where((k) => fmtDate(rangeOf(cycle, k).$2).compareTo(first) >= 0).toList();
  if (keys.isEmpty) return (0, 0);
  final s = keys.map((k) => fmtDate(rangeOf(cycle, k).$1)).reduce((a, b) => a.compareTo(b) < 0 ? a : b);
  final e = keys.map((k) => fmtDate(rangeOf(cycle, k).$2)).reduce((a, b) => a.compareTo(b) > 0 ? a : b);
  final status = repo.periodStatus(cycle, s, e);
  return (keys.where((k) => status[k] == 'submitted').length, keys.length);
}

/// 最近 [days] 天里至少记录了七成，且情绪平均分不高于阈值。
bool moodAlert(Repo repo, DateTime today, {double threshold = 4, int days = 14}) {
  final start = addDays(today, -(days - 1));
  final vals = repo.answerValues('day', metricIds['mood']!, fmtDate(start), fmtDate(today));
  final nums = vals.values.map(_f).whereType<double>().toList();
  if (nums.length < math.max(3, (days * 0.7).floor())) return false;
  return nums.reduce((a, b) => a + b) / nums.length <= threshold;
}

const moodMessage =
    '最近两周的情绪评分一直偏低。这不一定说明什么，但值得留意。\n\n'
    '可以试着找一位信任的人聊聊近况；如果低落已经影响到睡眠、饮食或日常工作，'
    '也可以考虑学校的心理咨询中心或专业医生。你不需要一个人扛。';

bool sideShareExceeded(Object? alloc, double limit) {
  if (alloc is! Map) return false;
  final s = sideShare(asMap(alloc));
  return s != null && s > limit;
}

// ───────────────────────── 决策校准 ─────────────────────────

class CalBin {
  CalBin(this.range, this.n, this.expected, this.actual);

  final String range;
  final int n;
  final double expected;
  final double actual;
}

class Calibration {
  Calibration(this.n, this.bins, this.brier, this.bias);

  final int n;
  final List<CalBin> bins;
  final double? brier;
  final double? bias;

  String get text {
    if (n == 0) return '还没有已回看的决定。记录决定时写下把握度，到期回看后这里会显示你的判断校准情况。';
    final b = bias!;
    final tone = b > 0.1
        ? '整体偏乐观：你给出的把握度高于实际应验率。'
        : (b < -0.1 ? '整体偏保守：实际应验率高于你给出的把握度。' : '把握度与实际应验率大体一致。');
    return '已回看 $n 个决定。Brier 分数 ${brier!.toStringAsFixed(3)}（越低越好，0.25 相当于随口猜）。$tone';
  }
}

Calibration calibration(List<Decision> decisions) {
  final done = decisions.where((d) => d.result != null && d.confidence != null).toList();
  if (done.isEmpty) return Calibration(0, const [], null, null);
  CalBin bin(String label, List<Decision> g) => CalBin(
    label,
    g.length,
    mean(g.map((d) => d.confidence! / 100))!,
    mean(g.map((d) => d.result))!,
  );
  final bins = <CalBin>[];
  final low = done.where((d) => d.confidence! < 50).toList();
  if (low.isNotEmpty) bins.add(bin('<50%', low));
  for (final (lo, hi) in const [(50, 60), (60, 70), (70, 80), (80, 90), (90, 101)]) {
    final g = done.where((d) => d.confidence! >= lo && d.confidence! < hi).toList();
    if (g.isNotEmpty) bins.add(bin('$lo–${math.min(hi, 100)}%', g));
  }
  final brier = mean(done.map((d) => math.pow(d.confidence! / 100 - d.result!, 2).toDouble()))!;
  final bias = mean(done.map((d) => d.confidence! / 100))! - mean(done.map((d) => d.result))!;
  return Calibration(done.length, bins, brier, bias);
}

// ───────────────────────── 里程碑计数 ─────────────────────────

double monthsBetween(DateTime a, DateTime b) => (b.year - a.year) * 12 + (b.month - a.month) + (b.day - a.day) / 30.44;

DateTime addMonths(DateTime d, int months) {
  final m = d.month - 1 + months;
  final y = d.year + (m / 12).floor();
  final mo = m % 12 + 1;
  return DateTime(y, mo, math.min(d.day, daysInMonth(y, mo)));
}

class OverseasCounter {
  OverseasCounter(this.start, this.months, this.target, this.reach);

  final DateTime start;
  final double months;
  final int target;
  final DateTime reach;

  bool notStartedAt(DateTime today) => today.isBefore(start);
  bool doneAt(DateTime today) => !today.isBefore(reach);
}

OverseasCounter? overseasCounter(String startIso, int targetMonths, DateTime today) {
  final start = parseDay(startIso);
  if (start == null) return null;
  final reach = addMonths(start, targetMonths);
  final months = today.isBefore(start) ? 0.0 : math.max(0.0, monthsBetween(start, today));
  return OverseasCounter(start, months, targetMonths, reach);
}
