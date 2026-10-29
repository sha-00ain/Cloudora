import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../l10n/app_localizations.dart';

/// Honest placeholder: no fake files, no fake storage figures.
class FilesPlannedPage extends StatelessWidget {
  const FilesPlannedPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Gaps.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.folder_open_outlined,
                size: 56,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: Gaps.md),
              Chip(label: Text(l.plannedBadge)),
              const SizedBox(height: Gaps.sm),
              Text(
                l.filesPlannedTitle,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Gaps.sm),
              Text(l.filesPlannedBody, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
