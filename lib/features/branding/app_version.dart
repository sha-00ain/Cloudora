import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app/app_config.dart';
import '../../l10n/app_localizations.dart';

/// The version and build number of the installed app, read from the package
/// metadata (not hardcoded). Falls back to the build-time value.
Future<String> loadAppVersion() async {
  try {
    final info = await PackageInfo.fromPlatform();
    if (info.version.isEmpty) return AppConfig.appVersion;
    return info.buildNumber.isEmpty
        ? info.version
        : '${info.version}+${info.buildNumber}';
  } on Object {
    return AppConfig.appVersion;
  }
}

class AppVersionText extends StatefulWidget {
  const AppVersionText({this.style, super.key});
  final TextStyle? style;

  @override
  State<AppVersionText> createState() => _AppVersionTextState();
}

class _AppVersionTextState extends State<AppVersionText> {
  late final Future<String> _version = loadAppVersion();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FutureBuilder<String>(
      future: _version,
      builder: (context, snap) => Text(
        l.versionLabel(snap.data ?? AppConfig.appVersion),
        style: widget.style,
      ),
    );
  }
}
