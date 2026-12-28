import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/gallery/gallery_models.dart';
import '../../domain/index/index_models.dart';
import '../../domain/security/vault_lock.dart';
import '../../l10n/app_localizations.dart';
import '../files/file_preview_page.dart';
import '../files/file_thumb.dart';
import '../files/media_viewers.dart';
import '../gallery/media_thumbnail.dart';
import '../settings/settings_widgets.dart';
import 'vault_lock_ui.dart';

/// Opens the Vault. With a Vault lock (PIN, pattern, fingerprint) that is
/// asked first; otherwise the app passcode, if one is set, so the hidden items
/// stay hidden from someone holding the unlocked phone.
Future<void> openVault(BuildContext context) async {
  final scope = AppScope.of(context);
  final nav = Navigator.of(context);
  final lock = VaultLockConfig(scope.settings);
  if (lock.kind != VaultLockKind.none) {
    final ok = await nav.push<bool>(
      MaterialPageRoute<bool>(
        fullscreenDialog: true,
        builder: (_) => VaultUnlockPage(lock: lock),
      ),
    );
    if (ok != true) return;
  } else {
    final passcode = scope.passcode;
    if (passcode != null && passcode.isSet) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => _PinCheck(check: passcode.verify),
      );
      if (ok != true) return;
    }
  }
  await nav.push(MaterialPageRoute<void>(builder: (_) => const VaultPage()));
}

class _PinCheck extends StatefulWidget {
  const _PinCheck({required this.check});

  final Future<bool> Function(String pin) check;

  @override
  State<_PinCheck> createState() => _PinCheckState();
}

class _PinCheckState extends State<_PinCheck> {
  final _pin = TextEditingController();
  bool _wrong = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final ok = await widget.check(_pin.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _wrong = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.vaultTitle),
      content: TextField(
        key: const Key('vault-pin'),
        controller: _pin,
        autofocus: true,
        obscureText: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: l.vaultEnterPasscode,
          errorText: _wrong ? l.vaultWrongPasscode : null,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('vault-pin-ok'),
          onPressed: _submit,
          child: Text(l.vaultOpen),
        ),
      ],
    );
  }
}

/// The Vault: files and photos the user hid. Drive and Gallery have their
/// own separate lists.
class VaultPage extends StatelessWidget {
  const VaultPage({super.key});

  String _lockLabel(AppLocalizations l, VaultLockKind k) => switch (k) {
    VaultLockKind.none => l.vaultLockNone,
    VaultLockKind.pin => l.vaultLockPin,
    VaultLockKind.pattern => l.vaultLockPattern,
  };

  Future<void> _chooseLock(BuildContext context, VaultLockConfig lock) async {
    final l = AppLocalizations.of(context);
    final choice = await showDialog<VaultLockKind>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l.vaultLockTitle),
        children: [
          for (final k in VaultLockKind.values)
            SimpleDialogOption(
              key: Key('vault-lock-${k.name}'),
              onPressed: () => Navigator.pop(context, k),
              child: Text(_lockLabel(l, k)),
            ),
        ],
      ),
    );
    if (choice == null) return;
    if (choice == VaultLockKind.none) {
      lock.clear();
      return;
    }
    if (!context.mounted) return;
    final secret = await showDialog<String>(
      context: context,
      builder: (_) =>
          VaultNewSecretDialog(pattern: choice == VaultLockKind.pattern),
    );
    if (secret != null) lock.set(choice, secret);
  }

  Future<void> _toggleFingerprint(
    BuildContext context,
    VaultLockConfig lock,
    bool on,
  ) async {
    if (!on) {
      lock.setBiometric(false);
      return;
    }
    final passcode = AppScope.of(context).passcode;
    final reason = AppLocalizations.of(context).vaultTitle;
    if (await passcode?.confirmOwner(reason: reason) ?? false) {
      lock.setBiometric(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.settings,
      builder: (context, _) {
        final lock = VaultLockConfig(scope.settings);
        final canFingerprint =
            lock.kind != VaultLockKind.none &&
            (scope.passcode?.biometricSupported ?? false);
        return SettingsSubPage(
          title: l.vaultTitle,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: Gaps.md),
              child: Text(
                l.vaultIntro,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            SettingsGroup(
              title: l.vaultTitle,
              children: [
                SettingsRow(
                  key: const Key('vault-drive'),
                  icon: Icons.cloud_outlined,
                  color: SettingsColors.blue,
                  title: l.vaultDriveTitle,
                  subtitle: l.vaultCount(scope.settings.vaultDrive.length),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const _DriveVaultPage(),
                    ),
                  ),
                ),
                if (scope.mediaScanner != null)
                  SettingsRow(
                    key: const Key('vault-gallery'),
                    icon: Icons.photo_library_outlined,
                    color: SettingsColors.green,
                    title: l.vaultGalleryTitle,
                    subtitle: l.vaultCount(scope.settings.vaultGallery.length),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const _GalleryVaultPage(),
                      ),
                    ),
                  ),
              ],
            ),
            SettingsGroup(
              title: l.vaultLockTitle,
              children: [
                SettingsRow(
                  key: const Key('vault-lock'),
                  icon: Icons.password,
                  color: SettingsColors.blue,
                  title: l.vaultLockTitle,
                  subtitle: _lockLabel(l, lock.kind),
                  onTap: () => _chooseLock(context, lock),
                ),
                if (canFingerprint)
                  SettingsRow(
                    key: const Key('vault-lock-bio'),
                    icon: Icons.fingerprint,
                    color: SettingsColors.green,
                    title: l.vaultLockBiometric,
                    trailing: Switch(
                      value: lock.biometric,
                      onChanged: (v) => _toggleFingerprint(context, lock, v),
                    ),
                    onTap: () =>
                        _toggleFingerprint(context, lock, !lock.biometric),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// App bar for a Vault list: "Select" normally; while selecting the count,
/// Select all / Unselect all and Unhide.
PreferredSizeWidget _vaultBar({
  required AppLocalizations l,
  required String title,
  required bool selecting,
  required int selected,
  required int total,
  required VoidCallback onSelect,
  required VoidCallback onClose,
  required VoidCallback onAll,
  required VoidCallback onNone,
  required VoidCallback onUnhide,
}) {
  if (!selecting) {
    return AppBar(
      title: Text(title),
      actions: [
        if (total > 0)
          IconButton(
            key: const Key('vault-select'),
            tooltip: l.selectLabel,
            icon: const Icon(Icons.checklist),
            onPressed: onSelect,
          ),
      ],
    );
  }
  return AppBar(
    leading: IconButton(
      tooltip: l.clearSelectionLabel,
      icon: const Icon(Icons.close),
      onPressed: onClose,
    ),
    title: Text(l.selectedCount(selected)),
    actions: [
      if (selected < total)
        IconButton(
          key: const Key('vault-select-all'),
          tooltip: l.selectAllLabel,
          icon: const Icon(Icons.select_all),
          onPressed: onAll,
        ),
      if (selected > 0)
        IconButton(
          key: const Key('vault-select-none'),
          tooltip: l.unselectAllLabel,
          icon: const Icon(Icons.deselect),
          onPressed: onNone,
        ),
      if (selected > 0)
        IconButton(
          key: const Key('vault-unhide-selected'),
          tooltip: l.vaultUnhide,
          icon: const Icon(Icons.lock_open),
          onPressed: onUnhide,
        ),
    ],
  );
}

class _DriveVaultPage extends StatefulWidget {
  const _DriveVaultPage();

  @override
  State<_DriveVaultPage> createState() => _DriveVaultPageState();
}

class _DriveVaultPageState extends State<_DriveVaultPage> {
  List<FileRecord>? _files;
  final _selected = <String>{};
  var _selecting = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final scope = AppScope.of(context);
    final factory = scope.filesFactory;
    if (factory == null) {
      setState(() => _files = const []);
      return;
    }
    final services = await factory();
    try {
      final out = <FileRecord>[];
      for (final id in scope.settings.vaultDrive) {
        final f = await services.files.get(id);
        if (f != null) out.add(f);
      }
      if (mounted) setState(() => _files = out);
    } finally {
      await services.dispose();
    }
  }

  void _unhide(List<FileRecord> files) {
    AppScope.of(context).settings.vaultShowDrive(_selected);
    setState(() {
      _files = [
        for (final f in files)
          if (!_selected.contains(f.id)) f,
      ];
      _selected.clear();
      _selecting = false;
    });
  }

  void _open(List<FileRecord> files, int i) {
    final controller = AppScope.of(context).backupHub?.drive.value;
    if (controller == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FilePreviewPage(
          controller: controller,
          file: files[i],
          siblings: files,
          index: i,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final files = _files;
    final thumbs = AppScope.of(
      context,
    ).backupHub?.drive.value?.services.thumbnails;
    return Scaffold(
      appBar: _vaultBar(
        l: l,
        title: l.vaultDriveTitle,
        selecting: _selecting,
        selected: _selected.length,
        total: files?.length ?? 0,
        onSelect: () => setState(() => _selecting = true),
        onClose: () => setState(() {
          _selecting = false;
          _selected.clear();
        }),
        onAll: () =>
            setState(() => _selected.addAll([for (final f in files!) f.id])),
        onNone: () => setState(_selected.clear),
        onUnhide: () => _unhide(files!),
      ),
      body: files == null
          ? const Center(child: CircularProgressIndicator())
          : files.isEmpty
          ? Center(child: Text(l.vaultEmpty))
          : ListView(
              children: [
                for (var i = 0; i < files.length; i++)
                  ListTile(
                    key: Key('vault-file-${files[i].id}'),
                    leading: _selecting
                        ? Icon(
                            _selected.contains(files[i].id)
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                          )
                        : FileThumb(
                            service: thumbs,
                            file: files[i],
                            size: 40,
                            fallback: const Icon(
                              Icons.insert_drive_file_outlined,
                            ),
                          ),
                    title: Text(
                      files[i].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    selected: _selected.contains(files[i].id),
                    onTap: () {
                      if (_selecting) {
                        setState(() {
                          if (!_selected.remove(files[i].id)) {
                            _selected.add(files[i].id);
                          }
                        });
                      } else {
                        _open(files, i);
                      }
                    },
                    onLongPress: () => setState(() {
                      _selecting = true;
                      _selected.add(files[i].id);
                    }),
                  ),
              ],
            ),
    );
  }
}

class _GalleryVaultPage extends StatefulWidget {
  const _GalleryVaultPage();

  @override
  State<_GalleryVaultPage> createState() => _GalleryVaultPageState();
}

class _GalleryVaultPageState extends State<_GalleryVaultPage> {
  List<DeviceMedia>? _items;
  final _selected = <String>{};
  var _selecting = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final scope = AppScope.of(context);
    final keys = scope.settings.vaultGallery;
    final all = await scope.mediaScanner!.scan();
    if (!mounted) return;
    setState(
      () => _items = [
        for (final m in all)
          if (keys.contains(m.backupKey)) m,
      ],
    );
  }

  void _unhide(List<DeviceMedia> items) {
    AppScope.of(context).settings.vaultShowGallery(_selected);
    setState(() {
      _items = [
        for (final m in items)
          if (!_selected.contains(m.backupKey)) m,
      ];
      _selected.clear();
      _selecting = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final items = _items;
    return Scaffold(
      appBar: _vaultBar(
        l: l,
        title: l.vaultGalleryTitle,
        selecting: _selecting,
        selected: _selected.length,
        total: items?.length ?? 0,
        onSelect: () => setState(() => _selecting = true),
        onClose: () => setState(() {
          _selecting = false;
          _selected.clear();
        }),
        onAll: () => setState(
          () => _selected.addAll([for (final m in items!) m.backupKey]),
        ),
        onNone: () => setState(_selected.clear),
        onUnhide: () => _unhide(items!),
      ),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
          ? Center(child: Text(l.vaultEmpty))
          : GridView.builder(
              padding: const EdgeInsets.all(Gaps.sm),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 120,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final m = items[i];
                final on = _selected.contains(m.backupKey);
                return InkWell(
                  key: Key('vault-media-${m.path}'),
                  onTap: () {
                    if (_selecting) {
                      setState(() {
                        if (!_selected.remove(m.backupKey)) {
                          _selected.add(m.backupKey);
                        }
                      });
                    } else {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              _VaultViewer(items: items, initial: i),
                        ),
                      );
                    }
                  },
                  onLongPress: () => setState(() {
                    _selecting = true;
                    _selected.add(m.backupKey);
                  }),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MediaThumbnail(media: m, size: 256),
                      if (m.kind == MediaKind.video)
                        const Center(
                          child: Icon(
                            Icons.play_circle_fill,
                            color: Colors.white70,
                            size: 30,
                          ),
                        ),
                      if (_selecting)
                        ColoredBox(
                          color: on
                              ? Theme.of(
                                  context,
                                ).colorScheme.primary.withValues(alpha: 0.35)
                              : Colors.black12,
                          child: Align(
                            alignment: Alignment.topRight,
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                on ? Icons.check_circle : Icons.circle_outlined,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

/// Opens hidden photos and videos: swipe between them, pinch to zoom photos,
/// play videos.
class _VaultViewer extends StatefulWidget {
  const _VaultViewer({required this.items, required this.initial});

  final List<DeviceMedia> items;
  final int initial;

  @override
  State<_VaultViewer> createState() => _VaultViewerState();
}

class _VaultViewerState extends State<_VaultViewer> {
  late final PageController _page = PageController(initialPage: widget.initial);
  late var _index = widget.initial;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          items[_index].name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: PageView.builder(
        controller: _page,
        itemCount: items.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) {
          final m = items[i];
          if (m.kind == MediaKind.video) {
            return MediaViewer(
              key: ValueKey('vault-video-${m.path}'),
              source: m.path,
              audio: false,
            );
          }
          return InteractiveViewer(
            child: Center(
              child: Image.file(
                File(m.path),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white54,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
