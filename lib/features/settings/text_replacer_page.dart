import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../l10n/app_localizations.dart';

/// Edits the text replacer rules (`from=>to`), applied to outgoing messages.
class TextReplacerPage extends StatefulWidget {
  const TextReplacerPage({super.key});

  @override
  State<TextReplacerPage> createState() => _TextReplacerPageState();
}

class _TextReplacerPageState extends State<TextReplacerPage> {
  final _from = TextEditingController();
  final _to = TextEditingController();

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final rules = settings.replacements;
        return Scaffold(
          appBar: AppBar(title: Text(l.textReplacer)),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(l.textReplacerNote),
              const SizedBox(height: 12),
              TextField(
                key: const Key('replace-from'),
                controller: _from,
                decoration: InputDecoration(labelText: l.replaceFrom),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('replace-to'),
                controller: _to,
                decoration: InputDecoration(labelText: l.replaceTo),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  key: const Key('replace-add'),
                  onPressed: () {
                    if (_from.text.isEmpty) return;
                    settings.setReplacements([
                      ...rules,
                      '${_from.text}=>${_to.text}',
                    ]);
                    _from.clear();
                    _to.clear();
                  },
                  child: Text(l.replaceAdd),
                ),
              ),
              const Divider(),
              for (var i = 0; i < rules.length; i++)
                ListTile(
                  key: Key('replace-rule-$i'),
                  title: Text(rules[i].replaceFirst('=>', '  →  ')),
                  trailing: IconButton(
                    key: Key('replace-delete-$i'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => settings.setReplacements([
                      for (var j = 0; j < rules.length; j++)
                        if (j != i) rules[j],
                    ]),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
