import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../data/io/external_launcher.dart';
import '../../domain/links/remote_links.dart';
import '../../l10n/app_localizations.dart';

/// Aethryon Labs is the organisation; developers are people. They are kept
/// apart, and [developers] is a list so more people can be added later.
abstract final class Branding {
  static const String company = 'Aethryon Labs';
  static const List<String> developers = ['Md. Shakil Hossain'];
  static const String logoAsset = 'assets/branding/aethryon_labs.png';
}

enum AppLink { getInTouch, support }

/// Opens one of the central links in the default browser. The address is read
/// now, at the moment of the tap, so a newly published link is used at once.
Future<void> openAppLink(BuildContext context, AppLink link) async {
  final scope = AppScope.maybeOf(context);
  final set = scope?.links?.current ?? LinkSet.defaults;
  final uri = link == AppLink.support ? set.supportUrl : set.getInTouchUrl;
  final ExternalLauncher launcher = scope?.launcher ?? const SystemLauncher();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final failed = AppLocalizations.of(context).linkOpenFailed;
  final ok = uri.scheme == 'https' && await launcher.open(uri);
  if (!ok) messenger?.showSnackBar(SnackBar(content: Text(failed)));
}

/// The official logo, drawn on a light tile so it reads in the dark theme too.
class AethryonLogo extends StatelessWidget {
  const AethryonLogo({this.size = 96, super.key});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: Branding.company,
    image: true,
    child: ExcludeSemantics(
      child: Container(
        key: const Key('aethryon-logo'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(size * 0.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.asset(
          Branding.logoAsset,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    ),
  );
}

/// DEVELOPED BY / company, then DEVELOPER / each person. Two separate blocks.
class BrandCredits extends StatelessWidget {
  const BrandCredits({this.center = true, super.key});
  final bool center;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final align = center ? CrossAxisAlignment.center : CrossAxisAlignment.start;
    final label = theme.textTheme.labelSmall?.copyWith(
      letterSpacing: 1.4,
      color: theme.colorScheme.outline,
    );
    return Column(
      crossAxisAlignment: align,
      children: [
        Text(l.brandDevelopedBy, style: label),
        const SizedBox(height: 2),
        Text(
          Branding.company,
          key: const Key('credit-company'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: Gaps.md),
        Text(l.brandDeveloper, style: label),
        const SizedBox(height: 2),
        for (final name in Branding.developers)
          Text(
            name,
            key: Key('credit-developer-$name'),
            style: theme.textTheme.titleMedium,
          ),
      ],
    );
  }
}

/// Small highlighted button for an unused corner. Uses the app's accent colour.
class SupportButton extends StatelessWidget {
  const SupportButton({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: l.supportButtonHint,
      child: Tooltip(
        message: l.supportButtonHint,
        child: FilledButton.tonalIcon(
          key: const Key('support-button'),
          onPressed: () => openAppLink(context, AppLink.support),
          icon: const Icon(Icons.favorite, size: 16),
          label: Text(l.supportButton),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            minimumSize: const Size(48, 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            backgroundColor: scheme.primaryContainer,
            foregroundColor: scheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}
