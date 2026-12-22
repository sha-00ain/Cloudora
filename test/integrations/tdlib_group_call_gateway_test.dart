// ignore_for_file: close_sinks
import 'dart:async';

import 'package:cloudora/domain/calls/group_call.dart';
import 'package:cloudora/integrations/telegram/tdlib_group_call_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<Map<String, dynamic>> sent;
  late StreamController<Map<String, dynamic>> updates;
  late TdlibGroupCallGateway gateway;

  setUp(() {
    sent = [];
    updates = StreamController<Map<String, dynamic>>.broadcast();
    gateway = TdlibGroupCallGateway(
      request: (r, {timeout = const Duration(seconds: 30)}) async {
        sent.add(r);
        switch (r['@type']) {
          case 'getMe':
            return {'id': 42};
          case 'getUser':
            return {'first_name': 'Amy', 'last_name': 'Lee'};
          case 'getChat':
            return {
              'title': 'Team',
              'video_chat': {'group_call_id': r['chat_id'] == 1 ? 7 : 0},
            };
          case 'joinVideoChat':
            return {'text': '{"answer":1}'};
          case 'createVideoChat':
            return {'id': 9};
        }
        return {};
      },
      updates: updates.stream,
    );
  });

  tearDown(() => gateway.dispose());

  test('finds the running voice chat or null', () async {
    expect(await gateway.videoChatOf(1), 7);
    expect(await gateway.videoChatOf(2), isNull);
  });

  test('join sends the payload and returns the answer text', () async {
    final answer = await gateway.join(
      7,
      audioSource: 123,
      payload: '{"x":1}',
      muted: true,
    );
    expect(answer, '{"answer":1}');
    final join = sent.firstWhere((r) => r['@type'] == 'joinVideoChat');
    expect(join['group_call_id'], 7);
    expect((join['participant_id'] as Map)['user_id'], 42);
    final params = join['join_parameters'] as Map;
    expect(params['audio_source_id'], 123);
    expect(params['payload'], '{"x":1}');
    expect(params['is_muted'], isTrue);
  });

  test('createVideoChat returns the id', () async {
    expect(await gateway.createVideoChat(1, 'Hi'), 9);
  });

  test(
    'participant updates become events with names; source 0 means left',
    () async {
      final events = <GroupParticipantChanged>[];
      final sub = gateway.events
          .where((e) => e is GroupParticipantChanged)
          .cast<GroupParticipantChanged>()
          .listen(events.add);
      updates.add({
        '@type': 'updateGroupCallParticipant',
        'group_call_id': 7,
        'participant': {
          'participant_id': {'@type': 'messageSenderUser', 'user_id': 5},
          'audio_source_id': 321,
          'is_speaking': true,
        },
      });
      updates.add({
        '@type': 'updateGroupCallParticipant',
        'group_call_id': 7,
        'participant': {
          'participant_id': {'@type': 'messageSenderUser', 'user_id': 5},
          'audio_source_id': 0,
        },
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(events, hasLength(2));
      expect(events[0].participant.name, 'Amy Lee');
      expect(events[0].participant.audioSource, 321);
      expect(events[0].participant.speaking, isTrue);
      expect(events[0].left, isFalse);
      expect(events[1].left, isTrue);
      await sub.cancel();
    },
  );
}
