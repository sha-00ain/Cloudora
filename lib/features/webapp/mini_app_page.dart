import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/io/external_launcher.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'app_web_view.dart';
import 'mini_app_device.dart';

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
/// haptics, popups, per-bot cloud storage, biometrics and motion sensors).
class MiniAppPage extends StatefulWidget {
  const MiniAppPage({
    required this.session,
    required this.gateway,
    this.botId = 0,
    this.theme,
    this.launcher,
    this.device,
    this.onEvent,
    super.key,
  });

  /// The bot that owns this mini app; storage and biometrics are kept per bot.
  final int botId;
  final MiniAppDevice? device;

  /// Called for every event sent to the page (used by tests).
  final void Function(String type, Object? data)? onEvent;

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
  late final MiniAppDevice _device = widget.device ?? SystemMiniAppDevice();
  final _sensors = <String, StreamSubscription<List<double>>>{};

  ExternalLauncher get _launcher => widget.launcher ?? const SystemLauncher();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _theme = widget.theme ?? miniAppTheme(Theme.of(context).colorScheme);
  }

  @override
  void dispose() {
    for (final s in _sensors.values) {
      unawaited(s.cancel());
    }
    _sensors.clear();
    unawaited(widget.gateway.closeWebApp(widget.session.launchId));
    super.dispose();
  }

  Future<void> _send(String type, Object? data) async {
    widget.onEvent?.call(type, data);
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
        if (url != null && (url.scheme == 'https' || url.scheme == 'http')) {
          await _launcher.open(url);
        }
      case 'web_app_open_tg_link':
        final path = '${map['path_full'] ?? ''}';
        if (path.isNotEmpty) {
          await _launcher.open(
            Uri.parse('https://t.me/${path.replaceFirst(RegExp('^/'), '')}'),
          );
        }
      case 'web_app_trigger_haptic_feedback':
        unawaited(HapticFeedback.selectionClick());
      case 'web_app_open_popup':
        await _popup(map);
      case 'web_app_invoke_custom_method':
        await _customMethod(map);
      case 'web_app_biometry_get_info':
        await _bioInfo();
      case 'web_app_biometry_request_access':
        await _bioAccess(map);
      case 'web_app_biometry_request_auth':
        await _bioAuth(map);
      case 'web_app_biometry_update_token':
        await _bioToken(map);
      case 'web_app_start_accelerometer':
        _startSensor('accelerometer', map, _device.accelerometer);
      case 'web_app_start_gyroscope':
        _startSensor('gyroscope', map, _device.gyroscope);
      case 'web_app_start_device_orientation':
        _startSensor('device_orientation', map, _device.orientation);
      case 'web_app_stop_accelerometer':
        _stopSensor('accelerometer');
      case 'web_app_stop_gyroscope':
        _stopSensor('gyroscope');
      case 'web_app_stop_device_orientation':
        _stopSensor('device_orientation');
    }
  }

  // ---- popups ----------------------------------------------------------

  Future<void> _popup(Map<dynamic, dynamic> map) async {
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    final message = '${map['message'] ?? ''}';
    final title = '${map['title'] ?? ''}';
    final raw = map['buttons'];
    final buttons = <Map<dynamic, dynamic>>[
      if (raw is List) ...raw.whereType<Map<dynamic, dynamic>>().take(3),
    ];
    if (buttons.isEmpty) buttons.add(const {'id': '', 'type': 'close'});
    if (message.isEmpty || message.length > 256 || title.length > 64) return;
    String label(Map<dynamic, dynamic> b) =>
        switch ('${b['type'] ?? 'default'}') {
          'ok' => l.popupOk,
          'close' => l.closeLabel,
          'cancel' => l.cancel,
          _ => '${b['text'] ?? ''}',
        };
    final picked = await showDialog<Map<dynamic, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: title.isEmpty ? null : Text(title),
        content: Text(message),
        actions: [
          for (var i = 0; i < buttons.length; i++)
            TextButton(
              key: Key('popup-button-$i'),
              style: '${buttons[i]['type']}' == 'destructive'
                  ? TextButton.styleFrom(
                      foregroundColor: Theme.of(ctx).colorScheme.error,
                    )
                  : null,
              onPressed: () => Navigator.of(ctx).pop(buttons[i]),
              child: Text(label(buttons[i])),
            ),
        ],
      ),
    );
    await _send(
      'popup_closed',
      picked == null
          ? <String, Object?>{}
          : {'button_id': '${picked['id'] ?? ''}'},
    );
  }

  // ---- cloud storage (per bot, kept on this phone) -----------------------

  static final _keyRule = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  String get _storeKey => 'miniapp.storage.${widget.botId}';

  Future<Map<String, String>> _readStore() async {
    final raw = await _device.secrets.read(_storeKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final j = jsonDecode(raw);
      if (j is Map) {
        return {for (final e in j.entries) '${e.key}': '${e.value}'};
      }
    } on FormatException {
      // corrupted: start again
    }
    return {};
  }

  Future<void> _customMethod(Map<dynamic, dynamic> map) async {
    final id = '${map['req_id'] ?? ''}';
    final method = '${map['method'] ?? ''}';
    final p = map['params'] is Map ? map['params'] as Map : const {};
    Future<void> ok(Object? result) =>
        _send('custom_method_invoked', {'req_id': id, 'result': result});
    Future<void> fail(String e) =>
        _send('custom_method_invoked', {'req_id': id, 'error': e});
    List<String>? keys() {
      final k = p['keys'];
      if (k is! List || k.isEmpty || k.length > 1024) return null;
      final out = [for (final x in k) '$x'];
      return out.every(_keyRule.hasMatch) ? out : null;
    }

    switch (method) {
      case 'saveStorageValue':
        final key = '${p['key'] ?? ''}';
        final value = p['value'];
        if (!_keyRule.hasMatch(key)) return fail('KEY_INVALID');
        if (value is! String || value.length > 4096) {
          return fail('VALUE_INVALID');
        }
        final store = await _readStore();
        if (!store.containsKey(key) && store.length >= 1024) {
          return fail('STORAGE_KEYS_TOO_MANY');
        }
        store[key] = value;
        await _device.secrets.write(_storeKey, jsonEncode(store));
        return ok(true);
      case 'getStorageValues':
        final k = keys();
        if (k == null) return fail('KEYS_INVALID');
        final store = await _readStore();
        return ok({for (final x in k) x: store[x] ?? ''});
      case 'getStorageKeys':
        return ok((await _readStore()).keys.toList());
      case 'deleteStorageValues':
        final k = keys();
        if (k == null) return fail('KEYS_INVALID');
        final store = await _readStore();
        k.forEach(store.remove);
        await _device.secrets.write(_storeKey, jsonEncode(store));
        return ok(true);
      default:
        return fail('METHOD_UNSUPPORTED');
    }
  }

  // ---- biometrics ----------------------------------------------------------

  String get _bioKey => 'miniapp.bio.${widget.botId}';

  /// `requested`, `granted`, `token` and `device` of this bot, kept as JSON.
  Future<Map<String, Object?>> _bioState() async {
    final raw = await _device.secrets.read(_bioKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final j = jsonDecode(raw);
        if (j is Map) return {for (final e in j.entries) '${e.key}': e.value};
      } on FormatException {
        // fall through to a fresh state
      }
    }
    return {};
  }

  Future<void> _saveBio(Map<String, Object?> s) =>
      _device.secrets.write(_bioKey, jsonEncode(s));

  Future<void> _bioInfo() async {
    final avail = await _device.biometrics.available();
    final s = await _bioState();
    await _send('biometry_info_received', {
      'available': avail,
      if (avail) 'type': 'unknown',
      'access_requested': s['requested'] == true,
      'access_granted': s['granted'] == true,
      'token_saved': (s['token'] ?? '').toString().isNotEmpty,
      'device_id': '${s['device'] ?? ''}',
    });
  }

  Future<void> _bioAccess(Map<dynamic, dynamic> map) async {
    if (!await _device.biometrics.available()) return _bioInfo();
    final s = await _bioState();
    if (s['requested'] != true) {
      if (!mounted) return;
      final l = AppLocalizations.of(context);
      final reason = '${map['reason'] ?? ''}';
      final allow = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(widget.session.title),
          content: Text(
            reason.isEmpty ? l.miniAppBioAsk : '${l.miniAppBioAsk}\n\n$reason',
          ),
          actions: [
            TextButton(
              key: const Key('bio-deny'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l.miniAppBioDeny),
            ),
            FilledButton(
              key: const Key('bio-allow'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l.miniAppBioAllow),
            ),
          ],
        ),
      );
      s['requested'] = true;
      s['granted'] = allow == true;
      s['device'] ??=
          '${widget.botId}-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
      await _saveBio(s);
    }
    await _bioInfo();
  }

  Future<void> _bioAuth(Map<dynamic, dynamic> map) async {
    final s = await _bioState();
    if (s['granted'] != true || !await _device.biometrics.available()) {
      return _send('biometry_auth_requested', {'status': 'failed'});
    }
    final reason = '${map['reason'] ?? widget.session.title}';
    if (!await _device.biometrics.authenticate(reason)) {
      return _send('biometry_auth_requested', {'status': 'failed'});
    }
    final token = '${s['token'] ?? ''}';
    await _send('biometry_auth_requested', {
      'status': 'authorized',
      if (token.isNotEmpty) 'token': token,
    });
  }

  Future<void> _bioToken(Map<dynamic, dynamic> map) async {
    final s = await _bioState();
    if (s['granted'] != true || !await _device.biometrics.available()) {
      return _send('biometry_token_updated', {'status': 'failed'});
    }
    final token = '${map['token'] ?? ''}';
    if (token.length > 1024) {
      return _send('biometry_token_updated', {'status': 'failed'});
    }
    final had = '${s['token'] ?? ''}'.isNotEmpty;
    if (token.isEmpty) {
      s.remove('token');
      await _saveBio(s);
      return _send('biometry_token_updated', {
        'status': had ? 'removed' : 'failed',
      });
    }
    s['token'] = token;
    await _saveBio(s);
    await _send('biometry_token_updated', {'status': 'updated'});
  }

  // ---- sensors ---------------------------------------------------------------

  void _startSensor(
    String name,
    Map<dynamic, dynamic> map,
    Stream<List<double>>? Function(Duration) open,
  ) {
    final rate =
        (map['refresh_rate'] is num
                ? (map['refresh_rate'] as num).toInt()
                : 1000)
            .clamp(20, 1000);
    final stream = open(Duration(milliseconds: rate));
    if (stream == null) {
      unawaited(_send('${name}_failed', {'error': 'UNSUPPORTED'}));
      return;
    }
    _stopSensor(name);
    _sensors[name] = stream.listen(
      (v) {
        final data = name == 'device_orientation'
            ? {'absolute': false, 'alpha': v[0], 'beta': v[1], 'gamma': v[2]}
            : {'x': v[0], 'y': v[1], 'z': v[2]};
        unawaited(_send('${name}_changed', data));
      },
      onError: (Object _) {
        _stopSensor(name);
        unawaited(_send('${name}_failed', {'error': 'UNSUPPORTED'}));
      },
    );
    unawaited(_send('${name}_started', null));
  }

  void _stopSensor(String name) {
    final s = _sensors.remove(name);
    if (s != null) {
      unawaited(s.cancel());
      unawaited(_send('${name}_stopped', null));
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
