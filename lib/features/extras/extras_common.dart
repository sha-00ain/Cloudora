import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../data/io/external_launcher.dart';
import '../../domain/chat/telegram_extras.dart';
import '../../l10n/app_localizations.dart';

/// The extras gateway of the open account, or null in the Drive edition.
TelegramExtrasGateway? extrasOf(BuildContext context) =>
    AppScope.maybeOf(context)?.extrasFactory?.call();

/// Loads once, shows a spinner, the error (with retry) or [builder]'s page.
class AsyncBody<T> extends StatefulWidget {
  const AsyncBody({required this.load, required this.builder, super.key});

  final Future<T> Function() load;
  final Widget Function(
    BuildContext context,
    T data,
    Future<void> Function() reload,
  )
  builder;

  @override
  State<AsyncBody<T>> createState() => _AsyncBodyState<T>();
}

class _AsyncBodyState<T> extends State<AsyncBody<T>> {
  T? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    if (mounted) setState(() => _loading = _data == null);
    try {
      final d = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_data == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error is ExtrasException ? _error.toString() : l.xFailed,
                key: const Key('extras-error'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _reload, child: Text(l.retryLabel)),
            ],
          ),
        ),
      );
    }
    return widget.builder(context, _data as T, _reload);
  }
}

/// Runs [action]; Telegram's refusal is shown as a snack bar. True on success.
Future<bool> runExtras(
  BuildContext context,
  Future<void> Function() action,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    return true;
  } on ExtrasException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(l.xFailed)));
  }
  return false;
}

/// Asks for one line of text; null when cancelled.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  int maxLines = 1,
}) {
  final l = AppLocalizations.of(context);
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('extras-text'),
        controller: c,
        autofocus: true,
        maxLines: maxLines,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('extras-text-ok'),
          onPressed: () => Navigator.pop(context, c.text.trim()),
          child: Text(l.saveLabel),
        ),
      ],
    ),
  );
}

/// Gets a payment page address and opens it outside the app. True if opened.
Future<bool> openPayment(
  BuildContext context,
  Future<String> Function() url,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final launcher =
      AppScope.maybeOf(context)?.launcher ?? const SystemLauncher();
  String address;
  try {
    address = await url();
  } on ExtrasException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(l.xFailed)));
    return false;
  }
  final ok = await launcher.open(Uri.parse(address));
  messenger.showSnackBar(
    SnackBar(content: Text(ok ? l.xPayOpened : l.xFailed)),
  );
  return ok;
}
