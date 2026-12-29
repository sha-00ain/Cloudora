import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../../app/app_edition.dart';
import '../../app/app_scope.dart';
import '../../domain/auth/auth_state.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../l10n/app_localizations.dart';
import '../../data/io/background_keeper.dart';
import '../../data/io/system_notifier.dart';
import '../chat/chats_tab.dart';
import '../chat/message_notifier.dart';
import '../chat/contacts_page.dart';
import '../files/files_tab.dart';
import '../gallery/gallery_tab.dart';
import '../privacy/safety_pages.dart';
import '../settings/settings_page.dart';
import 'account_page.dart';
import 'photos_shell.dart';

enum _Tab { gallery, chats, contacts, drive, profile, settings }

/// Authenticated shell. Wide windows (Windows desktop, tablets) get a
/// persistent navigation rail; narrow screens get a bottom bar.
///
/// Cloudora Drive: Gallery, Drive, Profile (Settings is inside Profile).
/// Cloudora (Drive + Chat): Chats, Contacts, Drive, Profile, Settings.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const double _wideBreakpoint = 840;
  var _index = 0;
  var _unread = 0;
  ChatGateway? _chat;
  MessageNotifier? _notifier;
  var _chatReady = false;

  bool get _hasChat =>
      AppEdition.current.hasChat && AppScope.of(context).chatFactory != null;

  bool get _hasGallery =>
      !AppEdition.current.hasChat && AppScope.of(context).mediaScanner != null;

  List<_Tab> get _tabs => [
    if (_hasGallery) _Tab.gallery,
    if (_hasChat) ...[_Tab.chats, _Tab.contacts],
    _Tab.drive,
    // Like Telegram: Settings, then Profile. Cloudora Drive keeps Settings
    // inside Profile.
    if (AppEdition.current.hasChat) _Tab.settings,
    _Tab.profile,
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_chatReady) return;
    _chatReady = true;
    _rememberAccount();
    if (_hasChat) {
      _chat = AppScope.of(context).chatFactory!();
      _startNotifier(AppScope.of(context));
    }
  }

  void _startNotifier(AppScope scope) {
    final settings = scope.settings;
    _notifier = MessageNotifier(
      gateway: _chat!,
      notifier: platformSystemNotifier(),
      enabled: () => settings.flag('notify.messages', fallback: true),
      showPreview: () => settings.flag('notify.preview', fallback: true),
      restriction: () => ParentalControl(settings).restriction,
    )..start();
    // Like Telegram without Google services: stay connected by default on Android.
    if (Platform.isAndroid && settings.flag('bg.connect', fallback: true)) {
      unawaited(const ChannelSystemNotifier().requestPermission());
      unawaited(BackgroundKeeper.connection(true, 'Cloudora'));
    }
  }

  /// Keeps the account list's name/number current as soon as the shell shows.
  void _rememberAccount() {
    final scope = AppScope.of(context);
    final accounts = scope.accounts;
    final state = scope.auth.state;
    if (accounts == null || state is! AuthAuthorized) return;
    final info = state.account;
    if (info == null) return;
    unawaited(
      accounts.rememberActive(label: info.displayName, phone: info.phoneNumber),
    );
  }

  @override
  void dispose() {
    _notifier?.dispose();
    unawaited(_chat?.dispose());
    super.dispose();
  }

  /// The Drive and Chats tabs stay mounted (just hidden) so running transfers
  /// and live chat updates keep working while another tab is open.
  Widget _body(List<_Tab> tabs) {
    final current = tabs[_index.clamp(0, tabs.length - 1)];
    final chat = _chat;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (tabs.contains(_Tab.gallery))
          Offstage(
            key: const ValueKey('gallery'),
            offstage: current != _Tab.gallery,
            child: const GalleryTab(),
          ),
        Offstage(
          key: const ValueKey('drive'),
          offstage: current != _Tab.drive,
          child: const FilesTab(),
        ),
        if (chat != null)
          Offstage(
            key: const ValueKey('chats'),
            offstage: current != _Tab.chats,
            child: ChatsTab(
              gateway: chat,
              onUnread: (n) {
                setState(() => _unread = n);
                unawaited(
                  AppScope.maybeOf(context)?.accounts?.rememberUnread(n),
                );
              },
            ),
          ),
        if (chat != null && current == _Tab.contacts)
          ContactsPage(key: const ValueKey('contacts'), gateway: chat),
        if (current == _Tab.profile)
          const AccountPage(key: ValueKey('profile')),
        if (current == _Tab.settings)
          const ParentalGate(key: ValueKey('settings'), child: SettingsPage()),
      ],
    );
  }

  ({IconData icon, IconData selected, String label}) _destination(
    _Tab tab,
    AppLocalizations l,
  ) => switch (tab) {
    _Tab.gallery => (
      icon: Icons.photo_library_outlined,
      selected: Icons.photo_library,
      label: l.navGallery,
    ),
    _Tab.chats => (
      icon: Icons.chat_bubble_outline,
      selected: Icons.chat_bubble,
      label: l.navChats,
    ),
    _Tab.contacts => (
      icon: Icons.people_outline,
      selected: Icons.people,
      label: l.navContacts,
    ),
    _Tab.drive => (
      icon: Icons.cloud_outlined,
      selected: Icons.cloud,
      label: l.navFiles,
    ),
    _Tab.profile => (
      icon: Icons.account_circle_outlined,
      selected: Icons.account_circle,
      label: l.navAccount,
    ),
    _Tab.settings => (
      icon: Icons.settings_outlined,
      selected: Icons.settings,
      label: l.navSettings,
    ),
  };

  Widget _icon(_Tab tab, IconData icon) {
    final w = Icon(icon);
    if (tab != _Tab.chats || _unread == 0) return w;
    return Badge(label: Text(_unread > 99 ? '99+' : '$_unread'), child: w);
  }

  @override
  Widget build(BuildContext context) {
    // Cloudora Drive has its own Google-Photos-style front page.
    if (!AppEdition.current.hasChat) return const PhotosShell();
    final l = AppLocalizations.of(context);
    final tabs = _tabs;
    final index = _index.clamp(0, tabs.length - 1);
    final body = SafeArea(bottom: false, child: _body(tabs));

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= _wideBreakpoint) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final t in tabs)
                      NavigationRailDestination(
                        icon: _icon(t, _destination(t, l).icon),
                        selectedIcon: _icon(t, _destination(t, l).selected),
                        label: Text(_destination(t, l).label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            ),
          );
        }
        return Scaffold(
          body: body,
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Material(
              key: const Key('floating-nav'),
              elevation: 3,
              color: Theme.of(context).colorScheme.surfaceContainer,
              shadowColor: Colors.black54,
              borderRadius: BorderRadius.circular(28),
              clipBehavior: Clip.antiAlias,
              child: NavigationBarTheme(
                data: NavigationBarThemeData(
                  height: 64,
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  indicatorShape: const StadiumBorder(),
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                ),
                child: NavigationBar(
                  selectedIndex: index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  destinations: [
                    for (final t in tabs)
                      NavigationDestination(
                        icon: _icon(t, _destination(t, l).icon),
                        selectedIcon: _icon(t, _destination(t, l).selected),
                        label: _destination(t, l).label,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
