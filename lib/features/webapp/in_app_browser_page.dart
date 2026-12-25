import 'package:flutter/material.dart';

import 'app_web_view.dart';

/// A plain in-app page (payment pages and the like); no mini-app bridge.
class InAppBrowserPage extends StatelessWidget {
  const InAppBrowserPage({required this.url, required this.title, super.key});

  final String url;
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: AppWebView.supported
        ? AppWebView(url: url, onController: (_) {})
        : const Center(child: Icon(Icons.error_outline, size: 48)),
  );
}
