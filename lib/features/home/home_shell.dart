import 'package:flutter/material.dart';

import '../../app/app_edition.dart';
import '../../app/app_scope.dart';
import '../../l10n/app_localizations.dart';
import '../chat/chats_tab.dart';
import '../settings/settings_page.dart';
import 'account_page.dart';
import '../files/files_tab.dart';

/// Authenticated shell. Wide windows (Windows desktop, tablets) get a
/// persistent navigation rail; narrow screens get a bottom bar.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const double _wideBreakpoint = 840;
  var _index = 0;
  var _unread = 0;

  static const _filesIndex = 1;

  bool get _hasChat =>
      AppEdition.current.hasChat && AppScope.of(context).chatFactory != null;
  int get _chatsIndex => 2;
  int get _settingsIndex => _hasChat ? 3 : 2;

  /// The Files tab stays mounted (just hidden) so running transfers keep
  /// being tracked while the user looks at another tab.
  Widget _body() => Stack(
    fit: StackFit.expand,
    children: [
      Offstage(offstage: _index != _filesIndex, child: const FilesTab()),
      if (_hasChat)
        Offstage(
          key: const ValueKey('chats'),
          offstage: _index != _chatsIndex,
          child: ChatsTab(onUnread: (n) => setState(() => _unread = n)),
        ),
      if (_index == 0) const AccountPage(),
      if (_index == _settingsIndex) const SettingsPage(),
    ],
  );

  Widget _icon(IconData icon, String label, AppLocalizations l) {
    final w = Icon(icon);
    if (label != l.navChats || _unread == 0) return w;
    return Badge(label: Text(_unread > 99 ? '99+' : '$_unread'), child: w);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final destinations = <({IconData icon, IconData selected, String label})>[
      (
        icon: Icons.account_circle_outlined,
        selected: Icons.account_circle,
        label: l.navAccount,
      ),
      (
        icon: Icons.folder_outlined,
        selected: Icons.folder,
        label: l.navFiles,
      ),
      if (_hasChat)
        (
          icon: Icons.chat_bubble_outline,
          selected: Icons.chat_bubble,
          label: l.navChats,
        ),
      (
        icon: Icons.settings_outlined,
        selected: Icons.settings,
        label: l.navSettings,
      ),
    ];

    final body = SafeArea(child: _body());

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= _wideBreakpoint) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final d in destinations)
                      NavigationRailDestination(
                        icon: _icon(d.icon, d.label, l),
                        selectedIcon: _icon(d.selected, d.label, l),
                        label: Text(d.label),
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
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (final d in destinations)
                NavigationDestination(
                  icon: _icon(d.icon, d.label, l),
                  selectedIcon: _icon(d.selected, d.label, l),
                  label: d.label,
                ),
            ],
          ),
        );
      },
    );
  }
}
