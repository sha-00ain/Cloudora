import 'dart:async';

import '../../domain/calls/group_call.dart';
import 'td_transport.dart';

/// [GroupCallGateway] over TDLib: `getChat` (video_chat), `createVideoChat`,
/// `joinVideoChat`, `leaveGroupCall`, `loadGroupCallParticipants`,
/// `toggleGroupCallParticipantIsMuted` and the `updateGroupCall` /
/// `updateGroupCallParticipant` updates.
class TdlibGroupCallGateway implements GroupCallGateway {
  TdlibGroupCallGateway({
    required TdLongRequest request,
    required Stream<Map<String, dynamic>> updates,
  }) : _request = request {
    _sub = updates.listen(_onUpdate);
  }

  final TdLongRequest _request;
  final _events = StreamController<GroupCallEvent>.broadcast();
  final _names = <String, String>{};
  StreamSubscription<Map<String, dynamic>>? _sub;
  int? _me;

  @override
  Stream<GroupCallEvent> get events => _events.stream;

  Future<void> dispose() async {
    await _sub?.cancel();
    await _events.close();
  }

  Future<int> _myId() async {
    final cached = _me;
    if (cached != null) return cached;
    final me = await _request(<String, dynamic>{'@type': 'getMe'});
    final id = me['id'];
    if (id is! int) throw StateError('getMe returned no id');
    return _me = id;
  }

  Future<Map<String, dynamic>> _myParticipant() async => <String, dynamic>{
    '@type': 'messageSenderUser',
    'user_id': await _myId(),
  };

  static String keyOf(Object? sender) {
    if (sender is Map) {
      if (sender['user_id'] is int) return 'u${sender['user_id']}';
      if (sender['chat_id'] is int) return 'c${sender['chat_id']}';
    }
    return '';
  }

  Future<String> _nameOf(Object? sender) async {
    final key = keyOf(sender);
    if (key.isEmpty || sender is! Map) return '';
    final cached = _names[key];
    if (cached != null) return cached;
    try {
      if (sender['user_id'] is int) {
        final u = await _request(<String, dynamic>{
          '@type': 'getUser',
          'user_id': sender['user_id'],
        });
        return _names[key] = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'
            .trim();
      }
      final c = await _request(<String, dynamic>{
        '@type': 'getChat',
        'chat_id': sender['chat_id'],
      });
      return _names[key] = (c['title'] as String?) ?? '';
    } on Object {
      return '';
    }
  }

  @override
  Future<int?> videoChatOf(int chatId) async {
    final chat = await _request(<String, dynamic>{
      '@type': 'getChat',
      'chat_id': chatId,
    });
    final video = chat['video_chat'];
    final id = video is Map ? video['group_call_id'] : null;
    return id is int && id != 0 ? id : null;
  }

  @override
  Future<int> createVideoChat(int chatId, String title) async {
    final r = await _request(<String, dynamic>{
      '@type': 'createVideoChat',
      'chat_id': chatId,
      'title': title,
      'start_date': 0,
      'is_rtmp_stream': false,
    });
    final id = r['id'];
    if (id is! int) throw StateError('createVideoChat returned no id');
    return id;
  }

  @override
  Future<GroupCallInfo?> info(int groupCallId) async {
    try {
      return _mapCall(
        await _request(<String, dynamic>{
          '@type': 'getGroupCall',
          'group_call_id': groupCallId,
        }),
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<String> join(
    int groupCallId, {
    required int audioSource,
    required String payload,
    required bool muted,
    bool video = false,
  }) async {
    final r = await _request(<String, dynamic>{
      '@type': 'joinVideoChat',
      'group_call_id': groupCallId,
      'participant_id': await _myParticipant(),
      'join_parameters': <String, dynamic>{
        '@type': 'groupCallJoinParameters',
        'audio_source_id': audioSource,
        'payload': payload,
        'is_muted': muted,
        'is_my_video_enabled': video,
      },
      'invite_hash': '',
    });
    final text = r['text'];
    if (text is! String || text.isEmpty) {
      throw StateError('joinVideoChat returned no answer');
    }
    return text;
  }

  @override
  Future<void> setMyVideo(int groupCallId, bool enabled) async {
    await _request(<String, dynamic>{
      '@type': 'toggleGroupCallIsMyVideoEnabled',
      'group_call_id': groupCallId,
      'is_my_video_enabled': enabled,
    });
  }

  @override
  Future<String> startScreen(
    int groupCallId, {
    required int audioSource,
    required String payload,
  }) async {
    final r = await _request(<String, dynamic>{
      '@type': 'startGroupCallScreenSharing',
      'group_call_id': groupCallId,
      'audio_source_id': audioSource,
      'payload': payload,
    });
    final text = r['text'];
    if (text is! String || text.isEmpty) {
      throw StateError('startGroupCallScreenSharing returned no answer');
    }
    return text;
  }

  @override
  Future<void> endScreen(int groupCallId) async {
    await _request(<String, dynamic>{
      '@type': 'endGroupCallScreenSharing',
      'group_call_id': groupCallId,
    });
  }

  @override
  Future<void> leave(int groupCallId) async {
    await _request(<String, dynamic>{
      '@type': 'leaveGroupCall',
      'group_call_id': groupCallId,
    });
  }

  @override
  Future<void> loadParticipants(int groupCallId, {int limit = 100}) async {
    await _request(<String, dynamic>{
      '@type': 'loadGroupCallParticipants',
      'group_call_id': groupCallId,
      'limit': limit,
    });
  }

  @override
  Future<void> setMyMuted(int groupCallId, bool muted) async {
    await _request(<String, dynamic>{
      '@type': 'toggleGroupCallParticipantIsMuted',
      'group_call_id': groupCallId,
      'participant_id': await _myParticipant(),
      'is_muted': muted,
    });
  }

  @override
  Future<String> chatTitle(int chatId) async {
    try {
      final c = await _request(<String, dynamic>{
        '@type': 'getChat',
        'chat_id': chatId,
      });
      return (c['title'] as String?) ?? '';
    } on Object {
      return '';
    }
  }

  // ------------------------------------------------------------- updates

  void _onUpdate(Map<String, dynamic> u) {
    if (_events.isClosed) return;
    switch (u['@type']) {
      case 'updateGroupCall':
        final info = _mapCall(u['group_call']);
        if (info != null) _events.add(GroupCallChanged(info));
      case 'updateGroupCallParticipant':
        final id = u['group_call_id'];
        final p = u['participant'];
        if (id is int && p is Map) unawaited(_emitParticipant(id, p));
    }
  }

  Future<void> _emitParticipant(
    int groupCallId,
    Map<dynamic, dynamic> p,
  ) async {
    final sender = p['participant_id'];
    final key = keyOf(sender);
    if (key.isEmpty) return;
    final me = await _myId()
        .then<int?>((v) => v)
        .catchError((Object _) => null);
    final source = (p['audio_source_id'] as num?)?.toInt() ?? 0;
    final isMe = p['is_current_user'] == true || (me != null && key == 'u$me');
    final muted =
        p['is_muted_for_all_users'] == true ||
        (p['is_muted_for_current_user'] == true && !isMe);
    if (_events.isClosed) return;
    _events.add(
      GroupParticipantChanged(
        groupCallId,
        GroupParticipant(
          key: key,
          name: await _nameOf(sender),
          audioSource: source,
          speaking: p['is_speaking'] == true,
          muted: muted,
          isMe: isMe,
          video: _video(p['video_info']),
          screen: _video(p['screen_sharing_video_info']),
          screenAudioSource:
              (p['screen_sharing_audio_source_id'] as num?)?.toInt() ?? 0,
        ),
        left:
            source == 0 &&
            _video(p['video_info']) == null &&
            _video(p['screen_sharing_video_info']) == null,
      ),
    );
  }

  static GroupVideoInfo? _video(Object? raw) {
    if (raw is! Map) return null;
    final endpoint = raw['endpoint_id'];
    if (endpoint is! String || endpoint.isEmpty) return null;
    final groups = <({String semantics, List<int> ssrcs})>[];
    final list = raw['source_groups'];
    if (list is List) {
      for (final g in list.whereType<Map<dynamic, dynamic>>()) {
        final ids = g['source_ids'];
        groups.add((
          semantics: (g['semantics'] as String?) ?? '',
          ssrcs: ids is List
              ? ids.whereType<num>().map((e) => e.toInt()).toList()
              : const <int>[],
        ));
      }
    }
    return GroupVideoInfo(
      endpoint: endpoint,
      groups: groups,
      paused: raw['is_paused'] == true,
    );
  }

  static GroupCallInfo? _mapCall(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! int) return null;
    return GroupCallInfo(
      id: id,
      title: (raw['title'] as String?) ?? '',
      participantCount: (raw['participant_count'] as num?)?.toInt() ?? 0,
      active: raw['is_active'] != false,
      canManage: raw['can_be_managed'] == true,
      needsRejoin: raw['need_rejoin'] == true,
      canEnableVideo: raw['can_enable_video'] == true,
      rtmp: raw['is_rtmp_stream'] == true,
    );
  }
}
