/// A video stream of a participant: its endpoint and ssrc groups.
final class GroupVideoInfo {
  const GroupVideoInfo({
    required this.endpoint,
    required this.groups,
    this.paused = false,
  });
  final String endpoint;
  final bool paused;
  final List<({String semantics, List<int> ssrcs})> groups;
}

/// One person in a voice chat.
final class GroupParticipant {
  const GroupParticipant({
    required this.key,
    required this.name,
    required this.audioSource,
    this.speaking = false,
    this.muted = false,
    this.isMe = false,
    this.video,
    this.screen,
    this.screenAudioSource = 0,
  });

  /// Camera video, when they send it.
  final GroupVideoInfo? video;

  /// Screen sharing, when they share their screen.
  final GroupVideoInfo? screen;
  final int screenAudioSource;

  /// Stable id of the sender (`u<id>` for a user, `c<id>` for a chat).
  final String key;
  final String name;

  /// The ssrc their audio uses (0 when they only listen).
  final int audioSource;
  final bool speaking;
  final bool muted;
  final bool isMe;

  GroupParticipant copyWith({
    String? name,
    int? audioSource,
    bool? speaking,
    bool? muted,
  }) => GroupParticipant(
    key: key,
    name: name ?? this.name,
    audioSource: audioSource ?? this.audioSource,
    speaking: speaking ?? this.speaking,
    muted: muted ?? this.muted,
    isMe: isMe,
    video: video,
    screen: screen,
    screenAudioSource: screenAudioSource,
  );
}

/// What Telegram says about a voice chat.
final class GroupCallInfo {
  const GroupCallInfo({
    required this.id,
    this.title = '',
    this.participantCount = 0,
    this.active = true,
    this.canManage = false,
    this.needsRejoin = false,
    this.canEnableVideo = false,
    this.rtmp = false,
  });

  /// Telegram allows video in this chat.
  final bool canEnableVideo;

  /// A live stream (RTMP) rather than a normal voice chat.
  final bool rtmp;
  final int id;
  final String title;
  final int participantCount;
  final bool active;
  final bool canManage;
  final bool needsRejoin;
}

sealed class GroupCallEvent {
  const GroupCallEvent();
}

final class GroupCallChanged extends GroupCallEvent {
  const GroupCallChanged(this.info);
  final GroupCallInfo info;
}

final class GroupParticipantChanged extends GroupCallEvent {
  const GroupParticipantChanged(
    this.groupCallId,
    this.participant, {
    this.left = false,
  });
  final int groupCallId;
  final GroupParticipant participant;

  /// The participant left (audio source 0 and no longer listed).
  final bool left;
}

/// Telegram's voice chat signalling (TDLib). The audio is the group engine's
/// job (lib/data/io/group_call_engine.dart).
abstract interface class GroupCallGateway {
  Stream<GroupCallEvent> get events;

  /// The running voice chat of a group or channel, or null when there is none.
  Future<int?> videoChatOf(int chatId);

  /// Starts a voice chat (needs admin rights); returns its id.
  Future<int> createVideoChat(int chatId, String title);

  Future<GroupCallInfo?> info(int groupCallId);

  /// Joins and returns Telegram's answer for the media engine.
  Future<String> join(
    int groupCallId, {
    required int audioSource,
    required String payload,
    required bool muted,
    bool video = false,
  });

  /// Tells Telegram the camera is on or off after joining.
  Future<void> setMyVideo(int groupCallId, bool enabled);

  /// Starts screen sharing; returns Telegram's answer for the screen instance.
  Future<String> startScreen(
    int groupCallId, {
    required int audioSource,
    required String payload,
  });

  Future<void> endScreen(int groupCallId);

  Future<void> leave(int groupCallId);

  /// Asks Telegram to send the people in the chat (arrive as events).
  Future<void> loadParticipants(int groupCallId, {int limit = 100});

  Future<void> setMyMuted(int groupCallId, bool muted);

  Future<String> chatTitle(int chatId);
}
