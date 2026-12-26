import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_windows/webview_windows.dart';

/// What a page can ask of the embedded browser.
abstract interface class AppWebController {
  Future<void> runJs(String js);
}

/// Called with each message the page posts to the app (a JSON string).
typedef WebMessageHandler = void Function(String message);

/// Telegram's mini-app bridge: `Telegram.WebApp` (telegram-web-app.js) talks to
/// the host through `window.TelegramWebviewProxy.postEvent(type, json)`.
String miniAppBridgeScript({required bool windows}) {
  final post = windows
      ? 'window.chrome.webview.postMessage(m)'
      : 'CloudoraBridge.postMessage(m)';
  return '''
(function () {
  if (window.TelegramWebviewProxy) return;
  window.TelegramWebviewProxy = {
    postEvent: function (eventType, eventData) {
      var m = JSON.stringify({ type: eventType, data: eventData });
      $post;
    }
  };
})();
''';
}

/// An embedded browser: WebView2 on Windows, the system WebView on Android.
/// [bridge] installs the mini-app bridge before the page's own scripts run.
class AppWebView extends StatefulWidget {
  const AppWebView({
    required this.url,
    required this.onController,
    this.onMessage,
    this.bridge = false,
    super.key,
  });

  final String url;
  final bool bridge;
  final WebMessageHandler? onMessage;
  final void Function(AppWebController controller) onController;

  /// Whether this platform has an embedded browser at all.
  static bool get supported => Platform.isAndroid || Platform.isWindows;

  @override
  State<AppWebView> createState() => _AppWebViewState();
}

class _AppWebViewState extends State<AppWebView> {
  WebViewController? _android;
  WebviewController? _windows;
  StreamSubscription<dynamic>? _sub;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      if (Platform.isWindows) {
        final c = WebviewController();
        await c.initialize();
        await c.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
        if (widget.bridge) {
          await c.addScriptToExecuteOnDocumentCreated(
            miniAppBridgeScript(windows: true),
          );
        }
        _sub = c.webMessage.listen((m) => widget.onMessage?.call('$m'));
        await c.loadUrl(widget.url);
        _windows = c;
        widget.onController(_WindowsController(c));
      } else {
        final script = miniAppBridgeScript(windows: false);
        late final WebViewController c;
        c = WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..addJavaScriptChannel(
            'CloudoraBridge',
            onMessageReceived: (m) => widget.onMessage?.call(m.message),
          )
          ..setNavigationDelegate(
            NavigationDelegate(
              onPageStarted: (_) {
                if (widget.bridge) unawaited(c.runJavaScript(script));
              },
            ),
          );
        _android = c;
        widget.onController(_AndroidController(c));
        await c.loadRequest(Uri.parse(widget.url));
      }
      if (mounted) setState(() {});
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(_windows?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const Center(child: Icon(Icons.error_outline, size: 48));
    }
    final w = _windows;
    if (w != null) return Webview(w);
    final a = _android;
    if (a != null) return WebViewWidget(controller: a);
    return const Center(child: CircularProgressIndicator());
  }
}

class _AndroidController implements AppWebController {
  _AndroidController(this._c);
  final WebViewController _c;

  @override
  Future<void> runJs(String js) => _c.runJavaScript(js);
}

class _WindowsController implements AppWebController {
  _WindowsController(this._c);
  final WebviewController _c;

  @override
  Future<void> runJs(String js) async {
    await _c.executeScript(js);
  }
}
