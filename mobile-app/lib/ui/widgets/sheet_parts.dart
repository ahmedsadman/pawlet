import 'package:flutter/material.dart';

/// Padded, scrollable column that every Pawlet bottom sheet sits in.
class SheetBody extends StatelessWidget {
  const SheetBody({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    ),
  );
}

/// Rounded accent tile that heads a sheet.
class SheetIcon extends StatelessWidget {
  const SheetIcon(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: scheme.primary),
    );
  }
}

/// A sheet's bold headline.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
    );
  }
}

/// Muted lead paragraph under a sheet's title.
class SheetLead extends StatelessWidget {
  const SheetLead(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.outline,
        height: 1.4,
      ),
    );
  }
}

/// Full-width primary button, with an optional full-width text button below.
class SheetActions extends StatelessWidget {
  const SheetActions({
    required this.primary,
    required this.onPrimary,
    this.secondary,
    this.onSecondary,
    super.key,
  });

  final String primary;
  final VoidCallback onPrimary;
  final String? secondary;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: double.infinity,
        child: FilledButton(onPressed: onPrimary, child: Text(primary)),
      ),
      if (secondary != null) ...[
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          child: TextButton(onPressed: onSecondary, child: Text(secondary!)),
        ),
      ],
    ],
  );
}

/// Muted icon + caption line for a sheet's fine print.
class SheetNoteRow extends StatelessWidget {
  const SheetNoteRow({required this.icon, required this.text, super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.outline),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
