import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/gallery/gallery_models.dart';
import '../../domain/index/index_models.dart';
import '../../l10n/app_localizations.dart';
import '../settings/settings_widgets.dart';

/// Opens the Vault. When an app passcode is set it is asked first, so the
/// hidden items stay hidden from someone holding the unlocked phone.
Future<void> openVault(BuildContext context) async {
  final scope = AppScope.of(context);
  final passcode = scope.passcode;
  final nav = Navigator.of(context);
  if (passcode != null && passcode.isSet) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _PinCheck(check: passcode.verify),
    );
    if (ok != true) return;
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

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.settings,
      builder: (context, _) => SettingsSubPage(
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
        ],
      ),
    );
  }
}

class _DriveVaultPage extends StatefulWidget {
  const _DriveVaultPage();

  @override
  State<_DriveVaultPage> createState() => _DriveVaultPageState();
}

class _DriveVaultPageState extends State<_DriveVaultPage> {
  List<FileRecord>? _files;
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

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final settings = AppScope.of(context).settings;
    final files = _files;
    return Scaffold(
      appBar: AppBar(title: Text(l.vaultDriveTitle)),
      body: files == null
          ? const Center(child: CircularProgressIndicator())
          : files.isEmpty
          ? Center(child: Text(l.vaultEmpty))
          : ListView(
              children: [
                for (final f in files)
                  ListTile(
                    key: Key('vault-file-${f.id}'),
                    leading: const Icon(Icons.insert_drive_file_outlined),
                    title: Text(
                      f.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: TextButton(
                      key: Key('vault-unhide-${f.id}'),
                      onPressed: () {
                        settings.vaultShowDrive([f.id]);
                        setState(() => _files = [...files]..remove(f));
                      },
                      child: Text(l.vaultUnhide),
                    ),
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

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final settings = AppScope.of(context).settings;
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: Text(l.vaultGalleryTitle)),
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
                return InkWell(
                  key: Key('vault-media-${m.path}'),
                  onTap: () {
                    settings.vaultShowGallery([m.backupKey]);
                    setState(() => _items = [...items]..remove(m));
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(
                        File(m.path),
                        fit: BoxFit.cover,
                        cacheWidth: 256,
                        errorBuilder: (_, _, _) => const ColoredBox(
                          color: Colors.black12,
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      ),
                      const Positioned(
                        right: 4,
                        bottom: 4,
                        child: Icon(
                          Icons.lock_open,
                          size: 18,
                          color: Colors.white,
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
