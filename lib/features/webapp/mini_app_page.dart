import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/io/external_launcher.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'app_web_view.dart';

/// Telegram's `themeParameters` built from the app's colours.
Map<String, int> miniAppTheme(ColorScheme c) {
  int rgb(Color x) => x.toARGB32() & 0xFFFFFF;
  return {
    'background_color': rgb(c.surface),
    'secondary_background_color': rgb(c.surfaceContainer),
    'header_background_color': rgb(c.surface),
    'bottom_bar_color': rgb(c.surface),
    'section_background_color': rgb(c.surfaceContainerHigh),
    'section_separator_color': rgb(c.outlineVariant),
    'text_color': rgb(c.onSurface),
    'accent_text_color': rgb(c.primary),
    'section_header_text_color': rgb(c.primary),
    'subtitle_text_color': rgb(c.onSurfaceVariant),
    'destructive_text_color': rgb(c.error),
    'hint_color': rgb(c.onSurfaceVariant),
    'link_color': rgb(c.primary),
    'button_color': rgb(c.primary),
    'button_text_color': rgb(c.onPrimary),
  };
}

String _hex(int rgb) => '#${rgb.toRadixString(16).padLeft(6, '0')}';

/// Hosts a Telegram mini app inside Cloudora: the page gets the usual
/// `Telegram.WebApp` bridge (theme, main button, back button, close, links,
/// haptics). Payments, cloud storage and sensors are not provided.
class MiniAppPage extends StatefulWidget {
  const MiniAppPage({
    required this.session,
    required this.gateway,
    this.theme,
    this.launcher,
    super.key,
  });

  final WebAppSession session;
  final ChatGateway gateway;

  /// Colours handed to the page; defaults to the current theme.
  final Map<String, int>? theme;
  final ExternalLauncher? launcher;

  @override
  State<MiniAppPage> createState() => _MiniAppPageState();
}

class _MiniAppPageState extends State<MiniAppPage> {
  AppWebController? _web;
  var _backVisible = false;
  var _mainVisible = false;
  var _mainActive = true;
  var _mainText = '';
  Color? _mainColor;
  Color? _mainTextColor;
  late Map<String, int> _theme;

  ExternalLauncher get _launcher => widget.launcher ?? const SystemLauncher();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _theme = widget.theme ?? miniAppTheme(Theme.of(context).colorScheme);
  }

  @override
  void dispose() {
    unawaited(widget.gateway.closeWebApp(widget.session.launchId));
    super.dispose();
  }

  Future<void> _send(String type, Object? data) async {
    final js =
        'window.Telegram && Telegram.WebView && Telegram.WebView.receiveEvent(${jsonEncode(type)}, ${jsonEncode(data)});';
    await _web?.runJs(js);
  }

  /// Handles one message from the page. Public to the library for tests.
  Future<void> handleMessage(String raw) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    final type = '${decoded['type']}';
    var data = decoded['data'];
    if (data is String && data.isNotEmpty) {
      try {
        data = jsonDecode(data);
      } on FormatException {
        // keep the raw string
      }
    }
    final map = data is Map ? data : const <String, Object?>{};
    switch (type) {
      case 'web_app_request_theme':
        await _send('theme_changed', {
          'theme_params': {
            for (final e in _theme.entries) e.key: _hex(e.value),
          },
        });
      case 'web_app_request_viewport':
        final h = MediaQuery.of(context).size.height;
        await _send('viewport_changed', {
          'height': h,
          'is_state_stable': true,
          'is_expanded': true,
        });
      case 'web_app_request_safe_area' || 'web_app_request_content_safe_area':
        await _send(
          type == 'web_app_request_safe_area'
              ? 'safe_area_changed'
              : 'content_safe_area_changed',
          {'top': 0, 'bottom': 0, 'left': 0, 'right': 0},
        );
      case 'web_app_close':
        if (mounted) Navigator.of(context).pop();
      case 'web_app_setup_back_button':
        if (mounted) setState(() => _backVisible = map['is_visible'] == true);
      case 'web_app_setup_main_button':
        if (!mounted) return;
        setState(() {
          _mainVisible = map['is_visible'] == true;
          _mainActive = map['is_active'] != false;
          _mainText = '${map['text'] ?? ''}';
          _mainColor = _parseColor(map['color']);
          _mainTextColor = _parseColor(map['text_color']);
        });
      case 'web_app_open_link':
        final url = Uri.tryParse('${map['url'] ?? ''}');
        if (url != null && (url.scheme == 'https' || url.scheme == 'http'))
          await _launcher.open(url);
      case 'web_app_open_tg_link':
        final path = '${map['path_full'] ?? ''}';
        if (path.isNotEmpty)
          await _launcher.open(
            Uri.parse('https://t.me/${path.replaceFirst(RegExp('^/'), '')}'),
          );
      case 'web_app_trigger_haptic_feedback':
        unawaited(HapticFeedback.selectionClick());
    }
  }

  static Color? _parseColor(Object? v) {
    if (v is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v)) return null;
    return Color(0xFF000000 | int.parse(v.substring(1), radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.session.title),
        leading: _backVisible
            ? IconButton(
                key: const Key('miniapp-back'),
                icon: const Icon(Icons.arrow_back),
                onPressed: () => unawaited(_send('back_button_pressed', null)),
              )
            : IconButton(
                key: const Key('miniapp-close'),
                tooltip: l.closeLabel,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
      ),
      body: Column(
        children: [
          Expanded(
            child: AppWebView.supported
                ? AppWebView(
                    url: widget.session.url,
                    bridge: true,
                    onController: (c) => _web = c,
                    onMessage: (m) => unawaited(handleMessage(m)),
                  )
                : Center(child: Text(l.miniAppFailed)),
          ),
          if (_mainVisible)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('miniapp-main'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _mainColor,
                      foregroundColor: _mainTextColor,
                    ),
                    onPressed: _mainActive
                        ? () => unawaited(_send('main_button_pressed', null))
                        : null,
                    child: Text(_mainText),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
