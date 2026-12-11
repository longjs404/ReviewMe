import 'package:material_ui/material_ui.dart';

import '../../core/docx.dart';
import '../../core/periods.dart';
import '../../core/report.dart';
import '../../core/util.dart';
import '../common.dart';
import '../widgets/files.dart';
import 'ai_page.dart';

/// 年度报告：汇总一年的年复盘、各月产出、决策、里程碑、信号和其他软件的活动，导出 Word 或 Markdown。
class ReportPage extends StatefulWidget {
  const ReportPage({super.key});

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  int year = DateTime.now().month >= 12 ? DateTime.now().year : DateTime.now().year - 1;
  String aiNoteId = '';

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final repo = app.repo;
    final now = DateTime.now();
    final first = parseDay(repo.firstEntryDate('day') ?? '')?.year ?? now.year;
    final years = [for (var y = now.year; y >= (first < now.year - 15 ? now.year - 15 : first); y--) y];
    if (!years.contains(year)) years.add(year);
    final notes = repo.aiNotes().where((n) => n.periodLabel.contains('$year')).toList();
    if (aiNoteId.isNotEmpty && !notes.any((n) => n.id == aiNoteId)) aiNoteId = '';
    final note = notes.where((n) => n.id == aiNoteId).firstOrNull;
    final blocks = buildYearReport(repo, year, aiNote: note?.content);
    final md = blocksToMarkdown(blocks);

    return Scaffold(
      appBar: AppBar(title: const Text('年度报告')),
      body: PageBody(
        maxWidth: 900,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<int>(
                    value: year,
                    items: [for (final y in years) DropdownMenuItem(value: y, child: Text('$y 年'))],
                    onChanged: (v) => setState(() => year = v ?? year),
                  ),
                  DropdownButton<String>(
                    value: aiNoteId,
                    items: [
                      const DropdownMenuItem(value: '', child: Text('不附 AI 摘要')),
                      for (final n in notes)
                        DropdownMenuItem(
                          value: n.id,
                          child: Text(
                            '附上 AI 摘要 · ${fmtShort(fromMs(n.created))}${n.scope == 'report' ? '（报告草稿）' : ''}',
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => aiNoteId = v ?? ''),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('AI 起草'),
                    onPressed: () => openAiAnalysis(context, 'year', '$year', report: true),
                  ),
                  FilledButton.icon(
                    icon: const Icon(Icons.description_outlined),
                    label: const Text('导出 Word'),
                    onPressed: () => exportBytes(
                      context,
                      '$year 年度复盘报告.docx',
                      buildDocx(blocks, title: '$year 年度复盘报告'),
                      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                    ),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.notes),
                    label: const Text('导出 Markdown'),
                    onPressed: () => exportBytes(context, '$year 年度复盘报告.md', utf8Bytes(md), 'text/markdown'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                '${periodLabel('year', '$year')}：预览如下。AI 起草的内容保存到 AI 摘要后，可以在上面选择附上。',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
              ),
            ),
            const Divider(),
            Expanded(
              child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: SelectableText(md)),
            ),
          ],
        ),
      ),
    );
  }
}
