import 'dart:async';

import 'package:flutter/material.dart';

import '../domain/accounts/accounts_controller.dart';

/// A running app for one account plus the way to shut its Telegram client
/// down.
typedef AccountSession = ({Widget app, Future<void> Function() close});

typedef AccountSessionFactory = Future<AccountSession> Function(
  AccountEntry account,
);

/// Shows the app of the active account. When the active account changes it
/// first closes the running Telegram client completely, then starts the other
/// one, so two clients never run at once.
class AccountHost extends StatefulWidget {
  const AccountHost({
    required this.controller,
    required this.factory,
    super.key,
  });

  final AccountsController controller;
  final AccountSessionFactory factory;

  @override
  State<AccountHost> createState() => _AccountHostState();
}

class _AccountHostState extends State<AccountHost> {
  AccountSession? _session;
  String? _runningId;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
    unawaited(_sync());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    final close = _session?.close;
    if (close != null) unawaited(close());
    super.dispose();
  }

  Future<void> _sync() async {
    if (_working) return;
    _working = true;
    try {
      // Loop: the active account may change again while one is starting.
      while (mounted && widget.controller.activeId != _runningId) {
        final target = widget.controller.active;
        final old = _session;
        if (old != null) {
          setState(() => _session = null);
          await old.close();
        }
        final next = await widget.factory(target);
        if (!mounted) {
          await next.close();
          return;
        }
        setState(() {
          _session = next;
          _runningId = target.id;
        });
      }
    } finally {
      _working = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    if (session != null) return session.app;
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }
}
