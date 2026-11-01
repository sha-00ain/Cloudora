import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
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

  static const _filesIndex = 1;

  /// The Files tab stays mounted (just hidden) so running transfers keep
  /// being tracked while the user looks at another tab.
  Widget _body() => Stack(
    fit: StackFit.expand,
    children: [
      Offstage(offstage: _index != _filesIndex, child: const FilesTab()),
      if (_index == 0) const AccountPage(),
      if (_index == 2) const SettingsPage(),
    ],
  );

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
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.selected),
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
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selected),
                  label: d.label,
                ),
            ],
          ),
        );
      },
    );
  }
}
