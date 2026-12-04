import 'package:url_launcher/url_launcher.dart';

/// Opens a link or another app outside Cloudora.
abstract interface class ExternalLauncher {
  Future<bool> open(Uri uri);
}

class SystemLauncher implements ExternalLauncher {
  const SystemLauncher();

  @override
  Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }
}
