import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../data/io/background_keeper.dart';
import '../../domain/security/security_gateway.dart';
import '../../l10n/app_localizations.dart';
import '../security/notification_scopes_page.dart';
import 'appearance_page.dart';
import 'settings_controller.dart';
import 'settings_widgets.dart';

/// An on/off switch kept in [SettingsController] under [prefKey].
class PrefSwitch extends StatelessWidget {
  const PrefSwitch({
    required this.prefKey,
    required this.title,
    this.subtitle,
    this.fallback = false,
    super.key,
  });

  final String prefKey;
  final String title;
  final String? subtitle;
  final bool fallback;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return SwitchListTile(
      key: Key('pref-$prefKey'),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      value: s.flag(prefKey, fallback: fallback),
      onChanged: (v) => s.setPref(prefKey, v),
    );
  }
}

/// A row that opens a list of choices; the answer is stored as a number.
class PrefChoice extends StatelessWidget {
  const PrefChoice({
    required this.prefKey,
    required this.title,
    required this.options,
    this.fallback = 0,
    super.key,
  });

  final String prefKey;
  final String title;
  final List<String> options;
  final int fallback;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final i = s
        .number(prefKey, fallback: fallback)
        .clamp(0, options.length - 1);
    return ListTile(
      key: Key('pref-$prefKey'),
      title: Text(title),
      trailing: Text(
        options[i],
        style: TextStyle(color: Theme.of(context).colorScheme.primary),
      ),
      onTap: () async {
        final picked = await showDialog<int>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(title),
            children: [
              RadioGroup<int>(
                groupValue: i,
                onChanged: (v) => Navigator.pop(context, v),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var k = 0; k < options.length; k++)
                      RadioListTile<int>(
                        key: Key('pref-$prefKey-$k'),
                        value: k,
                        title: Text(options[k]),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
        if (picked != null) s.setPref(prefKey, picked);
      },
    );
  }
}

class _Slider extends StatelessWidget {
  const _Slider({
    required this.prefKey,
    required this.title,
    required this.min,
    required this.max,
    required this.fallback,
  });

  final String prefKey;
  final String title;
  final int min;
  final int max;
  final int fallback;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final v = s.number(prefKey, fallback: fallback).clamp(min, max);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          Row(
            children: [
              Expanded(
                child: Slider(
                  key: Key('pref-$prefKey'),
                  min: min.toDouble(),
                  max: max.toDouble(),
                  divisions: max - min,
                  value: v.toDouble(),
                  onChanged: (x) => s.setPref(prefKey, x.round()),
                ),
              ),
              SizedBox(width: 32, child: Text('$v')),
            ],
          ),
        ],
      ),
    );
  }
}

/// Telegram's "Chat Settings": message size and corners, chat list layout,
/// media and sound, and the "other" switches.
class ChatSettingsPage extends StatelessWidget {
  const ChatSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scope = AppScope.of(context);
    final s = scope.settings;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => SettingsSubPage(
        title: l.csTitle,
        children: [
          SettingsGroup(
            title: l.csMessageText,
            children: [
              _Slider(
                prefKey: 'chat.textSize',
                title: l.csTextSize,
                min: 12,
                max: 30,
                fallback: 16,
              ),
              _Slider(
                prefKey: 'chat.corners',
                title: l.csCorners,
                min: 0,
                max: 24,
                fallback: 12,
              ),
              SettingsRow(
                key: const Key('cs-appearance'),
                icon: Icons.palette_outlined,
                color: SettingsColors.orange,
                title: l.csWallpaperAndTheme,
                subtitle: l.csWallpaperAndThemeHint,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AppearancePage(),
                  ),
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: l.csChatList,
            children: [
              PrefChoice(
                prefKey: 'chat.listLines',
                title: l.csListView,
                options: [l.csTwoLines, l.csThreeLines],
              ),
              PrefChoice(
                prefKey: 'chat.swipe',
                title: l.csSwipeGesture,
                options: [
                  l.csSwipeArchive,
                  l.csSwipePin,
                  l.csSwipeMute,
                  l.csSwipeRead,
                  l.csSwipeDelete,
                  l.csSwipeFolder,
                ],
              ),
            ],
          ),
          SettingsGroup(
            children: [
              SwitchListTile(
                key: const Key('cs-auto-night'),
                title: Text(l.csAutoNight),
                subtitle: Text(l.csAutoNightHint),
                value: s.themeMode == ThemeMode.system,
                onChanged: (v) =>
                    s.setThemeMode(v ? ThemeMode.system : ThemeMode.light),
              ),
              PrefSwitch(
                prefKey: 'chat.inAppBrowser',
                title: l.csInAppBrowser,
                subtitle: l.csInAppBrowserHint,
              ),
              SettingsRow(
                key: const Key('cs-power'),
                icon: Icons.battery_saver_outlined,
                color: SettingsColors.orange,
                title: l.psTitle,
                subtitle: l.csAnimationsHint,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PowerSavingPage(),
                  ),
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: l.csMediaSound,
            children: [
              PrefSwitch(
                prefKey: 'media.tapNext',
                title: l.csTapNext,
                subtitle: l.csTapNextHint,
                fallback: true,
              ),
              PrefSwitch(
                prefKey: 'media.raiseListen',
                title: l.csRaiseListen,
                subtitle: l.csRaiseListenHint,
                fallback: true,
              ),
              PrefSwitch(
                prefKey: 'media.raiseSpeak',
                title: l.csRaiseSpeak,
                subtitle: l.csRaiseSpeakHint,
              ),
              PrefSwitch(
                prefKey: 'media.pauseRecord',
                title: l.csPauseRecord,
                subtitle: l.csPauseRecordHint,
                fallback: true,
              ),
              PrefSwitch(prefKey: 'media.pausePlay', title: l.csPausePlay),
            ],
          ),
          SettingsGroup(
            title: l.csOther,
            children: [
              PrefSwitch(
                prefKey: 'chat.directShare',
                title: l.csDirectShare,
                subtitle: l.csDirectShareHint,
                fallback: true,
              ),
              PrefSwitch(prefKey: 'chat.sendEnter', title: l.csSendEnter),
              PrefSwitch(
                prefKey: 'chat.privateKeyboard',
                title: l.csPrivateKeyboard,
                subtitle: l.csPrivateKeyboardHint,
              ),
              PrefChoice(
                prefKey: 'chat.units',
                title: l.csUnits,
                options: [l.csUnitsAuto, l.csUnitsKm, l.csUnitsMiles],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Telegram's "Power Saving" page.
class PowerSavingPage extends StatelessWidget {
  const PowerSavingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final s = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final mode = s.number('ps.mode');
        final label = mode == 0
            ? l.psOff
            : mode == 100
            ? l.psOn
            : l.psBelow(mode);
        return SettingsSubPage(
          title: l.psTitle,
          children: [
            SettingsGroup(
              title: l.psMode,
              children: [
                ListTile(
                  title: Text(label),
                  subtitle: Slider(
                    key: const Key('ps-mode'),
                    min: 0,
                    max: 100,
                    divisions: 10,
                    value: mode.clamp(0, 100).toDouble(),
                    onChanged: (v) => s.setPref('ps.mode', v.round()),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(
                    l.psModeHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: l.psOptions,
              children: [
                PrefSwitch(
                  prefKey: 'ps.stickers',
                  title: l.psStickers,
                  fallback: true,
                ),
                PrefSwitch(
                  prefKey: 'ps.emoji',
                  title: l.psEmoji,
                  fallback: true,
                ),
                PrefSwitch(
                  prefKey: 'ps.effects',
                  title: l.psEffects,
                  fallback: true,
                ),
                PrefSwitch(
                  prefKey: 'ps.calls',
                  title: l.psCalls,
                  fallback: true,
                ),
                PrefSwitch(
                  prefKey: 'ps.video',
                  title: l.psVideo,
                  fallback: true,
                ),
                PrefSwitch(prefKey: 'ps.gif', title: l.psGif, fallback: true),
                PrefSwitch(
                  prefKey: 'ps.particles',
                  title: l.psParticles,
                  fallback: true,
                ),
              ],
            ),
            SettingsGroup(
              children: [
                PrefSwitch(
                  prefKey: 'ps.smooth',
                  title: l.psSmooth,
                  subtitle: l.psSmoothHint,
                  fallback: true,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Telegram's "Notifications" page: what the app does when messages arrive.
class NotificationsSettingsPage extends StatelessWidget {
  const NotificationsSettingsPage({super.key});

  static const _repeatMinutes = [0, 5, 10, 30, 60, 120, 240];

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scope = AppScope.of(context);
    final s = scope.settings;
    final Object? tools = scope.securityFactory?.call();
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => SettingsSubPage(
        title: l.scopeTitle,
        children: [
          SettingsGroup(
            title: l.ntBackgroundTitle,
            children: [
              PrefSwitch(
                prefKey: 'notify.messages',
                title: l.ntMessages,
                fallback: true,
              ),
              PrefSwitch(
                prefKey: 'notify.preview',
                title: l.ntPreview,
                fallback: true,
              ),
              if (Platform.isAndroid)
                SwitchListTile(
                  key: const Key('nt-stay-connected'),
                  title: Text(l.ntStayConnected),
                  subtitle: Text(l.ntStayConnectedHint),
                  value: s.flag('bg.connect', fallback: true),
                  onChanged: (v) {
                    s.setPref('bg.connect', v);
                    unawaited(BackgroundKeeper.connection(v, 'Cloudora'));
                  },
                ),
            ],
          ),
          SettingsGroup(
            title: l.ntShowFrom,
            children: [
              PrefSwitch(
                prefKey: 'notif.allAccounts',
                title: l.ntAllAccounts,
                fallback: true,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  l.ntAllAccountsHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          if (scope.chatFactory != null)
            SettingsGroup(
              title: l.ntForChats,
              children: [
                SettingsRow(
                  key: const Key('nt-scopes'),
                  icon: Icons.notifications_outlined,
                  color: SettingsColors.red,
                  title: l.scopeTitle,
                  subtitle: l.ntForChatsHint,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => NotificationScopesPage(
                        gatewayFactory: scope.chatFactory!,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          SettingsGroup(
            title: l.ntCalls,
            children: [
              PrefChoice(
                prefKey: 'notif.callVibrate',
                title: l.ntVibrate,
                options: [l.ntDefault, l.ntShort, l.ntLong, l.ntOff],
              ),
              PrefChoice(
                prefKey: 'notif.ringtone',
                title: l.ntRingtone,
                options: [l.ntDefault, l.ntOff],
              ),
            ],
          ),
          SettingsGroup(
            title: l.ntBadge,
            children: [
              PrefSwitch(
                prefKey: 'notif.badge',
                title: l.ntShowBadge,
                fallback: true,
              ),
              PrefSwitch(prefKey: 'notif.badgeMuted', title: l.ntIncludeMuted),
              PrefSwitch(
                prefKey: 'notif.badgeCount',
                title: l.ntCountUnread,
                fallback: true,
              ),
            ],
          ),
          SettingsGroup(
            title: l.ntInApp,
            children: [
              PrefSwitch(
                prefKey: 'notif.inSounds',
                title: l.ntInSounds,
                fallback: true,
              ),
              PrefSwitch(
                prefKey: 'notif.inVibrate',
                title: l.ntInVibrate,
                fallback: true,
              ),
              PrefSwitch(
                prefKey: 'notif.inPreview',
                title: l.ntInPreview,
                fallback: true,
              ),
              PrefSwitch(
                prefKey: 'notif.chatSounds',
                title: l.ntChatSounds,
                fallback: true,
              ),
              PrefSwitch(
                prefKey: 'notif.popup',
                title: l.ntPopup,
                subtitle: l.ntPopupHint,
                fallback: true,
              ),
            ],
          ),
          SettingsGroup(
            title: l.ntEvents,
            children: [
              PrefSwitch(
                prefKey: 'notif.contactJoined',
                title: l.ntContactJoined,
                fallback: true,
              ),
              PrefSwitch(
                prefKey: 'notif.pinned',
                title: l.ntPinned,
                fallback: true,
              ),
            ],
          ),
          SettingsGroup(
            title: l.csOther,
            children: [
              PrefSwitch(
                prefKey: 'notif.keepAlive',
                title: l.ntKeepAlive,
                subtitle: l.ntKeepAliveHint,
                fallback: true,
              ),
              PrefSwitch(
                prefKey: 'notif.background',
                title: l.ntBackground,
                subtitle: l.ntBackgroundHint,
                fallback: true,
              ),
              PrefChoice(
                prefKey: 'notif.repeat',
                title: l.ntRepeat,
                fallback: 4,
                options: [
                  for (final m in _repeatMinutes)
                    m == 0 ? l.ntOff : l.ntMinutes(m),
                ],
              ),
            ],
          ),
          SettingsGroup(
            title: l.ntReset,
            children: [
              ListTile(
                key: const Key('nt-reset'),
                title: Text(l.ntResetAll),
                subtitle: Text(l.ntResetAllHint),
                onTap: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(l.ntResetAll),
                      content: Text(l.ntResetAllHint),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: Text(l.cancel),
                        ),
                        FilledButton(
                          key: const Key('nt-reset-confirm'),
                          onPressed: () => Navigator.pop(context, true),
                          child: Text(l.ntResetAll),
                        ),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  s.resetPrefs('notif.');
                  if (tools is AccountToolsGateway) {
                    await tools.resetNotifications();
                  }
                  messenger.showSnackBar(
                    SnackBar(content: Text(l.ntResetDone)),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Languages offered for message translation: code, native name, English name.
const translateLanguages = <(String, String, String)>[
  ('en', 'English', 'English'),
  ('ar', 'العربية', 'Arabic'),
  ('be', 'Беларуская', 'Belarusian'),
  ('bn', 'বাংলা', 'Bengali'),
  ('ca', 'Català', 'Catalan'),
  ('zh', '简体中文', 'Chinese (Simplified)'),
  ('zh-TW', '繁體中文', 'Chinese (Traditional)'),
  ('hr', 'Hrvatski', 'Croatian'),
  ('cs', 'Čeština', 'Czech'),
  ('nl', 'Nederlands', 'Dutch'),
  ('fr', 'Français', 'French'),
  ('de', 'Deutsch', 'German'),
  ('hi', 'हिन्दी', 'Hindi'),
  ('id', 'Bahasa Indonesia', 'Indonesian'),
  ('it', 'Italiano', 'Italian'),
  ('ja', '日本語', 'Japanese'),
  ('ko', '한국어', 'Korean'),
  ('ms', 'Bahasa Melayu', 'Malay'),
  ('fa', 'فارسی', 'Persian'),
  ('pl', 'Polski', 'Polish'),
  ('pt', 'Português', 'Portuguese'),
  ('ru', 'Русский', 'Russian'),
  ('es', 'Español', 'Spanish'),
  ('sv', 'Svenska', 'Swedish'),
  ('tr', 'Türkçe', 'Turkish'),
  ('uk', 'Українська', 'Ukrainian'),
  ('ur', 'اردو', 'Urdu'),
  ('uz', 'Oʻzbek', 'Uzbek'),
  ('vi', 'Tiếng Việt', 'Vietnamese'),
];

/// Telegram's "Translate Messages" settings with the language list.
class TranslateSettingsPage extends StatefulWidget {
  const TranslateSettingsPage({super.key});

  @override
  State<TranslateSettingsPage> createState() => _TranslateSettingsPageState();
}

class _TranslateSettingsPageState extends State<TranslateSettingsPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final s = AppScope.of(context).settings;
    final q = _search.text.trim().toLowerCase();
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final current = s.text('tr.lang', fallback: 'en');
        return Scaffold(
          appBar: AppBar(title: Text(l.trTitle)),
          body: ListView(
            padding: const EdgeInsets.all(Gaps.md),
            children: [
              SettingsGroup(
                title: l.trTitle,
                children: [
                  PrefSwitch(prefKey: 'tr.button', title: l.trButton),
                  SwitchListTile(
                    key: const Key('tr-entire'),
                    title: Text(l.trEntire),
                    value: s.autoTranslate,
                    onChanged: s.setAutoTranslate,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(
                      l.trHint,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
                child: TextField(
                  key: const Key('tr-search'),
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: l.trSearch,
                    isDense: true,
                  ),
                ),
              ),
              RadioGroup<String>(
                groupValue: current,
                onChanged: (v) {
                  if (v != null) {
                    s.setPref('tr.lang', v);
                  }
                },
                child: Column(
                  children: [
                    for (final lang in translateLanguages)
                      if (q.isEmpty ||
                          lang.$2.toLowerCase().contains(q) ||
                          lang.$3.toLowerCase().contains(q))
                        RadioListTile<String>(
                          key: Key('tr-lang-${lang.$1}'),
                          value: lang.$1,
                          title: Text(lang.$2),
                          subtitle: Text(lang.$3),
                        ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
