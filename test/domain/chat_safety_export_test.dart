import 'dart:io';

import 'package:cloudora/domain/chat/chat_export.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/domain/chat/link_safety.dart';
import 'package:cloudora/features/chat/chat_export_action.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_chat_gateway.dart';

void main() {
  group('LinkSafety', () {
    LinkRisk? one(String text) {
      final w = LinkSafety.check(text);
      return w.isEmpty ? null : w.single.risk;
    }

    test('ordinary links are not flagged', () {
      expect(
        LinkSafety.check('see https://example.com/page and https://t.me/x'),
        isEmpty,
      );
      expect(LinkSafety.check('no links here'), isEmpty);
      expect(LinkSafety.check('https://example.com/report.pdf'), isEmpty);
    });

    test('shorteners, IP addresses, look-alikes, hidden hosts, programs', () {
      expect(one('go https://bit.ly/abc now'), LinkRisk.shortener);
      expect(one('www.tinyurl.com/x'), LinkRisk.shortener);
      expect(one('http://192.168.1.5/login'), LinkRisk.ipAddress);
      expect(one('https://xn--pple-43d.com/'), LinkRisk.lookalikeDomain);
      expect(one('https://paypal.com@evil.example/login'), LinkRisk.hiddenHost);
      expect(one('https://files.example/setup.EXE'), LinkRisk.programFile);
    });

    test('trailing punctuation is not part of the link', () {
      final w = LinkSafety.check('Open (https://bit.ly/abc).');
      expect(w.single.url, 'https://bit.ly/abc');
    });

    test('each link is judged on its own', () {
      final w = LinkSafety.check(
        'https://example.com https://bit.ly/a http://1.2.3.4/',
      );
      expect(w.map((e) => e.risk), [LinkRisk.shortener, LinkRisk.ipAddress]);
    });

    test('file names: programs and double extensions', () {
      expect(LinkSafety.riskyFileName('setup.apk'), isTrue);
      expect(LinkSafety.riskyFileName('invoice.pdf.exe'), isTrue);
      expect(LinkSafety.riskyFileName('photo.jpg'), isFalse);
      expect(LinkSafety.riskyFileName('exe'), isFalse);
      expect(LinkSafety.riskyFileName('.exe'), isFalse);
      expect(LinkSafety.riskyFileName('name.'), isFalse);
    });
  });

  group('ChatTranscript', () {
    final msgs = [
      ChatMessage(
        id: 2,
        chatId: 1,
        senderName: '',
        outgoing: true,
        date: DateTime(2026, 1, 2, 9, 5),
        kind: MessageKind.text,
        text: 'a <b> & "c"\nline2',
      ),
      ChatMessage(
        id: 1,
        chatId: 1,
        senderName: 'Ann',
        outgoing: false,
        date: DateTime(2026, 1, 1, 8),
        kind: MessageKind.photo,
        text: 'look',
      ),
    ];

    test('text is oldest first and describes media', () {
      final t = ChatTranscript.text(msgs, title: 'Team');
      expect(t.startsWith('Team\n====\n'), isTrue);
      expect(
        t.indexOf('2026-01-01 08:00'),
        lessThan(t.indexOf('2026-01-02 09:05')),
      );
      expect(t, contains('Ann: [Photo] look'));
      expect(t, contains('Me: a <b> & "c"\n    line2'));
    });

    test('html escapes everything', () {
      final h = ChatTranscript.html(msgs, title: 'T<x>');
      expect(h, contains('<title>T&lt;x&gt;</title>'));
      expect(h, contains('a &lt;b&gt; &amp; &quot;c&quot;<br>line2'));
      expect(h, isNot(contains('<b> &')));
    });
  });

  group('ChatExportAction', () {
    late Directory dir;
    late FakeChatGateway g;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('chat_export');
      g = FakeChatGateway()
        ..pages = [for (var i = 230; i >= 1; i--) message(i, text: 'm$i')];
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('pages through the whole history and writes a file', () async {
      final r = await ChatExportAction(
        g,
        directory: () async => dir.path,
      ).run(1, 'My/Chat', ExportFormat.text, now: DateTime(2026, 3, 4));
      expect(r.count, 230);
      expect(r.truncated, isFalse);
      expect(r.path, '${dir.path}/My_Chat-20260304.txt');
      expect(File(r.path).readAsStringSync(), contains('m230'));
    });

    test('a second export does not overwrite the first', () async {
      final a = ChatExportAction(g, directory: () async => dir.path);
      final r1 = await a.run(
        1,
        'C',
        ExportFormat.html,
        now: DateTime(2026, 3, 4),
      );
      final r2 = await a.run(
        1,
        'C',
        ExportFormat.html,
        now: DateTime(2026, 3, 4),
      );
      expect(r2.path, isNot(r1.path));
      expect(r2.path, endsWith('(1).html'));
    });

    test('very long chats are cut and reported', () async {
      final r = await ChatExportAction(
        g,
        directory: () async => dir.path,
        maxMessages: 100,
      ).run(1, 'C', ExportFormat.text, now: DateTime(2026, 3, 4));
      expect(r.count, 100);
      expect(r.truncated, isTrue);
    });

    test('an empty chat still gives a file', () async {
      g.pages = [];
      final r = await ChatExportAction(
        g,
        directory: () async => dir.path,
      ).run(1, '', ExportFormat.text, now: DateTime(2026, 3, 4));
      expect(r.count, 0);
      expect(r.path, '${dir.path}/chat-20260304.txt');
    });
  });
}
