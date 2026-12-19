import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/chat/telegram_extras.dart';
import '../../l10n/app_localizations.dart';
import 'extras_common.dart';

/// Server address and stream key for broadcasting a channel / group live
/// stream from OBS or any RTMP encoder (how Telegram's own apps do it).
Future<void> showRtmpInfo(
  BuildContext context,
  TelegramExtrasGateway gateway,
  int chatId,
) {
  return showDialog<void>(
    context: context,
    builder: (context) => _RtmpDialog(gateway: gateway, chatId: chatId),
  );
}

class _RtmpDialog extends StatefulWidget {
  const _RtmpDialog({required this.gateway, required this.chatId});
  final TelegramExtrasGateway gateway;
  final int chatId;

  @override
  State<_RtmpDialog> createState() => _RtmpDialogState();
}

class _RtmpDialogState extends State<_RtmpDialog> {
  RtmpInfo? _info;
  String? _error;
  bool _showKey = false;

  @override
  void initState() {
    super.initState();
    _run(widget.gateway.rtmpInfo);
  }

  Future<void> _run(Future<RtmpInfo> Function(int) f) async {
    try {
      final i = await f(widget.chatId);
      if (mounted) setState(() => _info = i);
    } on ExtrasException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object {
      if (mounted)
        setState(() => _error = AppLocalizations.of(context).xFailed);
    }
  }

  Future<void> _copy(String v) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: v));
    messenger.showSnackBar(SnackBar(content: Text(l.linkCopied)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final i = _info;
    return AlertDialog(
      title: Text(l.xrtmpTitle),
      content: SingleChildScrollView(
        child: _error != null
            ? Text(_error!, key: const Key('rtmp-error'))
            : i == null
            ? const Center(heightFactor: 2, child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.xrtmpHelp),
                  const SizedBox(height: 12),
                  Text(
                    l.xrtmpServer,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          i.url,
                          key: const Key('rtmp-url'),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy),
                        onPressed: () => _copy(i.url),
                      ),
                    ],
                  ),
                  Text(
                    l.xrtmpKey,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _showKey ? i.key : '•' * 16,
                          key: const Key('rtmp-key'),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          _showKey ? Icons.visibility_off : Icons.visibility,
                        ),
                        onPressed: () => setState(() => _showKey = !_showKey),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy),
                        onPressed: () => _copy(i.key),
                      ),
                    ],
                  ),
                  TextButton(
                    key: const Key('rtmp-replace'),
                    onPressed: () => _run(widget.gateway.replaceRtmpKey),
                    child: Text(l.xrtmpReplace),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.closeLabel),
        ),
      ],
    );
  }
}
