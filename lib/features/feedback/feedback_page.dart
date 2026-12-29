import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../../domain/feedback/feedback_models.dart';
import '../../l10n/app_localizations.dart';
import '../branding/app_version.dart';
import '../settings/settings_widgets.dart';

/// Writes a message to the developers (AUS feedback). No account, device or IP data.
class FeedbackPage extends StatefulWidget {
  const FeedbackPage({required this.sender, super.key});
  final FeedbackSender sender;

  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  final _message = TextEditingController();
  final _contact = TextEditingController();
  FeedbackCategory _category = FeedbackCategory.general;
  bool _sending = false;
  String? _note;
  bool _error = false;

  @override
  void dispose() {
    _message.dispose();
    _contact.dispose();
    super.dispose();
  }

  String _label(AppLocalizations l, FeedbackCategory c) => switch (c) {
    FeedbackCategory.general => l.feedbackCatGeneral,
    FeedbackCategory.bug => l.feedbackCatBug,
    FeedbackCategory.idea => l.feedbackCatIdea,
    FeedbackCategory.praise => l.feedbackCatPraise,
    FeedbackCategory.other => l.feedbackCatOther,
  };

  Future<void> _send() async {
    final l = AppLocalizations.of(context);
    final text = _message.text.trim();
    if (text.length < 3) {
      setState(() {
        _note = l.feedbackTooShort;
        _error = true;
      });
      return;
    }
    setState(() {
      _sending = true;
      _note = null;
    });
    final version = await loadAppVersion();
    final outcome = await widget.sender.send(
      FeedbackReport(
        message: text.length > 2000 ? text.substring(0, 2000) : text,
        category: _category,
        appVersion: version,
        platform: defaultTargetPlatform.name.toLowerCase(),
        contact: _contact.text,
      ),
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      switch (outcome) {
        case FeedbackOutcome.sent:
          _message.clear();
          _note = l.feedbackThanks;
          _error = false;
        case FeedbackOutcome.rateLimited:
          _note = l.feedbackRateLimited;
          _error = true;
        case FeedbackOutcome.failed:
          _note = l.feedbackFailed;
          _error = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SettingsSubPage(
      title: l.feedbackTitle,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(l.feedbackIntro, style: theme.textTheme.bodySmall),
        ),
        TextField(
          key: const Key('feedback-message'),
          controller: _message,
          minLines: 4,
          maxLines: 8,
          maxLength: 2000,
          decoration: InputDecoration(labelText: l.feedbackMessageLabel),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('feedback-contact'),
          controller: _contact,
          maxLength: 200,
          decoration: InputDecoration(labelText: l.feedbackContactLabel),
        ),
        const SizedBox(height: 8),
        Text(l.feedbackCategoryLabel, style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            for (final c in FeedbackCategory.values)
              ChoiceChip(
                key: Key('feedback-cat-${c.name}'),
                label: Text(_label(l, c)),
                selected: _category == c,
                onSelected: (_) => setState(() => _category = c),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _note!,
              key: const Key('feedback-note'),
              style: TextStyle(
                color: _error
                    ? theme.colorScheme.error
                    : theme.colorScheme.primary,
              ),
            ),
          ),
        FilledButton.icon(
          key: const Key('feedback-send'),
          onPressed: _sending ? null : _send,
          icon: _sending
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send),
          label: Text(l.feedbackSend),
        ),
      ],
    );
  }
}
