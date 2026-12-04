import 'dart:io';

import '../../data/io/url_fetcher.dart';
import 'files_controller.dart';

enum UrlUploadResult { started, badUrl, http, tooLarge, network }

/// "Upload from a link": downloads to a temp folder, then queues the upload.
class UrlUpload {
  UrlUpload(this.controller, {UrlFetcher? fetcher, Directory? workDir})
    : _fetcher = fetcher ?? UrlFetcher(),
      _workDir = workDir;

  final FilesController controller;
  final UrlFetcher _fetcher;
  final Directory? _workDir;

  static Directory get _defaultDir =>
      Directory('${Directory.systemTemp.path}/cloudora_url');

  /// Removes downloads left over from earlier sessions (call at start-up).
  static Future<void> cleanUpTemp([Directory? dir]) async {
    dir ??= _defaultDir;
    if (!await dir.exists()) return;
    await for (final e in dir.list()) {
      try {
        await e.delete(recursive: true);
      } on Object {
        // Tried again next start.
      }
    }
  }

  Future<UrlUploadResult> start(String text) async {
    final uri = UrlFetcher.parse(text);
    if (uri == null) return UrlUploadResult.badUrl;
    final String path;
    try {
      path = await _fetcher.download(uri, _workDir ?? _defaultDir);
    } on UrlFetchException catch (e) {
      return switch (e.failure) {
        UrlFailure.badUrl => UrlUploadResult.badUrl,
        UrlFailure.http => UrlUploadResult.http,
        UrlFailure.tooLarge => UrlUploadResult.tooLarge,
        UrlFailure.network => UrlUploadResult.network,
      };
    }
    await controller.uploadPaths([path]);
    return UrlUploadResult.started;
  }
}
