/// Telegram's own privacy settings (the same ones the official apps show
/// under Settings > Privacy and Security). Cloudora only reads and writes
/// them through the official API; it does not add any hiding of its own.
enum PrivacyKey {
  phoneNumber,
  findByPhone,
  lastSeen,
  profilePhoto,
  bio,
  birthdate,
  forwards,
  calls,
  peerToPeer,
  chatInvites,
  voiceMessages;

  /// Telegram only offers Everybody / My contacts for "find me by number".
  List<PrivacyAudience> get audiences => this == PrivacyKey.findByPhone
      ? const [PrivacyAudience.everybody, PrivacyAudience.contacts]
      : PrivacyAudience.values;
}

/// Who may see / do the thing.
enum PrivacyAudience { everybody, contacts, nobody }

abstract interface class PrivacyGateway {
  /// Current audience for [key].
  Future<PrivacyAudience> read(PrivacyKey key);

  /// Sets the audience for [key]. Per-user exceptions already set in the
  /// official app are kept.
  Future<void> write(PrivacyKey key, PrivacyAudience audience);
}

/// Pure mapping between TDLib privacy rules and [PrivacyAudience]; kept apart
/// from the gateway so it can be unit-tested without a client.
abstract final class PrivacyRules {
  static const _all = 'userPrivacySettingRuleAllowAll';
  static const _contacts = 'userPrivacySettingRuleAllowContacts';
  static const _exceptionTypes = <String>{
    'userPrivacySettingRuleAllowUsers',
    'userPrivacySettingRuleRestrictUsers',
    'userPrivacySettingRuleAllowChatMembers',
    'userPrivacySettingRuleRestrictChatMembers',
  };

  static String settingType(PrivacyKey key) => switch (key) {
    PrivacyKey.lastSeen => 'userPrivacySettingShowStatus',
    PrivacyKey.profilePhoto => 'userPrivacySettingShowProfilePhoto',
    PrivacyKey.phoneNumber => 'userPrivacySettingShowPhoneNumber',
    PrivacyKey.findByPhone => 'userPrivacySettingAllowFindingByPhoneNumber',
    PrivacyKey.bio => 'userPrivacySettingShowBio',
    PrivacyKey.birthdate => 'userPrivacySettingShowBirthdate',
    PrivacyKey.forwards => 'userPrivacySettingShowLinkInForwardedMessages',
    PrivacyKey.peerToPeer => 'userPrivacySettingAllowPeerToPeerCalls',
    PrivacyKey.chatInvites => 'userPrivacySettingAllowChatInvites',
    PrivacyKey.calls => 'userPrivacySettingAllowCalls',
    PrivacyKey.voiceMessages =>
      'userPrivacySettingAllowPrivateVoiceAndVideoNoteMessages',
  };

  /// First base rule wins: AllowAll, then AllowContacts, otherwise nobody.
  static PrivacyAudience audienceOf(List<dynamic> rules) {
    final types = [
      for (final r in rules)
        if (r is Map) r['@type'],
    ];
    if (types.contains(_all)) return PrivacyAudience.everybody;
    if (types.contains(_contacts)) return PrivacyAudience.contacts;
    return PrivacyAudience.nobody;
  }

  /// Rules to send: the user's existing exceptions first (TDLib applies
  /// exceptions before the base rule), then the base rule for [audience].
  static List<Map<String, dynamic>> rulesFor(
    PrivacyAudience audience,
    List<dynamic> existing,
  ) {
    final out = <Map<String, dynamic>>[
      for (final r in existing)
        if (r is Map && _exceptionTypes.contains(r['@type']))
          Map<String, dynamic>.from(r),
    ];
    out.add(<String, dynamic>{
      '@type': switch (audience) {
        PrivacyAudience.everybody => _all,
        PrivacyAudience.contacts => _contacts,
        PrivacyAudience.nobody => 'userPrivacySettingRuleRestrictAll',
      },
    });
    return out;
  }
}

/// Builds the privacy gateway for the signed-in account.
typedef PrivacyGatewayFactory = PrivacyGateway Function();
