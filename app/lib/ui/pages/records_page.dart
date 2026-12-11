import 'package:material_ui/material_ui.dart';

import '../../core/model.dart';
import '../../core/periods.dart';
import '../../core/util.dart';
import '../../core/valuefmt.dart';
import '../../services/linkhub.dart';
import '../common.dart';
import '../theme.dart';

/// 记录：按周期、日期范围、标签筛选，也可以全文搜索。点一条看详情，可以修改或删除。
class RecordsPage extends StatefulWidget {
  const RecordsPage({super.key});

  @override
  State<RecordsPage> createState() => RecordsPageState();
}

class RecordsPageState extends State<RecordsPage> {
  String? cycle;
  String? tag;
  String start = '';
  String end = '';
  final search = TextEditingController();
  final searchFocus = FocusNode();

  @override
  void dispose() {
    search.dispose();
    searchFocus.dispose();
    super.dispose();
  }

  void focusSearch() => searchFocus.requestFocus();

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final repo = app.repo;
    final list = repo.listEntries(
      cycle: cycle,
      tag: tag,
      start: start.isEmpty ? null : start,
      end: end.isEmpty ? null : end,
      text: search.text,
      limit: 500,
    );
    final tags = repo.allTags();
    return PageBody(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: search,
                    focusNode: searchFocus,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: '搜索全部内容（Ctrl+F）'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                DropdownButton<String?>(
                  value: cycle,
                  hint: const Text('全部周期'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('全部周期')),
                    for (final c in cycles) DropdownMenuItem(value: c, child: Text(cycleNames[c]!)),
                  ],
                  onChanged: (v) => setState(() => cycle = v),
                ),
                DropdownButton<String?>(
                  value: tags.contains(tag) ? tag : null,
                  hint: const Text('全部标签'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('全部标签')),
                    for (final t in tags) DropdownMenuItem(value: t, child: Text(t)),
                  ],
                  onChanged: (v) => setState(() => tag = v),
                ),
                ActionChip(
                  avatar: const Icon(Icons.date_range, size: 18),
                  label: Text(
                    start.isEmpty && end.isEmpty
                        ? '日期范围'
                        : '${start.isEmpty ? '…' : start} 至 ${end.isEmpty ? '…' : end}',
                  ),
                  onPressed: () async {
                    final r = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      locale: const Locale('zh', 'CN'),
                    );
                    if (r != null) {
                      setState(() {
                        start = fmtDate(r.start);
                        end = fmtDate(r.end);
                      });
                    }
                  },
                ),
                if (start.isNotEmpty || end.isNotEmpty || tag != null || cycle != null || search.text.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() {
                      start = end = '';
                      tag = cycle = null;
                      search.clear();
                    }),
                    child: const Text('清除筛选'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${list.length} 条${list.length >= 500 ? '（只显示前 500 条）' : ''}',
                style: TextStyle(fontSize: 12, color: mutedColor(context)),
              ),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const EmptyHint('没有符合条件的复盘记录', icon: Icons.search_off)
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (c, i) {
                      final e = list[i];
                      final out = outputText(repo.template(e.templateId), e.answers);
                      return ListTile(
                        leading: CircleAvatar(
                          radius: 18,
                          child: Text(cycleShort[e.cycle]!, style: const TextStyle(fontSize: 12)),
                        ),
                        title: Text(periodLabel(e.cycle, e.pkey)),
                        subtitle: Text(
                          [
                            if (out.isNotEmpty) out.replaceAll('\n', '；'),
                            if (e.tags.isNotEmpty) '#${e.tags.join(' #')}',
                          ].join('　'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => showEntryDetail(context, e),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

Future<void> showEntryDetail(BuildContext context, Entry e) => showPanel<void>(
  context,
  title: '${cycleNames[e.cycle]} · ${periodLabel(e.cycle, e.pkey)}',
  builder: (c) {
    final app = appOf(c, listen: false);
    final t = app.repo.template(e.templateId);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      shrinkWrap: true,
      children: [
        Text(
          '提交于 ${e.updated > 0 ? fmtDateTime(fromMs(e.updated)) : '—'}'
          '${t == null ? '' : '　第 ${t.version} 版模板'}${e.tags.isEmpty ? '' : '　标签：${e.tags.join('、')}'}',
          style: TextStyle(fontSize: 12, color: mutedColor(c)),
        ),
        const SizedBox(height: 8),
        for (final q in t?.questions ?? const <Question>[])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(q.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                SelectableText(
                  displayValue(q, e.answers[q.id]).isEmpty ? '（未填写）' : displayValue(q, e.answers[q.id]),
                  style: TextStyle(color: isEmptyValue(e.answers[q.id]) ? mutedColor(c) : null),
                ),
              ],
            ),
          ),
        if (t == null) Text('这条记录的模板找不到了，原始答案：${e.answers}'),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () async {
                if (await confirm(
                  c,
                  '删除复盘',
                  '删除 ${periodLabel(e.cycle, e.pkey)} 的${cycleNames[e.cycle]}？',
                  danger: true,
                  ok: '删除',
                )) {
                  app.repo.deleteEntry(e.id);
                  if (c.mounted) Navigator.pop(c);
                }
              },
              child: const Text('删除'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () {
                Navigator.pop(c);
                app.openLink(LinkReview(e.cycle, rangeOf(e.cycle, e.pkey).$1, key: e.pkey));
              },
              child: const Text('打开修改'),
            ),
          ],
        ),
      ],
    );
  },
);
