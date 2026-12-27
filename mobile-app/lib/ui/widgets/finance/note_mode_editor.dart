import 'package:flutter/material.dart';

import '../../../models/finance/transaction.dart';
import 'amount_display.dart';

/// Note mode of the add/edit sheets: the amount readout, unchanged from the
/// keypad screen so only the keypad/keyboard swaps, above the note field.
/// Tapping the readout calls [onTapAmount]; the keyboard's done key calls
/// [onDone].
class NoteModeEditor extends StatelessWidget {
  const NoteModeEditor({
    required this.input,
    required this.currency,
    required this.controller,
    required this.onTapAmount,
    required this.onDone,
    super.key,
  });

  final String input;
  final String currency;
  final TextEditingController controller;
  final VoidCallback onTapAmount;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AmountDisplay(input: input, currency: currency, onTap: onTapAmount),
      const SizedBox(height: 4),
      TextField(
        controller: controller,
        autofocus: true,
        maxLength: kNoteMaxLength,
        keyboardType: TextInputType.text,
        maxLines: null,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => onDone(),
        decoration: const InputDecoration(
          labelText: 'Note (optional)',
          border: OutlineInputBorder(),
        ),
      ),
    ],
  );
}
