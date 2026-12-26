import 'package:flutter/material.dart';

import '../../../app/app_edition.dart';
import '../../../app/theme/cloudora_theme.dart';
import '../../../domain/auth/auth_state.dart';
import '../../../l10n/app_localizations.dart';

/// Cloudora's own mark: a cloud on a rounded square. Not a Telegram logo.
class CloudoraMark extends StatelessWidget {
  const CloudoraMark({this.size = 56, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        child: Icon(
          AppEdition.current.hasChat
              ? Icons.forum_rounded
              : Icons.cloud_outlined,
          size: size * 0.58,
          color: scheme.onPrimary,
        ),
      ),
    );
  }
}

/// Centered, width-limited page used by every authentication step so the
/// same layout works on phones and on resizable desktop windows.
class AuthPage extends StatelessWidget {
  const AuthPage({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Gaps.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Inline error text. Uses a live region so screen readers announce it.
class ErrorText extends StatelessWidget {
  const ErrorText(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(top: Gaps.sm),
        child: Text(
          message,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    );
  }
}

/// Spinner shown while the client starts or signs out.
class LoadingPage extends StatelessWidget {
  const LoadingPage({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: Gaps.md),
            Text(label),
          ],
        ),
      ),
    );
  }
}

/// Full-page message with an optional action (errors, unsupported steps...).
class MessagePage extends StatelessWidget {
  const MessagePage({
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
    this.failureText,
    super.key,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? failureText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AuthPage(
      children: [
        Icon(icon, size: 48, color: theme.colorScheme.primary),
        const SizedBox(height: Gaps.md),
        Text(
          title,
          style: theme.textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Gaps.sm),
        Text(body, textAlign: TextAlign.center),
        if (failureText != null) ErrorText(failureText!),
        if (actionLabel != null) ...[
          const SizedBox(height: Gaps.lg),
          FilledButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ],
    );
  }
}

/// Maps a failure to a localized, user-friendly message.
String failureMessage(AppLocalizations l, AuthFailure f) {
  return switch (f.kind) {
    AuthFailureKind.invalidPhone => l.errInvalidPhone,
    AuthFailureKind.invalidCode => l.errInvalidCode,
    AuthFailureKind.invalidEmail => l.errInvalidEmail,
    AuthFailureKind.expiredCode => l.errExpiredCode,
    AuthFailureKind.wrongPassword => l.errWrongPassword,
    AuthFailureKind.floodWait =>
      f.retryAfterSeconds == null
          ? l.errFloodWaitUnknown
          : l.errFloodWait(f.retryAfterSeconds!),
    AuthFailureKind.network => l.errNetwork,
    AuthFailureKind.timeout => l.errTimeout,
    AuthFailureKind.sessionRevoked => l.errSessionRevoked,
    AuthFailureKind.nativeUnavailable => l.errNative,
    AuthFailureKind.notConfigured => l.errNotConfigured,
    AuthFailureKind.unsupportedStep => l.errUnsupported,
    AuthFailureKind.cancelled => l.errCancelled,
    AuthFailureKind.unknown => l.errUnknown,
  };
}
