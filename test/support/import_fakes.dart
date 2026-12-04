import 'package:cloudora/domain/index/import_sources.dart';
import 'package:cloudora/domain/index/index_models.dart';

class FakeChatFiles implements ChatFileSource {
  final listings = <int, RemoteListing>{};
  final errors = <int, Object>{};
  List<ImportSource> found = const [];
  var calls = 0;

  @override
  Future<List<ImportSource>> candidates() async => found;

  @override
  Future<RemoteListing> listDocuments(
    int chatId, {
    void Function(int found)? onProgress,
  }) async {
    calls++;
    final e = errors[chatId];
    if (e != null) throw e;
    return listings[chatId] ??
        RemoteListing(chatId: chatId, files: const [], complete: true);
  }
}
