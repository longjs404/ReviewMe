import 'package:material_ui/material_ui.dart';

import '../../core/summary.dart';
import '../common.dart';
import '../theme.dart';

/// 汇总栏：把 [SumBlock] 画出来；带链接的行可以点开。
class SummaryView extends StatelessWidget {
  const SummaryView(this.blocks, {super.key, this.padding = const EdgeInsets.all(12)});

  final List<SumBlock> blocks;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final children = <Widget>[];
    for (final b in blocks) {
      switch (b) {
        case SumHeading(:final text):
          children.add(
            Padding(
              padding: EdgeInsets.only(top: children.isEmpty ? 0 : 12, bottom: 4),
              child: Text(text, style: t.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
            ),
          );
        case SumPara(:final text, :final tone, :final link):
          final color = switch (tone) {
            Tone.muted => mutedColor(context),
            Tone.warn => warnColor(context),
            Tone.ok => okColor(context),
            Tone.normal => null,
          };
          final w = Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(text, style: t.bodyMedium?.copyWith(color: color, height: 1.4)),
                ),
                if (link.isNotEmpty) Icon(Icons.open_in_new, size: 14, color: mutedColor(context)),
              ],
            ),
          );
          children.add(link.isEmpty ? w : InkWell(onTap: () => openExternal(context, link), child: w));
        case SumTable(:final headers, :final rows, :final links):
          children.add(
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                showCheckboxColumn: false,
                headingRowHeight: 32,
                dataRowMinHeight: 28,
                dataRowMaxHeight: 64,
                columnSpacing: 14,
                horizontalMargin: 4,
                columns: [
                  for (final h in headers)
                    DataColumn(
                      label: Text(h, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                ],
                rows: [
                  for (var i = 0; i < rows.length; i++)
                    DataRow(
                      onSelectChanged: i < links.length && links[i].isNotEmpty
                          ? (_) => openExternal(context, links[i])
                          : null,
                      cells: [
                        for (var j = 0; j < headers.length; j++)
                          DataCell(
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 220),
                              child: Text(
                                j < rows[i].length ? rows[i][j] : '',
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          );
      }
    }
    if (children.isEmpty) children.add(const Text('暂无汇总'));
    return ListView(padding: padding, children: children);
  }
}
