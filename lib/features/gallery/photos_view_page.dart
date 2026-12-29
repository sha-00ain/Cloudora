import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../l10n/app_localizations.dart';

/// "Photos view": how the grid looks (layout, dates, backup marks).
class PhotosViewPage extends StatelessWidget {
  const PhotosViewPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final settings = AppScope.of(context).settings;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.photosViewTitle)),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final layout = settings.text('photos.layout', fallback: 'day');
          Widget option(String id, IconData icon, String label) {
            final on = layout == id;
            return Expanded(
              child: InkWell(
                key: Key('photos-layout-$id'),
                borderRadius: BorderRadius.circular(20),
                onTap: () => settings.setPref('photos.layout', id),
                child: Container(
                  height: 84,
                  decoration: BoxDecoration(
                    color: on
                        ? theme.colorScheme.secondaryContainer
                        : theme.colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon),
                      const SizedBox(height: 6),
                      Text(label, style: theme.textTheme.labelMedium),
                    ],
                  ),
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.all(Gaps.md),
            children: [
              Text(l.photosLayout, style: theme.textTheme.titleSmall),
              const SizedBox(height: Gaps.sm),
              Row(
                children: [
                  option(
                    'comfortable',
                    Icons.crop_square,
                    l.photosLayoutComfortable,
                  ),
                  const SizedBox(width: Gaps.xs),
                  option('day', Icons.grid_view, l.photosLayoutDay),
                  const SizedBox(width: Gaps.xs),
                  option('month', Icons.grid_on, l.photosLayoutMonth),
                ],
              ),
              const SizedBox(height: Gaps.md),
              SwitchListTile(
                key: const Key('photos-show-dates'),
                title: Text(l.photosShowDates),
                value: settings.flag('photos.dates', fallback: true),
                onChanged: (v) => settings.setPref('photos.dates', v),
              ),
              SwitchListTile(
                key: const Key('photos-show-cloud'),
                title: Text(l.photosShowCloud),
                subtitle: Text(l.photosShowCloudHint),
                value: settings.flag('photos.cloudIcons', fallback: true),
                onChanged: (v) => settings.setPref('photos.cloudIcons', v),
              ),
            ],
          );
        },
      ),
    );
  }
}
