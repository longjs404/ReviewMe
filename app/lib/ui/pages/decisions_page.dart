import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/stats.dart';
import '../../core/util.dart';
import '../../core/valuefmt.dart';
import '../common.dart';
import '../theme.dart';

/// 决策：记录重要决定时写下理由、预期、把握度和回看日期；到期回看后计算 Brier 分数和各档把握度的实际应验率。
class DecisionsPage extends StatelessWidget {
  const DecisionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final all = app.repo.decisions();
    final today = fmtDate(DateTime.now());
    final due = app.repo.decisionsDue(today);
    final cal = calibration(all);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => editDecision(context, Decision(madeOn: today)),
        icon: const Icon(Icons.add),
        label: const Text('记录决定'),
      ),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('判断校准', style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 4),
                    Text(cal.text),
                    if (cal.bins.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Table(
                        columnWidths: const {0: FlexColumnWidth(1.2)},
                        children: [
                          const TableRow(
                            children: [
                              Text('把握度', style: TextStyle(fontWeight: FontWeight.w600)),
                              Text('个数', style: TextStyle(fontWeight: FontWeight.w600)),
                              Text('平均把握度', style: TextStyle(fontWeight: FontWeight.w600)),
                              Text('实际应验率', style: TextStyle(fontWeight: FontWeight.w600)),
                            ],
                          ),
                          for (final b in cal.bins)
                            TableRow(
                              children: [
                                Text(b.range),
                                Text('${b.n}'),
                                Text(pct(b.expected)),
                                Text(
                                  pct(b.actual),
                                  style: TextStyle(
                                    color: (b.actual - b.expected).abs() > 0.15 ? warnColor(context) : null,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (due.isNotEmpty) ...[
              SectionTitle('到期待回看（${due.length}）'),
              for (final d in due) _DecisionTile(d, due: true),
            ],
            SectionTitle('全部决定（${all.length}）'),
            if (all.isEmpty) const EmptyHint('还没有记录决定。重要的选择写下理由和把握度，到期回看，久了就知道自己的判断偏乐观还是偏保守。'),
            for (final d in all) _DecisionTile(d),
          ],
        ),
      ),
    );
  }
}

class _DecisionTile extends StatelessWidget {
  const _DecisionTile(this.d, {this.due = false});

  final Decision d;
  final bool due;

  @override
  Widget build(BuildContext context) {
    final color = d.reviewed
        ? (d.result! >= 0.99 ? okColor(context) : (d.result! > 0 ? null : warnColor(context)))
        : null;
    return Card(
      child: ListTile(
        title: Text(d.title),
        subtitle: Text(
          [
            d.madeOn,
            if (d.confidence != null) '把握度 ${d.confidence}%',
            if (!d.reviewed && d.reviewOn.isNotEmpty) '${d.reviewOn} 回看',
          ].join('　'),
        ),
        trailing: due
            ? FilledButton.tonal(onPressed: () => reviewDecision(context, d), child: const Text('回看'))
            : Text(d.resultText, style: TextStyle(color: color ?? mutedColor(context))),
        onTap: () => editDecision(context, d),
      ),
    );
  }
}

Future<void> editDecision(BuildContext context, Decision d, {VoidCallback? onSaved}) => showPanel<void>(
  context,
  title: d.id.isEmpty ? '记录决定' : '决定',
  builder: (c) => _DecisionForm(d, onSaved: onSaved),
);

class _DecisionForm extends StatefulWidget {
  const _DecisionForm(this.d, {this.onSaved});

  final Decision d;
  final VoidCallback? onSaved;

  @override
  State<_DecisionForm> createState() => _DecisionFormState();
}

class _DecisionFormState extends State<_DecisionForm> {
  late final title = TextEditingController(text: widget.d.title);
  late final context_ = TextEditingController(text: widget.d.context);
  late final reasoning = TextEditingController(text: widget.d.reasoning);
  late final expected = TextEditingController(text: widget.d.expected);
  late final conf = TextEditingController(text: widget.d.confidence?.toString() ?? '');
  late final tags = TextEditingController(text: widget.d.tags);
  late final outcome = TextEditingController(text: widget.d.outcome);
  late String madeOn = widget.d.madeOn;
  late String reviewOn = widget.d.reviewOn;
  late double? result = widget.d.result;
  late String reviewedOn = widget.d.reviewedOn;

  @override
  void dispose() {
    for (final c in [title, context_, reasoning, expected, conf, tags, outcome]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (title.text.trim().isEmpty) {
      toast(context, '决定要写一句话');
      return;
    }
    final app = appOf(context, listen: false);
    final d = widget.d
      ..title = title.text.trim()
      ..madeOn = madeOn
      ..context = context_.text
      ..reasoning = reasoning.text
      ..expected = expected.text
      ..confidence = int.tryParse(conf.text.trim())?.clamp(0, 100)
      ..reviewOn = reviewOn
      ..tags = tags.text.trim()
      ..outcome = outcome.text
      ..result = result
      ..reviewedOn = result == null ? '' : (reviewedOn.isEmpty ? fmtDate(DateTime.now()) : reviewedOn);
    app.repo.saveDecision(d);
    widget.onSaved?.call();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    Widget dateField(String label, String v, ValueChanged<String> set) => InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: InkWell(
        onTap: () async {
          final r = await pickDay(context, v);
          if (r != null) setState(() => set(r));
        },
        child: Row(
          children: [
            Expanded(child: Text(v.isEmpty ? '点击选择' : v)),
            if (v.isNotEmpty) InkWell(onTap: () => setState(() => set('')), child: const Icon(Icons.clear, size: 18)),
          ],
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      shrinkWrap: true,
      children: [
        TextField(
          controller: title,
          decoration: const InputDecoration(labelText: '决定（一句话）'),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: dateField('决定日期', madeOn, (v) => madeOn = v)),
            const SizedBox(width: 10),
            Expanded(child: dateField('回看日期', reviewOn, (v) => reviewOn = v)),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: context_,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(labelText: '背景'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: reasoning,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(labelText: '理由'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: expected,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(labelText: '预期结果'),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            SizedBox(
              width: 140,
              child: TextField(
                controller: conf,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: '把握度', suffixText: '%'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: tags,
                decoration: const InputDecoration(labelText: '标签'),
              ),
            ),
          ],
        ),
        const SectionTitle('回看'),
        TextField(
          controller: outcome,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(labelText: '实际结果'),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          children: [
            for (final (label, v) in const [('待回看', null), ('应验', 1.0), ('部分应验', 0.5), ('未应验', 0.0)])
              ChoiceChip(label: Text(label), selected: result == v, onSelected: (_) => setState(() => result = v)),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (widget.d.id.isNotEmpty)
              TextButton(
                onPressed: () async {
                  if (await confirm(context, '删除决定', '删除“${widget.d.title}”？', danger: true, ok: '删除')) {
                    if (!context.mounted) return;
                    appOf(context, listen: false).repo.deleteDecision(widget.d.id);
                    Navigator.pop(context);
                  }
                },
                child: const Text('删除'),
              ),
            const Spacer(),
            FilledButton(onPressed: _save, child: const Text('保存')),
          ],
        ),
      ],
    );
  }
}

Future<void> reviewDecision(BuildContext context, Decision d) => editDecision(context, d);
