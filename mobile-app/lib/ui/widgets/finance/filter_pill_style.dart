import 'package:flutter/material.dart';

/// Compact 32dp outlined pill shared by the finance filter controls (date
/// range, sort). Only the visual size shrinks: the tap target stays padded to
/// the 48dp minimum.
ButtonStyle filterPillStyle(
  ThemeData theme, {
  required Color foreground,
  EdgeInsetsGeometry padding = const EdgeInsets.only(left: 10, right: 12),
}) => OutlinedButton.styleFrom(
  foregroundColor: foreground,
  minimumSize: const Size(0, 32),
  maximumSize: const Size(double.infinity, 32),
  padding: padding,
  textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
  iconSize: 14,
  visualDensity: VisualDensity.standard,
  tapTargetSize: MaterialTapTargetSize.padded,
  side: BorderSide(color: theme.colorScheme.outline),
  shape: const StadiumBorder(),
);
