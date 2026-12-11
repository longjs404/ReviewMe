import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/llm.dart';
import '../../core/periods.dart';
import '../../core/report.dart';
import '../../core/util.dart';
import '../common.dart';

/// AI 分析：左边是将要发送的全部内容（可以删掉不想发的部分），右边是结果。
Future<void> openAiAnalysis(BuildContext context, String cycle, String key, {bool report = false}) => showPanel<void>(
  context,
  title: report ? 'AI 起草年度报告' : 'AI 分析 · ${cycleNames[cycle]} ${periodLabel(cycle, key)}',
  maxWidth: 1100,
  builder: (c) => AiAnalysisPanel(cycle: cycle, pkey: key, report: report),
);

class AiAnalysisPanel extends StatefulWidget {
  const AiAnalysisPanel({super.key, required this.cycle, required this.pkey, this.report = false});

  final String cycle;
  final String pkey;
  final bool report;

  @override
  State<AiAnalysisPanel> createState() => _AiAnalysisPanelState();
}

class _AiAnalysisPanelState extends State<AiAnalysisPanel> {
  late final TextEditingController _input;
  late bool _report = widget.report;
  String _result = '';
  String _provider = '';
  bool _busy = false;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    final app = appOf(context, listen: false);
    _input = TextEditingController(text: buildScopeText(app.repo, widget.cycle, widget.pkey));
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final app = appOf(context, listen: false);
    if (!app.settings.get<bool>('ai_privacy_ack', false)) {
      final ok = await confirm(
        context,
        '发送给大模型',
        '除本机模型（Ollama、LM Studio）外，AI 分析会把左侧的全部内容发送到你选的大模型服务商。'
            '发送前可以在左侧删掉不想发出去的内容。确定继续？',
        ok: '继续',
      );
      if (!ok) return;
      app.settings.set('ai_privacy_ack', true);
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _saved = false;
    });
    final r = await guarded(
      context,
      () => app.llm.chat([
        ChatMsg.system(_report ? reportPrompt : systemPrompt),
        ChatMsg.user(_input.text),
      ], maxTokens: _report ? 3500 : 2500),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r != null) {
        _result = r;
        _provider = app.llm.lastProvider;
      }
    });
  }

  void _save() {
    final app = appOf(context, listen: false);
    app.repo.addAiNote(
      scope: _report ? 'report' : widget.cycle,
      periodLabel: periodLabel(widget.cycle, widget.pkey),
      provider: _provider,
      model: '',
      content: _result,
    );
    setState(() => _saved = true);
    toast(context, '已保存到 AI 摘要${widget.cycle == 'year' ? '，导出年度报告时可以附上' : ''}');
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final input = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('将要发送的内容（可以直接删改）')),
            if (widget.cycle == 'year')
              FilterChip(
                label: const Text('起草年度报告'),
                selected: _report,
                onSelected: (v) => setState(() => _report = v),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: TextField(
            controller: _input,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            style: const TextStyle(fontSize: 13),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _busy ? null : _send,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.auto_awesome),
          label: Text(_busy ? '正在分析…' : '发送'),
        ),
      ],
    );
    final output = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_provider.isEmpty ? '结果' : '结果（$_provider，仅供参考）'),
        const SizedBox(height: 6),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(6),
            ),
            child: SingleChildScrollView(
              child: SelectableText(_result.isEmpty ? 'AI 看到的只是你写下的文字，看不到你没写的部分。' : _result),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _result.isEmpty
                  ? null
                  : () {
                      Clipboard.setData(ClipboardData(text: _result));
                      toast(context, '已复制');
                    },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('复制'),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: _result.isEmpty || _saved ? null : _save,
              icon: const Icon(Icons.bookmark_add_outlined, size: 18),
              label: Text(_saved ? '已保存' : '保存到 AI 摘要'),
            ),
          ],
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: SizedBox(
        height: wide ? 620 : null,
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: input),
                  const SizedBox(width: 16),
                  Expanded(child: output),
                ],
              )
            : Column(
                children: [
                  Expanded(child: input),
                  const SizedBox(height: 12),
                  Expanded(child: output),
                ],
              ),
      ),
    );
  }
}

/// AI 摘要列表。
class AiNotesPage extends StatelessWidget {
  const AiNotesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final notes = app.repo.aiNotes();
    return Scaffold(
      appBar: AppBar(title: const Text('AI 摘要')),
      body: notes.isEmpty
          ? const EmptyHint('还没有保存过 AI 分析结果。在复盘页点“AI 分析”，结果可以保存到这里。', icon: Icons.auto_awesome_outlined)
          : PageBody(
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: notes.length,
                itemBuilder: (c, i) {
                  final n = notes[i];
                  return Card(
                    child: ExpansionTile(
                      title: Text(n.periodLabel.isEmpty ? n.scope : n.periodLabel),
                      subtitle: Text(
                        '${fmtDateTime(fromMs(n.created))}　${n.provider}${n.model.isEmpty ? '' : ' · ${n.model}'}',
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      children: [
                        Align(alignment: Alignment.centerLeft, child: SelectableText(n.content)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: n.content));
                                toast(c, '已复制');
                              },
                              child: const Text('复制'),
                            ),
                            TextButton(
                              onPressed: () async {
                                if (await confirm(c, '删除', '删除这条 AI 摘要？', danger: true)) app.repo.deleteAiNote(n.id);
                              },
                              child: const Text('删除'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}
