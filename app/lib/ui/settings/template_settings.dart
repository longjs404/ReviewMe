import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/periods.dart';
import '../../core/templates.dart';
import '../../core/util.dart';
import '../common.dart';

/// 模板编辑：每个周期一套问题。保存会生成新版本，旧记录仍按当时的版本显示。
class TemplateSettingsPage extends StatefulWidget {
  const TemplateSettingsPage({super.key});

  @override
  State<TemplateSettingsPage> createState() => _TemplateSettingsPageState();
}

class _TemplateSettingsPageState extends State<TemplateSettingsPage> {
  String cycle = 'day';
  List<Map<String, dynamic>>? _qs;
  String _loadedId = '';
  bool _dirty = false;

  List<Map<String, dynamic>> _current(Template t) {
    if (_qs == null || (!_dirty && _loadedId != t.id)) {
      _qs = [for (final q in t.questions) Map<String, dynamic>.from(q.m)];
      _loadedId = t.id;
    }
    return _qs!;
  }

  Future<bool> _leave() async {
    if (!_dirty) return true;
    return confirm(context, '放弃修改？', '${cycleNames[cycle]}模板有没保存的修改。', ok: '放弃', danger: true);
  }

  Future<void> _switch(String c) async {
    if (c == cycle || !await _leave()) return;
    setState(() {
      cycle = c;
      _qs = null;
      _dirty = false;
    });
  }

  void _save() {
    final app = appOf(context, listen: false);
    final qs = _qs ?? const [];
    final ids = <String>{};
    for (final q in qs) {
      if (asStr(q['label']).trim().isEmpty) {
        toast(context, '有题目没写题干');
        return;
      }
      if (!ids.add(asStr(q['id']))) {
        toast(context, '题目 ID 重复：${q['id']}');
        return;
      }
      if (asStr(q['type']) == 'choice' && asList(q['options']).isEmpty) {
        toast(context, '单选题“${q['label']}”还没有选项');
        return;
      }
    }
    app.repo.saveTemplate(cycle, qs);
    setState(() {
      _dirty = false;
      _qs = null;
    });
    toast(context, '已保存为新版本。已提交的记录仍按原来的版本显示');
  }

  Future<void> _edit(int? index) async {
    final qs = _qs!;
    final orig = index == null
        ? <String, dynamic>{'id': 'q_${DateTime.now().millisecondsSinceEpoch}', 'type': 'text'}
        : qs[index];
    final r = await showPanel<Map<String, dynamic>>(
      context,
      title: index == null ? '添加题目' : '编辑题目',
      builder: (c) => _QuestionForm(
        initial: orig,
        others: [
          for (final q in qs)
            if (q != orig) asStr(q['id']),
        ],
      ),
    );
    if (r == null) return;
    setState(() {
      if (index == null) {
        qs.add(r);
      } else {
        qs[index] = r;
      }
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final qs = _current(app.repo.activeTemplate(cycle));
    final versions = app.repo.templatesFor(cycle).reversed.toList();
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (await _leave() && context.mounted) {
          setState(() => _dirty = false);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('复盘模板'),
          actions: [
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'default') {
                  final ok = await confirm(context, '恢复默认模板', '把${cycleNames[cycle]}模板恢复为默认问题（保存为新版本，旧版本仍可查看）。');
                  if (!ok) return;
                  app.repo.saveTemplate(cycle, defaultQuestions(cycle), note: '恢复默认');
                  setState(() {
                    _qs = null;
                    _dirty = false;
                  });
                }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'default', child: Text('恢复默认模板'))],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(onPressed: _dirty ? _save : null, child: const Text('保存')),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _edit(null),
          icon: const Icon(Icons.add),
          label: const Text('添加题目'),
        ),
        body: PageBody(
          maxWidth: 820,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [for (final c in cycles) ButtonSegment(value: c, label: Text(cycleShort[c] ?? c))],
                  selected: {cycle},
                  onSelectionChanged: (s) => _switch(s.first),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '修改后保存为新版本，已提交的记录仍按当时的版本显示。“产出题”会出现在汇总里；'
                '专注时长、睡眠、运动、情绪、时间分配这几道题的 ID 被统计和图表使用，改题干没关系，别删。',
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    for (var i = 0; i < qs.length; i++)
                      ListTile(
                        dense: true,
                        title: Text(asStr(qs[i]['label'])),
                        subtitle: Text(
                          [
                            questionTypes[asStr(qs[i]['type'])] ?? asStr(qs[i]['type']),
                            if (qs[i]['required'] == true) '必填',
                            if (qs[i]['role'] == 'output') '产出题',
                            if (metricIds.values.contains(qs[i]['id'])) '统计用',
                          ].join(' · '),
                        ),
                        onTap: () => _edit(i),
                        trailing: Wrap(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_upward, size: 18),
                              onPressed: i == 0
                                  ? null
                                  : () => setState(() {
                                      final q = qs.removeAt(i);
                                      qs.insert(i - 1, q);
                                      _dirty = true;
                                    }),
                            ),
                            IconButton(
                              icon: const Icon(Icons.arrow_downward, size: 18),
                              onPressed: i == qs.length - 1
                                  ? null
                                  : () => setState(() {
                                      final q = qs.removeAt(i);
                                      qs.insert(i + 1, q);
                                      _dirty = true;
                                    }),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () async {
                                final metric = metricIds.values.contains(qs[i]['id']);
                                final ok = await confirm(
                                  context,
                                  '删除题目',
                                  '删除“${qs[i]['label']}”？${metric ? '\n这道题被统计和图表使用，删掉后趋势页会没有数据。' : ''}',
                                  danger: true,
                                );
                                if (ok) {
                                  setState(() {
                                    qs.removeAt(i);
                                    _dirty = true;
                                  });
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              SectionTitle('历史版本（${versions.length}）'),
              for (final t in versions)
                ListTile(
                  dense: true,
                  leading: CircleAvatar(radius: 14, child: Text('v${t.version}', style: const TextStyle(fontSize: 11))),
                  title: Text('${t.questions.length} 道题${t.note.isEmpty ? '' : ' · ${t.note}'}'),
                  subtitle: Text(t.created == 0 ? '默认' : fmtDateTime(fromMs(t.created))),
                  trailing: t.id == versions.first.id
                      ? const Text('使用中')
                      : TextButton(
                          onPressed: () async {
                            final ok = await confirm(context, '改回这个版本', '把 v${t.version} 的问题另存为最新版本？');
                            if (!ok) return;
                            app.repo.saveTemplate(cycle, [for (final q in t.questions) q.m], note: '改回 v${t.version}');
                            setState(() {
                              _qs = null;
                              _dirty = false;
                            });
                          },
                          child: const Text('改回'),
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuestionForm extends StatefulWidget {
  const _QuestionForm({required this.initial, required this.others});

  final Map<String, dynamic> initial;
  final List<String> others;

  @override
  State<_QuestionForm> createState() => _QuestionFormState();
}

class _QuestionFormState extends State<_QuestionForm> {
  late final m = Map<String, dynamic>.from(widget.initial);
  late final _label = TextEditingController(text: asStr(m['label']));
  late final _help = TextEditingController(text: asStr(m['help']));
  late final _options = TextEditingController(text: [for (final o in asList(m['options'])) asStr(o)].join('\n'));
  late final _cats = TextEditingController(
    text: [for (final o in asList(m['categories']).isEmpty ? allocCategories : asList(m['categories'])) asStr(o)]
        .join('\n'),
  );
  late final _source = TextEditingController(text: asStr(m['source_qid']));
  late final _suffix = TextEditingController(text: asStr(m['suffix']));

  List<String> _lines(TextEditingController c) =>
      c.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  void _ok() {
    if (_label.text.trim().isEmpty) {
      toast(context, '题干不能为空');
      return;
    }
    final type = asStr(m['type'], 'text');
    final out = <String, dynamic>{
      'id': m['id'],
      'label': _label.text.trim(),
      'type': type,
      if (_help.text.trim().isNotEmpty) 'help': _help.text.trim(),
      if (m['required'] == true) 'required': true,
      if (m['role'] == 'output') 'role': 'output',
      if (type == 'choice') 'options': _lines(_options),
      if (type == 'alloc') 'categories': _lines(_cats),
      if (type == 'carryover' && _source.text.trim().isNotEmpty) 'source_qid': _source.text.trim(),
      if ((type == 'number' || type == 'hours') && _suffix.text.trim().isNotEmpty) 'suffix': _suffix.text.trim(),
    };
    Navigator.of(context).pop(out);
  }

  @override
  Widget build(BuildContext context) {
    final type = asStr(m['type'], 'text');
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _label,
          decoration: const InputDecoration(labelText: '题干'),
          autofocus: true,
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: questionTypes.containsKey(type) ? type : 'text',
          decoration: const InputDecoration(labelText: '类型'),
          items: [for (final e in questionTypes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => m['type'] = v ?? 'text'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _help,
          decoration: const InputDecoration(labelText: '提示（可空）'),
        ),
        if (type == 'choice') ...[
          const SizedBox(height: 8),
          TextField(
            controller: _options,
            minLines: 3,
            maxLines: 8,
            decoration: const InputDecoration(labelText: '选项（一行一个）'),
          ),
        ],
        if (type == 'alloc') ...[
          const SizedBox(height: 8),
          TextField(
            controller: _cats,
            minLines: 3,
            maxLines: 8,
            decoration: InputDecoration(labelText: '类别（一行一个；“$sideCategory”用于副业占比提醒）'),
          ),
        ],
        if (type == 'carryover') ...[
          const SizedBox(height: 8),
          TextField(
            controller: _source,
            decoration: const InputDecoration(labelText: '承接上一期哪道题的 ID', helperText: '例如日复盘的 next_first（明天第一件事）'),
          ),
        ],
        if (type == 'number' || type == 'hours') ...[
          const SizedBox(height: 8),
          TextField(
            controller: _suffix,
            decoration: const InputDecoration(labelText: '单位（可空）'),
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('必填'),
          value: m['required'] == true,
          onChanged: (v) => setState(() => m['required'] = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('产出题'),
          subtitle: const Text('提交时至少要写一道产出题；汇总和年度报告里列出'),
          value: m['role'] == 'output',
          onChanged: (v) => setState(() => m['role'] = v ? 'output' : null),
        ),
        Text('ID：${m['id']}', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline)),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(onPressed: _ok, child: const Text('确定')),
        ),
      ],
    );
  }
}
