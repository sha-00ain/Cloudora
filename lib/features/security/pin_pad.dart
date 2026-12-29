import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';

/// Dots plus a numeric keypad. Reports the digits typed so far; the owner
/// decides when they are complete (the ✓ key calls [onSubmit]).
class PinPad extends StatelessWidget {
  const PinPad({
    required this.value,
    required this.onChanged,
    required this.onSubmit,
    this.maxLength = 8,
    super.key,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmit;
  final int maxLength;

  Widget _key(
    BuildContext context,
    String label,
    VoidCallback? onTap, {
    Key? key,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(6),
      child: SizedBox(
        width: 72,
        height: 56,
        child: Material(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(Radii.card),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(Radii.card),
            onTap: onTap,
            child: Center(
              child: Text(label, style: theme.textTheme.titleLarge),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void add(String d) {
      if (value.length < maxLength) onChanged('$value$d');
    }

    Widget row(List<Widget> c) =>
        Row(mainAxisSize: MainAxisSize.min, children: c);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 24,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < value.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Icon(
                    Icons.circle,
                    size: 14,
                    color: theme.colorScheme.primary,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Gaps.md),
        for (final r in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          row([
            for (final d in r)
              _key(context, d, () => add(d), key: Key('pin-$d')),
          ]),
        row([
          _key(
            context,
            '⌫',
            value.isEmpty
                ? null
                : () => onChanged(value.substring(0, value.length - 1)),
            key: const Key('pin-back'),
          ),
          _key(context, '0', () => add('0'), key: const Key('pin-0')),
          _key(
            context,
            '✓',
            value.isEmpty ? null : onSubmit,
            key: const Key('pin-ok'),
          ),
        ]),
      ],
    );
  }
}
