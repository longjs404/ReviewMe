import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reviewme/app_state.dart';
import 'package:reviewme/core/periods.dart';
import 'package:reviewme/services/linkhub.dart';
import 'package:rn_sync/rn_sync.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('rm_svc_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('LinkHub：登记、读活动、收件箱、写自己的活动', () {
    final app = AppState.forTest(p.join(tmp.path, 'a'));
    final hub = p.join(tmp.path, 'LinkHub');
    app.linkHub.save({'enabled': true, 'dir': hub});

    // LitDesk 写的活动
    LinkHub.writeJsonAtomic(p.join(hub, 'activity', 'litdesk', '2026-12.json'), {
      'format': 'linkhub-activity',
      'version': 1,
      'app': 'litdesk',
      'month': '2026-12',
      'updated': '2026-12-11T21:00:00+08:00',
      'days': {
        '2026-12-11': [
          {
            'id': 'read-1',
            'time': '21:00',
            'kind': 'read',
            'title': 'Kratzert 2019',
            'minutes': 40,
            'link': 'litdesk://paper?id=1',
          },
        ],
      },
    });
    // 收件箱：附注、信号、决策、一条发错的
    void item(String name, Map<String, dynamic> m) => LinkHub.writeJsonAtomic(p.join(hub, 'inbox', 'reviewme', name), {
      'format': 'linkhub-item',
      'version': 1,
      'to': 'reviewme',
      ...m,
    });
    item('a.json', {
      'id': 'n1',
      'from': 'researchnote',
      'kind': 'review_note',
      'title': '组会',
      'text': '讨论了 LSTM 结果',
      'created': '2026-12-11T10:00:00+08:00',
      'extra': {'period': 'day', 'date': '2026-12-11'},
    });
    item('b.json', {
      'id': 's1',
      'from': 'litdesk',
      'kind': 'signal',
      'title': '新数据集发布',
      'text': '…',
      'created': '2026-12-11T10:00:00+08:00',
    });
    item('c.json', {
      'id': 'd1',
      'from': 'litdesk',
      'kind': 'decision',
      'title': '换用 ERA5-Land',
      'created': '2026-12-11T10:00:00+08:00',
    });
    item('d.json', {'id': 'x1', 'from': 'litdesk', 'kind': 'paper', 'title': '不该发给我'});

    // 一条已提交的日复盘
    final t = app.repo.activeTemplate('day');
    app.repo.saveEntry('day', '2026-12-11', {'main_task': '写论文', 'next_first': '改图'}, const [], t.id);

    final r = app.linkHub.run(now: DateTime(2026, 12, 11, 22));
    expect(r.activities, 1);
    expect(r.notes, 1);
    expect(r.inbox, 2);
    expect(r.failed, 1);
    expect(r.ownWritten, greaterThanOrEqualTo(1));

    expect(File(p.join(hub, 'apps', 'reviewme.json')).existsSync(), isTrue);
    expect(app.repo.activities('2026-12-11', '2026-12-11').single.title, 'Kratzert 2019');
    expect(app.repo.notesFor('day', '2026-12-11').single.title, '组会');
    expect(app.repo.inboxCount, 2);
    expect(File(p.join(hub, 'inbox', 'reviewme', 'failed', 'd.json')).existsSync(), isTrue);
    expect(File(p.join(hub, 'inbox', 'reviewme', 'done', 'a.json')).existsSync(), isTrue);

    final own = jsonDecode(
      File(
        p.join(
          hub,
          'activity',
          'reviewme',
          '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}.json',
        ),
      ).readAsStringSync(),
    ) as Map;
    expect(own['format'], 'linkhub-activity');
    expect(jsonEncode(own['days']), contains('reviewme://review?period=day'));

    // 再跑一次：没有新东西，不重复导入
    final r2 = app.linkHub.run(now: DateTime(2026, 12, 11, 22, 1));
    expect(r2.activities + r2.notes + r2.inbox + r2.ownWritten, 0);
    expect(app.repo.activities('2026-12-11', '2026-12-11').length, 1);

    // 链接解析
    final l = AppLink.parse('reviewme://review?period=week&date=2026-12-11');
    expect(l, isA<LinkReview>());
    expect(keyFor('week', (l as LinkReview).date, app.repo.prefs.anchors), '2026-W50');
    expect(AppLink.parse('reviewme://decision?id=abc'), isA<LinkDecision>());
    expect(AppLink.parse('reviewme://quick'), isA<LinkQuick>());
    app.dispose();
  });

  test('空闲不联网，手动同步后不重复发操作，只有缺口需要补齐', () async {
    final remote = MemoryRemote();
    final app = AppState.forTest(p.join(tmp.path, 'quiet'));
    addTearDown(app.dispose);
    app.sync.testRemote = remote;
    expect(app.settings.syncMinutes, 30);
    app.settings.syncMinutes = 12;
    app.sync.start();
    expect(remote.requests, 0);
    final t = app.repo.activeTemplate('week');
    for (var i = 0; i < 3; i++) {
      app.repo.saveEntry('week', '2026-W50', {'output_main': '草稿$i'}, const ['论文'], t.id);
      await app.sync.syncNow();
    }
    expect(app.sync.pending, 0);
    final keys = remote.objects.keys.where((k) => k.startsWith(opsPrefix)).toList();
    expect(keys, hasLength(3));
    final last = remote.objects[keys.last];
    remote.objects.remove(keys[1]);
    await app.sync.syncNow();
    expect(remote.objects[keys.last], same(last));
    expect(remote.objects.containsKey(keys[1]), isTrue);
    await app.sync.syncNow();
    expect(app.sync.lastResult!.pushed, 0);
    final before = remote.requests;
    app.sync.start();
    await Future<void>.delayed(Duration.zero);
    expect(remote.requests, before);
  });

  test('两台设备经 OSS（内存模拟）加密同步', () async {
    final remote = MemoryRemote();
    final a = AppState.forTest(p.join(tmp.path, 'a'));
    final b = AppState.forTest(p.join(tmp.path, 'b'));
    for (final s in [a, b]) {
      s.sync.testRemote = remote;
      await s.sync.saveConfig(ossEnabled: false, passphrase: 'correct horse');
    }
    final t = a.repo.activeTemplate('week');
    a.repo.saveEntry('week', '2026-W50', {'output_main': '完成第三章'}, const ['论文'], t.id);
    await a.sync.syncNow();
    await b.sync.syncNow();
    expect(b.repo.entry('week', '2026-W50')?.answers['output_main'], '完成第三章');
    expect(b.repo.entry('week', '2026-W50')?.tags, ['论文']);

    // 种子数据不会重复：两边模板数相同
    expect(b.repo.templatesFor('week').length, a.repo.templatesFor('week').length);

    // 云端不是明文
    final all = remote.objects.values.map((v) => utf8.decode(v, allowMalformed: true)).join();
    expect(all.contains('完成第三章'), isFalse);
    a.dispose();
    b.dispose();
  });

  test('备份与恢复（加密）', () async {
    final a = AppState.forTest(p.join(tmp.path, 'a'));
    await a.sync.saveConfig(ossEnabled: false, passphrase: 'backup-pass');
    a.backup.save({'encrypt': true});
    final t = a.repo.activeTemplate('month');
    a.repo.saveEntry('month', '2026-12', {'output_main': '投稿'}, const [], t.id);
    final path = await a.backup.runNow();
    final bytes = File(path).readAsBytesSync();

    final b = AppState.forTest(p.join(tmp.path, 'b'));
    await expectLater(b.backup.restore(bytes), throwsA(anything));
    final n = await b.backup.restore(bytes, passphrase: 'backup-pass');
    expect(n, greaterThan(0));
    expect(b.repo.entry('month', '2026-12')?.answers['output_main'], '投稿');
    a.dispose();
    b.dispose();
  });
}
