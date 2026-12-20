import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';

/// A rounded card holding a column of settings rows.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({required this.children, this.title, super.key});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gaps.md),
      child: Card(
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Gaps.lg,
                  Gaps.md,
                  Gaps.lg,
                  Gaps.xs,
                ),
                child: Text(
                  title!,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// One row in Telegram's style: a coloured rounded square with an icon, a
/// title and a one-line hint.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    super.key,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing,
    );
  }
}

/// Colours of the menu icons (fixed, like Telegram's, not themed).
abstract final class SettingsColors {
  static const blue = Color(0xFF2F8FE0);
  static const orange = Color(0xFFF29A2E);
  static const green = Color(0xFF43B05C);
  static const teal = Color(0xFF1CADC4);
  static const indigo = Color(0xFF5B6CE0);
  static const purple = Color(0xFFA25CD6);
  static const red = Color(0xFFE5524E);
  static const grey = Color(0xFF7C8794);
}

/// Scaffold used by every settings sub-page.
class SettingsSubPage extends StatelessWidget {
  const SettingsSubPage({
    required this.title,
    required this.children,
    super.key,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(Gaps.md),
        children: children,
      ),
    ),
  );
}
