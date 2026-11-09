/// The user's own Telegram profile.
final class ProfileDetails {
  const ProfileDetails({
    this.firstName = '',
    this.lastName = '',
    this.username = '',
    this.phone = '',
    this.bio = '',
  });

  final String firstName;
  final String lastName;

  /// Without the leading `@`; empty when none is set.
  final String username;

  /// With the leading `+`; empty when hidden/unknown.
  final String phone;
  final String bio;

  String get displayName => '$firstName $lastName'.trim();
}

enum ProfileError {
  usernameTaken,
  usernameInvalid,
  nameInvalid,
  bioInvalid,
  photoInvalid,
  unknown,
}

final class ProfileException implements Exception {
  const ProfileException(this.kind);
  final ProfileError kind;

  @override
  String toString() => 'ProfileException($kind)';
}

abstract interface class ProfileGateway {
  Future<ProfileDetails> load();
  Future<void> setName(String firstName, String lastName);
  Future<void> setBio(String bio);

  /// An empty [username] removes it.
  Future<void> setUsername(String username);

  /// Sets the profile photo from a local image file.
  Future<void> setPhoto(String path);

  /// Days of inactivity after which Telegram deletes the account.
  Future<int> accountTtlDays();
  Future<void> setAccountTtlDays(int days);
}

typedef ProfileGatewayFactory = ProfileGateway Function();
