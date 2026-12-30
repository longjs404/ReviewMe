import 'dart:io';

import 'package:longjs_linkhub/sync_delay_tile.dart';
import 'package:longjs_linkhub/managed_oss.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rn_sync/rn_sync.dart';
import 'package:longjs_linkhub/pairing.dart';

import '../../core/util.dart';
import '../../sync/engine.dart';
import '../common.dart';
import '../pages/scan_page.dart';
import '../widgets/qr_view.dart';

/// 同步设置：阿里云 OSS、端到端加密口令、连接码（可直接粘贴 ResearchNote 的连接码）。
class SyncSettingsPage extends StatefulWidget {
  const SyncSettingsPage({super.key});

  @override
  State<SyncSettingsPage> createState() => _SyncSettingsPageState();
}

class _SyncSettingsPageState extends State<SyncSettingsPage> {
  final _endpoint = TextEditingController();
  final _bucket = TextEditingController();
  final _akId = TextEditingController();
  final _akSecret = TextEditingController();
  final _prefix = TextEditingController();
  final _pass = TextEditingController();
  final _device = TextEditingController();
  bool _ossOn = false;
  bool _showSecrets = false;
  bool _loaded = false;
  List<DeviceInfo>? _devices;

  void _load() {
    if (_loaded) return;
    _loaded = true;
    final app = appOf(context, listen: false);
    final s = app.sync;
    final o = s.oss;
    _endpoint.text = o?.endpoint ?? '';
    _bucket.text = o?.bucket ?? '';
    _akId.text = o?.accessKeyId ?? '';
    _akSecret.text = o?.accessKeySecret ?? '';
    _prefix.text = o?.prefix ?? 'reviewme/';
    _pass.text = s.passphrase;
    _ossOn = s.ossEnabled;
    _device.text = app.settings.deviceName;
  }

  OssConfig? get _oss => OssConfig.fromJson({
    'endpoint': _endpoint.text,
    'bucket': _bucket.text,
    'access_key_id': _akId.text,
    'access_key_secret': _akSecret.text,
    'prefix': _prefix.text,
  });

  Future<void> _save() async {
    final app = appOf(context, listen: false);
    if (_ossOn && _oss == null) {
      toast(context, 'OSS 设置不完整：Endpoint（如 oss-cn-beijing.aliyuncs.com）、Bucket、AccessKey 都要填');
      return;
    }
    if (_pass.text.isNotEmpty && _pass.text.length < 6) {
      toast(context, '加密口令至少 6 个字符');
      return;
    }
    final prefix = OssConfig.normalizePrefix(_prefix.text);
    if (_ossOn && (prefix.isEmpty || prefix == 'researchnote/')) {
      final ok = await confirm(
        context,
        '前缀和 ResearchNote 相同',
        '复盘数据要和 ResearchNote 的笔记分开存放，前缀会改成 reviewme/。',
        ok: '好的',
      );
      if (!ok) return;
      _prefix.text = 'reviewme/';
    }
    app.settings.set('device_name', _device.text.trim());
    await app.sync.saveConfig(ossEnabled: _ossOn, oss: _oss, passphrase: _pass.text);
    if (mounted) toast(context, '已保存。要获取其他设备的更新，请点立即同步');
    if (mounted) setState(() {});
  }

  Future<void> _applyCode(String code) async {
    final app = appOf(context, listen: false);
    final info = ConnectionCode.parse(code);
    if (info.extra['target'] == 'researchnote' && info.oss == null) {
      throw const FormatException('ReviewMe 使用 OSS，请扫描对应的二维码');
    }
    if (!await confirmPair(context, 'ReviewMe', const [],
        storage: info.oss != null, extra: info.extra.containsKey('llm') || info.passphrase.isNotEmpty)) {
      return;
    }
    if (!mounted) return;
    final msg = await app.applyConnectionCode(code);
    _loaded = false;
    if (!mounted) return;
    setState(_load);
    toast(context, msg);
  }

  Future<void> _showCode() async {
    final app = appOf(context, listen: false);
    var withPass = true, withLlm = true;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => FutureBuilder<String>(
          future: () async {
            final extra = withLlm ? {'llm': await app.llm.exportForConnection()} : <String, dynamic>{};
            return ConnectionCode.encode(app.sync.connectionInfo(includePassphrase: withPass, extra: extra));
          }(),
          builder: (c, snap) {
            final code = snap.data ?? '';
            return AlertDialog(
              title: const Text('本机连接码'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('在手机 ReviewMe 的 设置 › 同步 里扫码或粘贴，一次填好 OSS、口令和大模型。连接码等同密码，只发给自己的设备。'),
                      const SizedBox(height: 12),
                      if (code.isNotEmpty) QrView(code, size: 260),
                      CheckboxListTile(
                        value: withPass,
                        onChanged: (v) => setS(() => withPass = v ?? true),
                        title: const Text('包含加密口令'),
                      ),
                      CheckboxListTile(
                        value: withLlm,
                        onChanged: (v) => setS(() => withLlm = v ?? true),
                        title: const Text('包含大模型设置（含 API Key）'),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: code.isEmpty
                      ? null
                      : () {
                          Clipboard.setData(ClipboardData(text: code));
                          toast(context, '已复制连接码');
                        },
                  child: const Text('复制'),
                ),
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('关闭')),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final managed = app.sync.managed;
    if (managed != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('同步')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          ManagedSyncPanel(
            profile: managed,
            enabled: app.sync.automatic,
            onSync: () => app.sync.syncNow(),
            status: app.sync.stateText,
          ),
        ]),
      );
    }
    _load();
    final s = app.sync;
    Widget secretField(TextEditingController c, String label, {String? helper}) => TextField(
      controller: c,
      obscureText: !_showSecrets,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        suffixIcon: IconButton(
          icon: Icon(_showSecrets ? Icons.visibility_off : Icons.visibility),
          onPressed: () => setState(() => _showSecrets = !_showSecrets),
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('同步'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(onPressed: _save, child: const Text('保存')),
          ),
        ],
      ),
      body: PageBody(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(s.stateText),
                subtitle: Text('本机：${s.deviceName}。离线时照常记录。同一条记录在两台设备上同时修改，以后改的为准，文字会保留两个版本。'),
              ),
            ),
            SyncDelayTile(
              enabled: app.settings.autoSync,
              minutes: app.settings.syncMinutes,
              onChanged: (enabled, minutes) {
                app.settings.autoSync = enabled;
                app.settings.syncMinutes = minutes;
                app.sync.start();
                setState(() {});
              },
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.content_paste),
                  label: const Text('粘贴连接码'),
                  onPressed: () async {
                    final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
                    if (!context.mounted) return;
                    final code = ConnectionCode.looksLike(clip)
                        ? clip
                        : await promptText(
                            context,
                            '粘贴连接码',
                            hint: 'RN1.…（ReviewMe 或 ResearchNote 的都可以）',
                            multiline: true,
                          );
                    if (code != null && code.trim().isNotEmpty && context.mounted) {
                      await guarded(context, () => _applyCode(code));
                    }
                  },
                ),
                if (Platform.isAndroid)
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('扫码填写 OSS'),
                    onPressed: () async {
                      final code = await Navigator.of(context)
                          .push<String>(MaterialPageRoute(builder: (_) => const ScanPage()));
                      if (code != null && context.mounted) await guarded(context, () => _applyCode(code));
                    },
                  ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.qr_code),
                  label: const Text('显示本机连接码'),
                  onPressed: _showCode,
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.network_check),
                  label: const Text('测试连接'),
                  onPressed: () => guarded(context, () async {
                    final r = await s.test();
                    if (context.mounted) await infoDialog(context, '连接正常', r);
                  }),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.sync),
                  label: const Text('立即同步'),
                  onPressed: s.hasRemotes ? () => s.syncNow() : null,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'ResearchNote 的连接码可以直接粘贴：OSS 和大模型设置会一起导入，复盘数据存在同一个存储桶的 reviewme/ 前缀下，与笔记互不干扰。',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _device,
              decoration: InputDecoration(labelText: '本机名称', hintText: s.deviceName),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('阿里云 OSS 同步'),
              value: _ossOn,
              onChanged: (v) => setState(() => _ossOn = v),
            ),
            TextField(
              controller: _endpoint,
              decoration: const InputDecoration(labelText: 'Endpoint', hintText: 'oss-cn-beijing.aliyuncs.com'),
            ),
            TextField(
              controller: _bucket,
              decoration: const InputDecoration(labelText: 'Bucket'),
            ),
            TextField(
              controller: _akId,
              decoration: const InputDecoration(labelText: 'AccessKey ID'),
            ),
            secretField(_akSecret, 'AccessKey Secret'),
            TextField(
              controller: _prefix,
              decoration: const InputDecoration(labelText: '前缀', helperText: '默认 reviewme/，所有设备要一致'),
            ),
            const SizedBox(height: 12),
            secretField(_pass, '端到端加密口令', helper: '所有设备填同一个。OSS 上只存密文；忘了口令就无法解开云端数据（本机数据不受影响）'),
            if (s.cipherError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(s.cipherError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const Divider(height: 32),
            Row(
              children: [
                Text('已登记的设备', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                TextButton(
                  onPressed: () async {
                    final d = await s.devices();
                    if (mounted) setState(() => _devices = d);
                  },
                  child: const Text('刷新'),
                ),
              ],
            ),
            if (_devices != null)
              for (final d in _devices!)
                ListTile(
                  dense: true,
                  leading: Icon(d.platform == 'android' ? Icons.phone_android : Icons.computer),
                  title: Text('${d.name}${d.id == app.store.deviceId ? '（本机）' : ''}'),
                  subtitle: Text('最近同步 ${fmtShort(fromMs(d.lastSync))} · ${d.seq} 条改动'),
                ),
            if (s.log.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('同步记录', style: Theme.of(context).textTheme.titleSmall),
              for (final l in s.log.take(30)) Text(l, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}
