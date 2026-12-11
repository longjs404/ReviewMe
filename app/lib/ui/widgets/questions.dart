import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/templates.dart';
import '../../core/util.dart';
import '../../core/valuefmt.dart';
import '../theme.dart';

/// 一道题的填写控件。值的格式：text/longtext/choice 为文字，score 为整数，hours/number 为小数，
/// check 为真假，alloc 为 {类别: 小时}，carryover 为 [{item, done}]。
class QuestionField extends StatefulWidget {
  const QuestionField({
    super.key,
    required this.q,
    required this.value,
    required this.onChanged,
    this.invalid = false,
    this.sideLimit = 0.1,
    this.dense = false,
  });

  final Question q;
  final Object? value;
  final ValueChanged<Object?> onChanged;
  final bool invalid;
  final double sideLimit;
  final bool dense;

  @override
  State<QuestionField> createState() => _QuestionFieldState();
}

class _QuestionFieldState extends State<QuestionField> {
  TextEditingController? _text;
  final Map<String, TextEditingController> _alloc = {};

  Question get q => widget.q;

  @override
  void initState() {
    super.initState();
    switch (q.type) {
      case 'text' || 'longtext':
        _text = TextEditingController(text: asStr(widget.value));
      case 'hours' || 'number':
        _text = TextEditingController(text: widget.value == null ? '' : fmtValueNum(widget.value));
      case 'alloc':
        final m = widget.value is Map ? asMap(widget.value) : <String, dynamic>{};
        for (final c in _cats) {
          final v = m[c];
          _alloc[c] = TextEditingController(text: v == null || asDouble(v) == 0 ? '' : fmtValueNum(v));
        }
    }
  }

  List<String> get _cats => q.categories.isEmpty ? allocCategories : q.categories;

  @override
  void dispose() {
    _text?.dispose();
    for (final c in _alloc.values) {
      c.dispose();
    }
    super.dispose();
  }

  static final _numFormat = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];

  Map<String, dynamic> _allocValue() => {
    for (final e in _alloc.entries)
      if (double.tryParse(e.value.text.trim()) != null) e.key: double.parse(e.value.text.trim()),
  };

  Widget _body(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    switch (q.type) {
      case 'text':
        return TextField(
          controller: _text,
          decoration: InputDecoration(hintText: q.help.isEmpty ? null : q.help),
          onChanged: widget.onChanged,
        );
      case 'longtext':
        return TextField(
          controller: _text,
          minLines: widget.dense ? 2 : 2,
          maxLines: 10,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(hintText: q.help.isEmpty ? null : q.help),
          onChanged: widget.onChanged,
        );
      case 'hours' || 'number':
        return Row(
          children: [
            SizedBox(
              width: 140,
              child: TextField(
                controller: _text,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: _numFormat,
                decoration: InputDecoration(
                  suffixText: q.suffix.isNotEmpty ? q.suffix : (q.type == 'hours' ? '小时' : null),
                ),
                onChanged: (v) => widget.onChanged(double.tryParse(v.trim())),
              ),
            ),
            if (q.help.isNotEmpty) ...[
              const SizedBox(width: 12),
              Expanded(
                child: Text(q.help, style: TextStyle(color: mutedColor(context), fontSize: 12)),
              ),
            ],
          ],
        );
      case 'score':
        final cur = widget.value == null ? null : asInt(widget.value);
        return Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (var i = 1; i <= 10; i++)
              ChoiceChip(
                label: Text('$i'),
                selected: cur == i,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: (s) => widget.onChanged(s ? i : null),
              ),
          ],
        );
      case 'choice':
        final cur = asStr(widget.value);
        return Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final o in q.options)
              ChoiceChip(label: Text(o), selected: cur == o, onSelected: (s) => widget.onChanged(s ? o : null)),
          ],
        );
      case 'check':
        return CheckboxListTile(
          value: asBool(widget.value),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          title: Text(asBool(widget.value) ? '是' : '否'),
          onChanged: (v) => widget.onChanged(v ?? false),
        );
      case 'alloc':
        final v = _allocValue();
        final total = allocTotal(v);
        final share = sideShare(v);
        final over = share != null && share > widget.sideLimit;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in _cats)
                  SizedBox(
                    width: 132,
                    child: TextField(
                      controller: _alloc[c],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: _numFormat,
                      decoration: InputDecoration(labelText: c, suffixText: 'h'),
                      onChanged: (_) {
                        setState(() {});
                        final nv = _allocValue();
                        widget.onChanged(nv.isEmpty ? null : nv);
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              total <= 0
                  ? '合计 0 小时'
                  : '合计 ${fmtValueNum(total)} 小时，副业占比 ${pct(share ?? 0)}${over ? '，超过了 ${pct(widget.sideLimit)} 的上限' : ''}',
              style: TextStyle(fontSize: 12, color: over ? warnColor(context) : mutedColor(context)),
            ),
          ],
        );
      case 'carryover':
        final items = widget.value is List
            ? [for (final it in widget.value as List) asMap(it)]
            : <Map<String, dynamic>>[];
        if (items.isEmpty) {
          return Text('上一期没有写对应的计划。', style: TextStyle(color: mutedColor(context), fontSize: 13));
        }
        final (done, n) = carryoverDoneRatio(items);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < items.length; i++)
              CheckboxListTile(
                value: asBool(items[i]['done']),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(asStr(items[i]['item'])),
                onChanged: (v) {
                  final next = [for (final it in items) Map<String, dynamic>.from(it)];
                  next[i]['done'] = v ?? false;
                  widget.onChanged(next);
                },
              ),
            Text(
              '完成 $done/$n',
              style: TextStyle(fontSize: 12, color: done == n ? okColor(context) : scheme.onSurfaceVariant),
            ),
          ],
        );
    }
    return Text('不认识的题型：${q.type}');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showHelp =
        q.help.isNotEmpty && q.type != 'text' && q.type != 'longtext' && q.type != 'hours' && q.type != 'number';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: widget.invalid ? scheme.error : scheme.outlineVariant,
          width: widget.invalid ? 1.5 : 1,
        ),
        color: q.isOutput ? scheme.primaryContainer.withValues(alpha: 0.25) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: q.label,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (q.required || q.isOutput)
                        TextSpan(
                          text: ' *',
                          style: TextStyle(color: scheme.error),
                        ),
                    ],
                  ),
                ),
              ),
              if (q.isOutput)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(4)),
                  child: Text('产出', style: TextStyle(color: scheme.onPrimary, fontSize: 11)),
                ),
            ],
          ),
          if (showHelp)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(q.help, style: TextStyle(fontSize: 12, color: mutedColor(context))),
            ),
          const SizedBox(height: 8),
          _body(context),
          if (widget.invalid)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(q.isOutput ? '产出题至少要写一个' : '这一题必填', style: TextStyle(color: scheme.error, fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

/// 标签编辑：已选标签 + 常用标签一键添加 + 输入新标签。
class TagEditor extends StatefulWidget {
  const TagEditor({super.key, required this.tags, required this.suggestions, required this.onChanged});

  final List<String> tags;
  final List<String> suggestions;
  final ValueChanged<List<String>> onChanged;

  @override
  State<TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<TagEditor> {
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _add(String t) {
    final v = t.trim();
    if (v.isEmpty || widget.tags.contains(v)) return;
    widget.onChanged([...widget.tags, v]);
    _ctl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final rest = widget.suggestions.where((s) => !widget.tags.contains(s)).take(12).toList();
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final t in widget.tags)
          InputChip(
            label: Text(t),
            visualDensity: VisualDensity.compact,
            onDeleted: () => widget.onChanged([...widget.tags]..remove(t)),
          ),
        for (final t in rest)
          ActionChip(label: Text('+ $t'), visualDensity: VisualDensity.compact, onPressed: () => _add(t)),
        SizedBox(
          width: 120,
          child: TextField(
            controller: _ctl,
            decoration: const InputDecoration(hintText: '新标签', isDense: true),
            onSubmitted: _add,
          ),
        ),
      ],
    );
  }
}
