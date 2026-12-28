import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';

/// The user's Telegram profile photo, or their initial when there is none.
class ProfileAvatar extends StatefulWidget {
  const ProfileAvatar({
    required this.initial,
    required this.hasPhoto,
    this.radius = 36,
    super.key,
  });

  final double radius;

  final String initial;
  final bool hasPhoto;

  @override
  State<ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends State<ProfileAvatar> {
  Future<String?>? _path;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.hasPhoto) {
      _path ??= AppScope.of(context).auth.profilePhotoPath();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fallback = CircleAvatar(
      radius: widget.radius,
      backgroundColor: theme.colorScheme.primaryContainer,
      child: Text(
        widget.initial,
        style: theme.textTheme.headlineSmall?.copyWith(
          color: theme.colorScheme.onPrimaryContainer,
        ),
      ),
    );
    final future = _path;
    if (future == null) return fallback;
    return FutureBuilder<String?>(
      future: future,
      builder: (context, snap) {
        final path = snap.data;
        if (path == null) return fallback;
        return CircleAvatar(
          radius: widget.radius,
          backgroundImage: FileImage(File(path)),
        );
      },
    );
  }
}
