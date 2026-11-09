enum ChatKind { person, group, channel, savedMessages }

enum MessageKind { text, photo, video, audio, voice, document, sticker, other }

enum SendState { sent, sending, failed }

/// One row of the chat list.
final class ChatSummary {
  const ChatSummary({
    required this.id,
    required this.title,
    required this.kind,
    required this.lastKind,
    required this.lastText,
    required this.lastDate,
    required this.unread,
    required this.muted,
    required this.pinned,
    required this.order,
    required this.avatarFileId,
    required this.canSend,
  });

  final int id;
  final String title;
  final ChatKind kind;

  /// What the newest message is (for the "Photo" style label) and its text.
  final MessageKind? lastKind;
  final String lastText;
  final DateTime? lastDate;
  final int unread;
  final bool muted;
  final bool pinned;

  /// Sort key from Telegram (bigger = nearer the top).
  final int order;

  /// Small profile picture file, if any.
  final int? avatarFileId;

  /// False for broadcast channels.
  final bool canSend;
}

/// A file attached to a message.
final class ChatAttachment {
  const ChatAttachment({
    required this.fileId,
    required this.name,
    required this.size,
    required this.mime,
    this.previewFileId,
    this.width = 0,
    this.height = 0,
    this.durationSeconds = 0,
  });

  /// The full file.
  final int fileId;
  final String name;
  final int size;
  final String mime;

  /// A small picture to show in the bubble (photo size or video thumbnail).
  final int? previewFileId;
  final int width;
  final int height;
  final int durationSeconds;
}

final class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.chatId,
    required this.senderName,
    required this.outgoing,
    required this.date,
    required this.kind,
    required this.text,
    this.attachment,
    this.replyToId,
    this.state = SendState.sent,
  });

  final int id;
  final int chatId;
  final String senderName;
  final bool outgoing;
  final DateTime date;
  final MessageKind kind;

  /// Message text or the caption of a file.
  final String text;
  final ChatAttachment? attachment;
  final int? replyToId;
  final SendState state;

  ChatMessage copyWith({int? id, SendState? state, String? text}) =>
      ChatMessage(
        id: id ?? this.id,
        chatId: chatId,
        senderName: senderName,
        outgoing: outgoing,
        date: date,
        kind: kind,
        text: text ?? this.text,
        attachment: attachment,
        replyToId: replyToId,
        state: state ?? this.state,
      );
}

/// A person from the user's Telegram contacts.
final class ContactSummary {
  const ContactSummary({
    required this.userId,
    required this.name,
    this.username,
    this.phone,
    this.avatarFileId,
  });

  final int userId;
  final String name;
  final String? username;
  final String? phone;
  final int? avatarFileId;
}

/// One of the user's Telegram chat folders ("Work", "Family"...).
final class ChatFolder {
  const ChatFolder({required this.id, required this.title});

  final int id;
  final String title;
}

/// A message waiting to be sent at a later time (Telegram "scheduled message").
final class ScheduledMessage {
  const ScheduledMessage({
    required this.id,
    required this.chatId,
    required this.kind,
    required this.text,
    required this.sendAt,
  });

  final int id;
  final int chatId;
  final MessageKind kind;

  /// Text or caption; empty for media without a caption.
  final String text;
  final DateTime sendAt;
}
