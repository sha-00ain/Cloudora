import '../../domain/profile/profile_gateway.dart';
import 'td_transport.dart';

/// [ProfileGateway] over TDLib (`getMe`, `getUserFullInfo`, `setName`,
/// `setBio`, `setUsername`, `setProfilePhoto`, `getAccountTtl`,
/// `setAccountTtl`).
class TdlibProfileGateway implements ProfileGateway {
  TdlibProfileGateway({required TdLongRequest request}) : _request = request;

  final TdLongRequest _request;

  Future<Map<String, dynamic>> _send(
    Map<String, dynamic> req, {
    Duration? timeout,
  }) async {
    try {
      return timeout == null
          ? await _request(req)
          : await _request(req, timeout: timeout);
    } on TdError catch (e) {
      throw ProfileException(mapProfileError(e.message));
    }
  }

  /// Telegram's error texts, reduced to the few the UI explains.
  static ProfileError mapProfileError(String message) {
    final m = message.toUpperCase();
    if (m.contains('USERNAME_OCCUPIED') || m.contains('USERNAME_PURCHASE')) {
      return ProfileError.usernameTaken;
    }
    if (m.contains('USERNAME_INVALID') || m.contains('USERNAME_NOT_MODIFIED')) {
      return ProfileError.usernameInvalid;
    }
    if (m.contains('FIRSTNAME') ||
        m.contains('LASTNAME') ||
        m.contains('FIRST_NAME')) {
      return ProfileError.nameInvalid;
    }
    if (m.contains('ABOUT_TOO_LONG') || m.contains('BIO')) {
      return ProfileError.bioInvalid;
    }
    if (m.contains('PHOTO') || m.contains('IMAGE')) {
      return ProfileError.photoInvalid;
    }
    return ProfileError.unknown;
  }

  /// `bio` is a `formattedText` in current TDLib and a plain string in older
  /// versions; both are accepted.
  static String bioText(Object? bio) {
    if (bio is String) return bio;
    if (bio is Map && bio['text'] is String) return bio['text'] as String;
    return '';
  }

  @override
  Future<ProfileDetails> load() async {
    final me = await _send(<String, dynamic>{'@type': 'getMe'});
    final id = me['id'];
    var bio = '';
    if (id is int) {
      try {
        final full = await _send(<String, dynamic>{
          '@type': 'getUserFullInfo',
          'user_id': id,
        });
        bio = bioText(full['bio']);
      } on ProfileException {
        // The profile is still useful without the bio.
      }
    }
    final usernames = me['usernames'];
    final active = usernames is Map ? usernames['active_usernames'] : null;
    final phone = '${me['phone_number'] ?? ''}';
    return ProfileDetails(
      firstName: '${me['first_name'] ?? ''}',
      lastName: '${me['last_name'] ?? ''}',
      username: active is List && active.isNotEmpty ? '${active.first}' : '',
      phone: phone.isEmpty ? '' : '+$phone',
      bio: bio,
    );
  }

  @override
  Future<void> setName(String firstName, String lastName) async {
    await _send(<String, dynamic>{
      '@type': 'setName',
      'first_name': firstName,
      'last_name': lastName,
    });
  }

  @override
  Future<void> setBio(String bio) async {
    await _send(<String, dynamic>{'@type': 'setBio', 'bio': bio});
  }

  @override
  Future<void> setUsername(String username) async {
    await _send(<String, dynamic>{
      '@type': 'setUsername',
      'username': username,
    });
  }

  @override
  Future<void> setPhoto(String path) async {
    await _send(<String, dynamic>{
      '@type': 'setProfilePhoto',
      'photo': <String, dynamic>{
        '@type': 'inputChatPhotoStatic',
        'photo': <String, dynamic>{'@type': 'inputFileLocal', 'path': path},
      },
      'is_public': false,
    }, timeout: const Duration(minutes: 2));
  }

  @override
  Future<int> accountTtlDays() async {
    final r = await _send(<String, dynamic>{'@type': 'getAccountTtl'});
    return (r['days'] as num?)?.toInt() ?? 365;
  }

  @override
  Future<void> setAccountTtlDays(int days) async {
    await _send(<String, dynamic>{
      '@type': 'setAccountTtl',
      'ttl': <String, dynamic>{'@type': 'accountTtl', 'days': days},
    });
  }
}
