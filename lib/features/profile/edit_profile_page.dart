import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/profile/profile_gateway.dart';
import '../../l10n/app_localizations.dart';
import 'profile_controller.dart';

String profileErrorText(AppLocalizations l, ProfileError e) => switch (e) {
  ProfileError.usernameTaken => l.profileErrUsernameTaken,
  ProfileError.usernameInvalid => l.profileErrUsernameInvalid,
  ProfileError.nameInvalid => l.profileErrName,
  ProfileError.bioInvalid => l.profileErrBio,
  ProfileError.photoInvalid => l.profileErrPhoto,
  ProfileError.unknown => l.profileErrUnknown,
};

/// Edit name, bio and username.
class EditProfilePage extends StatefulWidget {
  const EditProfilePage({required this.controller, super.key});

  final ProfileController controller;

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late final _first = TextEditingController(
    text: widget.controller.details.firstName,
  );
  late final _last = TextEditingController(
    text: widget.controller.details.lastName,
  );
  late final _bio = TextEditingController(text: widget.controller.details.bio);
  late final _user = TextEditingController(
    text: widget.controller.details.username,
  );
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _bio.dispose();
    _user.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (_first.text.trim().isEmpty) {
      setState(() => _error = l.profileErrName);
      return;
    }
    setState(() => _error = null);
    final problem = await widget.controller.save(
      firstName: _first.text,
      lastName: _last.text,
      bio: _bio.text,
      username: _user.text,
    );
    if (!mounted) return;
    if (problem != null) {
      setState(() => _error = profileErrorText(l, problem));
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(l.profileSaved)));
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final saving = widget.controller.saving;
        return Scaffold(
          appBar: AppBar(
            title: Text(l.profileEditTitle),
            actions: [
              TextButton(
                key: const Key('profile-save'),
                onPressed: saving ? null : _save,
                child: Text(l.profileSave),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(Gaps.lg),
            children: [
              if (saving) const LinearProgressIndicator(),
              TextField(
                key: const Key('profile-first'),
                controller: _first,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: l.profileFirstName),
              ),
              const SizedBox(height: Gaps.md),
              TextField(
                key: const Key('profile-last'),
                controller: _last,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: l.profileLastName),
              ),
              const SizedBox(height: Gaps.lg),
              TextField(
                key: const Key('profile-bio'),
                controller: _bio,
                maxLength: 70,
                decoration: InputDecoration(
                  labelText: l.profileBioField,
                  helperText: l.profileBioHelp,
                  helperMaxLines: 3,
                ),
              ),
              const SizedBox(height: Gaps.md),
              TextField(
                key: const Key('profile-username'),
                controller: _user,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: l.profileUsernameField,
                  prefixText: '@',
                  helperText: l.profileUsernameHelp,
                  helperMaxLines: 3,
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: Gaps.md),
                  child: Text(
                    _error!,
                    key: const Key('profile-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
