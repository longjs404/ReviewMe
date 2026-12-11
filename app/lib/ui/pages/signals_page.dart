import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/util.dart';
import '../common.dart';
import '../theme.dart';

/// 信号：长期信号及“如果出现，怎么调整”。平时随手记观察，年复盘时逐条看，决定要不要修改先验。
class SignalsPage extends StatelessWidget {
  const SignalsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final sigs = app.repo.signals();
    final recent = app.repo.observations().take(8).toList();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: sigs.isEmpty
            ? null
            : () => editObservation(context, Observation(signalId: sigs.first.id, observedOn: fmtDate(DateTime.now()))),
        icon: const Icon(Icons.add_comment_outlined),
        label: const Text('记一条观察'),
      ),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
          children: [
            SectionTitle(
              '长期信号（${sigs.length}）',
              trailing: TextButton.icon(
                onPressed: () => editSignal(context, Signal()),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新信号'),
              ),
            ),
            for (final s in sigs)
              Card(
                child: ListTile(
                  title: Text(s.name),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (s.description.isNotEmpty) Text(s.description),
                      if (s.ifThen.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '如果出现：${s.ifThen}',
                            style: TextStyle(color: Theme.of(context).colorScheme.primary),
                          ),
                        ),
                    ],
                  ),
                  trailing: Text('${s.obsCount} 条'),
                  isThreeLine: s.ifThen.isNotEmpty && s.description.isNotEmpty,
                  onTap: () =>
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => SignalDetailPage(signalId: s.id))),
                ),
              ),
            if (recent.isNotEmpty) ...[
              const SectionTitle('最近的观察'),
              for (final o in recent) ObservationTile(o, showSignal: true),
            ],
          ],
        ),
      ),
    );
  }
}

class ObservationTile extends StatelessWidget {
  const ObservationTile(this.o, {super.key, this.showSignal = false});

  final Observation o;
  final bool showSignal;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    leading: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: directionColor(context, o.direction)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '${o.direction}${'·' * o.strength}',
        style: TextStyle(color: directionColor(context, o.direction), fontSize: 12),
      ),
    ),
    title: Text(o.observation),
    subtitle: Text(
      '${o.observedOn}${showSignal ? '　${o.signalName}' : ''}${o.source.isEmpty ? '' : '　来自 ${o.source}'}',
    ),
    onTap: () => editObservation(context, o),
  );
}

class SignalDetailPage extends StatelessWidget {
  const SignalDetailPage({super.key, required this.signalId});

  final String signalId;

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final s = app.repo.signals().where((x) => x.id == signalId).firstOrNull;
    if (s == null) return Scaffold(appBar: AppBar(), body: const EmptyHint('这条信号已删除'));
    final obs = app.repo.observations(signalId: signalId);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.name),
        actions: [
          IconButton(tooltip: '编辑信号', onPressed: () => editSignal(context, s), icon: const Icon(Icons.edit_outlined)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => editObservation(context, Observation(signalId: s.id, observedOn: fmtDate(DateTime.now()))),
        icon: const Icon(Icons.add_comment_outlined),
        label: const Text('记一条观察'),
      ),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
          children: [
            if (s.description.isNotEmpty) Text(s.description),
            if (s.ifThen.isNotEmpty)
              Card(
                child: Padding(padding: const EdgeInsets.all(12), child: Text('如果出现，怎么调整：${s.ifThen}')),
              ),
            SectionTitle('观察（${obs.length}）'),
            if (obs.isEmpty) const EmptyHint('还没有观察。看到相关消息随手记一条，标明利好、中性或利空和强度。'),
            for (final o in obs) ObservationTile(o),
          ],
        ),
      ),
    );
  }
}

Future<void> editSignal(BuildContext context, Signal s) => showPanel<void>(
  context,
  title: s.id.isEmpty ? '新信号' : '编辑信号',
  builder: (c) {
    final name = TextEditingController(text: s.name);
    final desc = TextEditingController(text: s.description);
    final ifThen = TextEditingController(text: s.ifThen);
    final app = appOf(c, listen: false);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      shrinkWrap: true,
      children: [
        TextField(
          controller: name,
          decoration: const InputDecoration(labelText: '名称'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: desc,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(labelText: '说明'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: ifThen,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(labelText: '如果出现，怎么调整'),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (s.id.isNotEmpty)
              TextButton(
                onPressed: () async {
                  if (await confirm(c, '删除信号', '删除“${s.name}”？它的观察也不再显示。', danger: true, ok: '删除')) {
                    app.repo.deleteSignal(s.id);
                    if (c.mounted) Navigator.pop(c);
                  }
                },
                child: const Text('删除'),
              ),
            const Spacer(),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty) return;
                app.repo.saveSignal(
                  s
                    ..name = name.text.trim()
                    ..description = desc.text.trim()
                    ..ifThen = ifThen.text.trim(),
                );
                Navigator.pop(c);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ],
    );
  },
);

/// 记一条观察或修改观察。[onSaved] 在保存后调用（收件箱用）。
Future<void> editObservation(BuildContext context, Observation o, {VoidCallback? onSaved}) => showPanel<void>(
  context,
  title: o.id.isEmpty ? '记一条观察' : '观察',
  builder: (c) => _ObservationForm(o, onSaved: onSaved),
);

class _ObservationForm extends StatefulWidget {
  const _ObservationForm(this.o, {this.onSaved});

  final Observation o;
  final VoidCallback? onSaved;

  @override
  State<_ObservationForm> createState() => _ObservationFormState();
}

class _ObservationFormState extends State<_ObservationForm> {
  late final text = TextEditingController(text: widget.o.observation);
  late String signalId = widget.o.signalId;
  late String date = widget.o.observedOn.isEmpty ? fmtDate(DateTime.now()) : widget.o.observedOn;
  late String direction = widget.o.direction;
  late int strength = widget.o.strength.clamp(1, 3);

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = appOf(context, listen: false);
    final sigs = app.repo.signals();
    if (!sigs.any((s) => s.id == signalId) && sigs.isNotEmpty) signalId = sigs.first.id;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      shrinkWrap: true,
      children: [
        DropdownButtonFormField<String>(
          initialValue: sigs.any((s) => s.id == signalId) ? signalId : null,
          decoration: const InputDecoration(labelText: '信号'),
          items: [for (final s in sigs) DropdownMenuItem(value: s.id, child: Text(s.name))],
          onChanged: (v) => setState(() => signalId = v ?? signalId),
        ),
        const SizedBox(height: 10),
        InputDecorator(
          decoration: const InputDecoration(labelText: '日期'),
          child: InkWell(
            onTap: () async {
              final r = await pickDay(context, date);
              if (r != null) setState(() => date = r);
            },
            child: Text(date),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: text,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(labelText: '观察'),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Text('方向　'),
            for (final d in signalDirections)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(d),
                  selected: direction == d,
                  onSelected: (_) => setState(() => direction = d),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            const Text('强度　'),
            for (var i = 1; i <= 3; i++)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(['弱', '中', '强'][i - 1]),
                  selected: strength == i,
                  onSelected: (_) => setState(() => strength = i),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (widget.o.id.isNotEmpty)
              TextButton(
                onPressed: () async {
                  if (await confirm(context, '删除观察', '删除这条观察？', danger: true, ok: '删除')) {
                    app.repo.deleteObservation(widget.o.id);
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                child: const Text('删除'),
              ),
            const Spacer(),
            FilledButton(
              onPressed: sigs.isEmpty
                  ? null
                  : () {
                      if (text.text.trim().isEmpty) return;
                      final o = widget.o
                        ..signalId = signalId
                        ..observedOn = date
                        ..observation = text.text.trim()
                        ..direction = direction
                        ..strength = strength;
                      if (o.id.isEmpty) {
                        app.repo.addObservation(o);
                      } else {
                        app.repo.updateObservation(o);
                      }
                      widget.onSaved?.call();
                      Navigator.pop(context);
                    },
              child: const Text('保存'),
            ),
          ],
        ),
      ],
    );
  }
}
