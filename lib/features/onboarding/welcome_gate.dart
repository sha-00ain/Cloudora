import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../l10n/app_localizations.dart';
import '../branding/app_version.dart';
import '../branding/branding.dart';
import '../settings/settings_controller.dart';

/// Shows the welcome dialog once after a fresh install, then stays out of the way.
class WelcomeGate extends StatefulWidget {
  const WelcomeGate({required this.child, super.key});
  final Widget child;

  @override
  State<WelcomeGate> createState() => _WelcomeGateState();
}

class _WelcomeGateState extends State<WelcomeGate> {
  bool _showing = false;
  SettingsController? _settings;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = AppScope.maybeOf(context)?.settings;
    if (!identical(settings, _settings)) {
      _settings?.removeListener(_check);
      _settings = settings;
      settings?.addListener(_check);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _settings?.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (!mounted || _showing) return;
    final settings = AppScope.maybeOf(context)?.settings;
    if (settings == null || !settings.showWelcome) return;
    _showing = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const WelcomeDialog(),
    ).whenComplete(settings.markWelcomeSeen);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class WelcomeDialog extends StatelessWidget {
  const WelcomeDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Dialog(
      key: const Key('welcome-dialog'),
      insetPadding: const EdgeInsets.all(Gaps.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Gaps.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l.firstRunTitle,
                style: theme.textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Gaps.xs),
              Text(
                l.firstRunThanks,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Gaps.md),
              Text(l.firstRunBody, textAlign: TextAlign.center),
              const SizedBox(height: Gaps.lg),
              const AethryonLogo(size: 88),
              const SizedBox(height: Gaps.md),
              const BrandCredits(),
              const SizedBox(height: Gaps.sm),
              AppVersionText(
                key: const Key('welcome-version'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
              const SizedBox(height: Gaps.lg),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('welcome-start'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l.firstRunStart),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
