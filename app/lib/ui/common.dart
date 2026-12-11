import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ai/llm.dart';
import '../app_state.dart';
import '../core/util.dart';
import '../sync/engine.dart';

AppState appOf(BuildContext context, {bool listen = true}) => Provider.of<AppState>(context, listen: listen);

/// 宽屏（电脑）布局。
bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 840;

void toast(BuildContext context, String msg, {SnackBarAction? action}) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(
    SnackBar(
      content: Text(msg),
      action: action,
      persist: false,
      duration: Duration(seconds: action != null ? 5 : (msg.length > 40 ? 6 : 3)),
    ),
  );
}

/// 执行异步操作；出错时用中文提示，不让界面崩掉。
Future<T?> guarded<T>(BuildContext context, Future<T> Function() fn) async {
  try {
    return await fn();
  } on AiException catch (e) {
    if (context.mounted) toast(context, e.message);
  } on SyncException catch (e) {
    if (context.mounted) toast(context, e.message);
  } on FormatException catch (e) {
    if (context.mounted) toast(context, e.message);
  } on Exception catch (e) {
    if (context.mounted) toast(context, e.toString().replaceFirst('Exception: ', ''));
  } on Error catch (e) {
    if (context.mounted) toast(context, '$e');
  }
  return null;
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String message, {
  String ok = '确定',
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r ?? false;
}

Future<void> infoDialog(BuildContext context, String title, String message) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    title: Text(title),
    content: SingleChildScrollView(child: SelectableText(message)),
    actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('知道了'))],
  ),
);

Future<String?> promptText(
  BuildContext context,
  String title, {
  String initial = '',
  String hint = '',
  bool multiline = false,
  bool obscure = false,
  String ok = '确定',
}) async {
  final ctl = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: ctl,
          autofocus: true,
          obscureText: obscure,
          minLines: multiline ? 3 : 1,
          maxLines: multiline ? 8 : 1,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: multiline ? null : (v) => Navigator.pop(c, v),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: Text(ok)),
      ],
    ),
  );
  return r;
}

/// 选日期（返回 yyyy-MM-dd；取消返回 null）。
Future<String?> pickDay(BuildContext context, String current, {DateTime? first, DateTime? last}) async {
  final init = parseDay(current) ?? DateTime.now();
  final d = await showDatePicker(
    context: context,
    initialDate: init,
    firstDate: first ?? DateTime(2000),
    lastDate: last ?? DateTime(2100),
    locale: const Locale('zh', 'CN'),
  );
  return d == null ? null : fmtDate(d);
}

/// 手机上从底部弹出，电脑上弹窗。
Future<T?> showPanel<T>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext) builder,
  double maxWidth = 640,
}) {
  if (isWide(context)) {
    return showDialog<T>(
      context: context,
      builder: (c) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: MediaQuery.sizeOf(c).height * 0.9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
                child: Row(
                  children: [
                    Expanded(child: Text(title, style: Theme.of(c).textTheme.titleMedium)),
                    IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close)),
                  ],
                ),
              ),
              Flexible(child: builder(c)),
            ],
          ),
        ),
      ),
    );
  }
  return Navigator.of(context).push<T>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (c) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(child: builder(c)),
      ),
    ),
  );
}

/// 打开别的软件的链接（litdesk://、researchnote://）或网址。reviewme:// 在本软件里打开。
Future<void> openExternal(BuildContext context, String link) async {
  if (link.isEmpty) return;
  if (link.startsWith('reviewme://')) {
    appOf(context, listen: false).openLinkText(link);
    return;
  }
  final ok = await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) toast(context, '打不开这个链接（对应的软件可能没装在这台设备上）：$link');
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// 空状态说明。
class EmptyHint extends StatelessWidget {
  const EmptyHint(this.text, {super.key, this.icon = Icons.inbox_outlined});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    ),
  );
}

/// 页面统一的最大宽度（大屏上不要拉得太宽）。
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.child, this.maxWidth = 980});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// 点了之后转圈，异步任务结束再恢复。
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.icon, this.filled = false});

  final String label;
  final Future<void> Function() onPressed;
  final IconData? icon;
  final bool filled;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final icon = _busy
        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : (widget.icon == null ? null : Icon(widget.icon, size: 18));
    final onPressed = _busy ? null : _run;
    if (widget.filled) {
      return icon == null
          ? FilledButton(onPressed: onPressed, child: Text(widget.label))
          : FilledButton.icon(onPressed: onPressed, icon: icon, label: Text(widget.label));
    }
    return icon == null
        ? OutlinedButton(onPressed: onPressed, child: Text(widget.label))
        : OutlinedButton.icon(onPressed: onPressed, icon: icon, label: Text(widget.label));
  }
}
