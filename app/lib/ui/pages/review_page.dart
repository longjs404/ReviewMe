import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../core/model.dart';
import '../../core/periods.dart';
import '../../core/stats.dart';
import '../../core/summary.dart';
import '../../core/util.dart';
import '../../core/valuefmt.dart';
import '../common.dart';
import '../theme.dart';
import '../widgets/questions.dart';
import '../widgets/summary_view.dart';
import 'ai_page.dart';
import 'habits_page.dart';

String _hm(int ms) {
  if (ms <= 0) return '';
  final d = fromMs(ms);
  return sameDay(d, DateTime.now()) ? '今天 ${fmtTime(d)}' : fmtDateTime(d);
}

/// 复盘填写页：选周期和期间，填写、自动保存草稿、提交。[compact] 为每日速填（只有今天的日复盘）。
class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key, this.compact = false, this.onExitCompact});

  final bool compact;
  final VoidCallback? onExitCompact;

  @override
  State<ReviewPage> createState() => ReviewPageState();
}

class ReviewPageState extends State<ReviewPage> {
  late AppState app;
  String cycle = 'day';
  String key = fmtDate(DateTime.now());
  Template? template;
  Map<String, dynamic> values = {};
  List<String> tags = [];
  bool dirty = false;
  bool useDraft = false;
  Entry? entry;
  Set<String> invalid = {};
  String saveStatus = '';
  int _serial = 0;
  (int, int) _stamp = (0, 0);
  int _seenVersion = -1;
  Timer? _autosave;
  final _scroll = ScrollController();
  final Map<String, GlobalKey> _fieldKeys = {};

  @override
  void initState() {
    super.initState();
    app = appOf(context, listen: false);
    _load(cycle, key);
    final secs = app.settings.get<int>('autosave_seconds', 30).clamp(10, 600);
    _autosave = Timer.periodic(Duration(seconds: secs), (_) => saveDraft(auto: true));
  }

  @override
  void dispose() {
    _autosave?.cancel();
    if (dirty) saveDraft(auto: true);
    _scroll.dispose();
    super.dispose();
  }

  Map<String, int> get _anchors => app.repo.prefs.anchors;

  // ───────────────────────── 导航 ─────────────────────────

  void open(String c, String k) {
    if (!mounted) return;
    setState(() => _load(c, k));
  }

  void openDate(String c, DateTime d) => open(c, keyFor(c, d, _anchors));

  void switchCycle(String c) {
    var ref = rangeOf(cycle, key).$1;
    if (keyFor(cycle, DateTime.now(), _anchors) == key) ref = DateTime.now();
    open(c, keyFor(c, ref, _anchors));
  }

  void step(int delta) => open(cycle, shiftKey(cycle, key, delta));

  void goCurrent() => openDate(cycle, DateTime.now());

  (int, int) _currentStamp() => (app.repo.entry(cycle, key)?.updated ?? 0, app.repo.draft(cycle, key)?.updated ?? 0);

  void _load(String c, String k) {
    if (dirty) saveDraft(auto: true, silent: true);
    cycle = c;
    key = k;
    final repo = app.repo;
    entry = repo.entry(c, k);
    final draft = repo.draft(c, k);
    final active = repo.activeTemplate(c);
    useDraft = draft != null && (entry == null || draft.updated > entry!.updated);
    final tplId = useDraft ? draft!.templateId : entry?.templateId;
    template = (tplId == null ? null : repo.template(tplId)) ?? active;
    values = Map<String, dynamic>.from(useDraft ? draft!.answers : (entry?.answers ?? const {}));
    tags = List<String>.from(useDraft ? draft!.tags : (entry?.tags ?? const []));
    // 承接上一期：上一期写的计划变成本期开头的勾选项
    Entry? prev;
    for (final q in template!.questions) {
      if (q.type != 'carryover' || !isEmptyValue(values[q.id])) continue;
      prev ??= repo.entry(c, shiftKey(c, k, -1));
      final src = prev?.answers[q.sourceQid];
      if (src != null) {
        values[q.id] = [
          for (final it in splitItems(src)) {'item': it, 'done': false},
        ];
      }
    }
    invalid = {};
    dirty = false;
    saveStatus = '';
    _serial++;
    _stamp = _currentStamp();
    _seenVersion = app.version;
    _fieldKeys.clear();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  // ───────────────────────── 保存 ─────────────────────────

  void _changed(String qid, Object? v) {
    setState(() {
      if (v == null) {
        values.remove(qid);
      } else {
        values[qid] = v;
      }
      invalid.remove(qid);
      dirty = true;
      saveStatus = '有未保存的修改';
    });
  }

  Map<String, dynamic> _collect() => {
    for (final e in values.entries)
      if (!isEmptyValue(e.value)) e.key: e.value,
  };

  void saveDraft({bool auto = false, bool silent = false}) {
    if (auto && !dirty) return;
    final t = template;
    if (t == null) return;
    app.repo.saveDraft(cycle, key, _collect(), tags, t.id);
    dirty = false;
    useDraft = true;
    _stamp = _currentStamp();
    if (!silent && mounted) {
      setState(() => saveStatus = '${auto ? '草稿已自动保存' : '草稿已保存'} ${fmtTime(DateTime.now())}');
    }
  }

  Future<void> discardDraft() async {
    if (!await confirm(context, '放弃草稿', '放弃这份草稿？已提交的内容不受影响。')) return;
    app.repo.deleteDraft(cycle, key);
    dirty = false;
    open(cycle, key);
  }

  bool _validate() {
    final t = template!;
    final bad = <String>{};
    for (final q in t.questions) {
      if (q.required && isEmptyValue(values[q.id])) bad.add(q.id);
    }
    final outs = t.outputs;
    if (outs.isNotEmpty && outs.every((q) => isEmptyValue(values[q.id]))) bad.addAll(outs.map((q) => q.id));
    setState(() => invalid = bad);
    if (bad.isNotEmpty) {
      final first = t.questions.firstWhere((q) => bad.contains(q.id));
      final ctx = _fieldKeys[first.id]?.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250), alignment: 0.1);
    }
    return bad.isEmpty;
  }

  Future<void> submit() async {
    if (!_validate()) {
      setState(() => saveStatus = '还有必填项没写。每次复盘都要落到一个具体决定上。');
      return;
    }
    final answers = _collect();
    app.repo.saveEntry(cycle, key, answers, tags, template!.id);
    entry = app.repo.entry(cycle, key);
    dirty = false;
    useDraft = false;
    _stamp = _currentStamp();
    var status = '已提交 ${fmtTime(DateTime.now())}';
    final prefs = app.repo.prefs;
    if (cycle == 'week' && sideShareExceeded(answers['alloc'], prefs.sideShareLimit)) {
      status = '已提交。本周副业占比 ${pct(sideShare(asMap(answers['alloc'])) ?? 0)}，超过了设定的上限。';
    }
    final planMsg = app.planner.syncFromReview(cycle, key, answers);
    if (planMsg.isNotEmpty) status = '$status　$planMsg';
    setState(() => saveStatus = status);
    if (cycle == 'day') {
      final today = fmtDate(DateTime.now());
      if (app.settings.get<String>('mood_alert_shown', '') != today &&
          moodAlert(app.repo, DateTime.now(), threshold: prefs.moodThreshold, days: prefs.moodDays)) {
        app.settings.set('mood_alert_shown', today);
        if (mounted) await infoDialog(context, '留意一下自己', moodMessage);
      }
    }
    if (widget.compact && mounted) toast(context, '今天的日复盘已提交');
  }

  // ───────────────────────── 界面 ─────────────────────────

  Widget _cycleBar() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: SegmentedButton<String>(
      segments: [for (final c in cycles) ButtonSegment(value: c, label: Text(cycleShort[c]!))],
      selected: {cycle},
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      onSelectionChanged: (s) => switchCycle(s.first),
    ),
  );

  Widget _statusChip() {
    final scheme = Theme.of(context).colorScheme;
    final (text, color) = useDraft
        ? ('草稿', scheme.tertiary)
        : (entry != null ? ('已提交 ${_hm(entry!.updated)}', okColor(context)) : ('未填写', scheme.outline));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 12)),
    );
  }

  Widget _periodHeader() {
    final (s, e) = rangeOf(cycle, key);
    final today = dateOnly(DateTime.now());
    final total = e.difference(s).inDays + 1;
    final cap = today.isBefore(s)
        ? '尚未开始'
        : (today.isAfter(e) ? '已结束' : (cycle == 'day' ? '今天' : '已过 ${today.difference(s).inDays + 1}/$total 天'));
    final wide = isWide(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(tooltip: '上一期（Alt+←）', onPressed: () => step(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(
              child: InkWell(
                onTap: () async {
                  final d = await pickDay(context, fmtDate(s));
                  if (d != null) openDate(cycle, parseDay(d)!);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    periodLabel(cycle, key),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
            ),
            IconButton(tooltip: '下一期（Alt+→）', onPressed: () => step(1), icon: const Icon(Icons.chevron_right)),
            if (wide) TextButton(onPressed: goCurrent, child: const Text('回到本期')),
          ],
        ),
        Row(
          children: [
            Expanded(child: LinearProgressIndicator(value: periodProgress(cycle, key, today), minHeight: 4)),
            const SizedBox(width: 8),
            Text(cap, style: TextStyle(fontSize: 12, color: mutedColor(context))),
            if (!wide) TextButton(onPressed: goCurrent, child: const Text('本期')),
          ],
        ),
      ],
    );
  }

  Widget? _banner() {
    final active = app.repo.activeTemplate(cycle);
    final notes = <String>[
      if (useDraft) '已恢复 ${_hm(app.repo.draft(cycle, key)?.updated ?? 0)} 保存的草稿，尚未提交。',
      if (template != null && template!.id != active.id)
        '这条记录使用第 ${template!.version} 版模板（当前为第 ${active.version} 版），题目按填写时的版本显示。',
    ];
    if (notes.isEmpty) return null;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.tertiaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(child: Text(notes.join('　'), style: const TextStyle(fontSize: 13))),
          if (useDraft) TextButton(onPressed: discardDraft, child: const Text('放弃草稿')),
        ],
      ),
    );
  }

  List<String> _tagSuggestions() {
    final preset = app.repo.prefs.presetTags;
    return [...preset, ...app.repo.allTags().where((t) => !preset.contains(t))];
  }

  Widget _form() {
    final t = template!;
    final limit = app.repo.prefs.sideShareLimit;
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        for (final q in t.questions)
          Padding(
            key: _fieldKeys.putIfAbsent(q.id, GlobalKey.new),
            padding: const EdgeInsets.only(bottom: 10),
            child: QuestionField(
              key: ValueKey('$cycle:$key:${t.id}:${q.id}:$_serial'),
              q: q,
              value: values[q.id],
              invalid: invalid.contains(q.id),
              sideLimit: limit,
              onChanged: (v) => _changed(q.id, v),
            ),
          ),
        if (!widget.compact) ...[
          const SectionTitle('标签'),
          TagEditor(
            tags: tags,
            suggestions: _tagSuggestions(),
            onChanged: (v) => setState(() {
              tags = v;
              dirty = true;
              saveStatus = '有未保存的修改';
            }),
          ),
        ],
      ],
    );
  }

  Widget _actions() {
    final wide = isWide(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              saveStatus,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: saveStatus.startsWith('还有') ? warnColor(context) : mutedColor(context),
              ),
            ),
          ),
          if (!widget.compact)
            IconButton(
              tooltip: 'AI 分析这一期及其下级记录',
              onPressed: () => openAiAnalysis(context, cycle, key),
              icon: const Icon(Icons.auto_awesome_outlined),
            ),
          if (wide)
            OutlinedButton(onPressed: () => saveDraft(), child: const Text('保存草稿'))
          else
            IconButton(tooltip: '保存草稿', onPressed: () => saveDraft(), icon: const Icon(Icons.save_outlined)),
          const SizedBox(width: 8),
          FilledButton(onPressed: submit, child: const Text('提交复盘')),
        ],
      ),
    );
  }

  Map<ShortcutActivator, VoidCallback> get _shortcuts => {
    const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => saveDraft(),
    const SingleActivator(LogicalKeyboardKey.enter, control: true): submit,
    const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () => step(-1),
    const SingleActivator(LogicalKeyboardKey.arrowRight, alt: true): () => step(1),
    for (var i = 0; i < cycles.length; i++)
      SingleActivator(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i), control: true): () =>
          switchCycle(cycles[i]),
  };

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    // 别的设备同步过来改了这一期：没有未保存的修改时直接刷新
    if (app.version != _seenVersion) {
      _seenVersion = app.version;
      if (!dirty && _currentStamp() != _stamp) {
        WidgetsBinding.instance.addPostFrameCallback((_) => open(cycle, key));
      }
    }
    final wide = isWide(context);
    final banner = _banner();
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.compact)
            Row(
              children: [
                Expanded(
                  child: Align(alignment: Alignment.centerLeft, child: _cycleBar()),
                ),
                const SizedBox(width: 8),
                _statusChip(),
              ],
            ),
          if (widget.compact)
            Row(
              children: [
                Expanded(child: Text('每日速填', style: Theme.of(context).textTheme.titleMedium)),
                _statusChip(),
                if (widget.onExitCompact != null)
                  IconButton(tooltip: '回到完整界面', onPressed: widget.onExitCompact, icon: const Icon(Icons.open_in_full)),
              ],
            ),
          if (!widget.compact) _periodHeader() else Text(periodLabel(cycle, key)),
          ?banner,
        ],
      ),
    );
    final summary = buildSummary(app.repo, cycle, key);
    Widget body;
    if (widget.compact) {
      final habits = app.planner.habits();
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (habits.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
              child: HabitChips(habits: habits, day: fmtDate(DateTime.now())),
            ),
          Expanded(child: _form()),
        ],
      );
    } else if (wide) {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 3, child: _form()),
          const VerticalDivider(width: 1),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: Text('汇总', style: Theme.of(context).textTheme.titleSmall),
                ),
                Expanded(child: SummaryView(summary)),
              ],
            ),
          ),
        ],
      );
    } else {
      body = DefaultTabController(
        length: 2,
        child: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(text: '填写', height: 36),
                Tab(text: '汇总', height: 36),
              ],
            ),
            Expanded(child: TabBarView(children: [_form(), SummaryView(summary)])),
          ],
        ),
      );
    }
    return CallbackShortcuts(
      bindings: _shortcuts,
      child: Focus(
        autofocus: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 6),
            Expanded(child: body),
            _actions(),
          ],
        ),
      ),
    );
  }
}
