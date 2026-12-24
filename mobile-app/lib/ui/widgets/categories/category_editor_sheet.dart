import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/categories_repository.dart';
import '../../../models/finance/category.dart';
import '../../../state/finance_providers.dart';
import '../../../state/providers.dart';
import '../../../theme/category_palette.dart';
import '../../../utils/hex_color.dart';
import '../keyboard_inset.dart';
import '../sheet_parts.dart';
import 'category_avatar.dart';
import 'category_icon_picker.dart';
import 'color_picker_dialog.dart';

/// Add ([existing] null) or edit a category. Resolves to the saved
/// [Category], or null if dismissed.
Future<Category?> showCategoryEditorSheet(
  BuildContext context, {
  Category? existing,
}) {
  return showModalBottomSheet<Category>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _CategoryEditorSheet(existing: existing),
  );
}

class _CategoryEditorSheet extends ConsumerStatefulWidget {
  const _CategoryEditorSheet({this.existing});

  final Category? existing;

  @override
  ConsumerState<_CategoryEditorSheet> createState() =>
      _CategoryEditorSheetState();
}

class _CategoryEditorSheetState extends ConsumerState<_CategoryEditorSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  int? _argb;
  late String _iconKey = widget.existing?.iconKey ?? kFallbackCategoryIcon;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _argb = widget.existing?.argb;
    if (_argb == null) {
      ref
          .read(categoriesRepositoryProvider)
          .suggestColor()
          .catchError((_) => kCategoryAccentPool.first)
          .then((c) {
            if (mounted) setState(() => _argb = c);
          });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickCustom() async {
    final picked = await showCategoryColorPicker(
      context,
      initialArgb: _argb ?? kCategoryAccentPool.first,
    );
    if (picked != null && mounted) setState(() => _argb = picked);
  }

  Future<void> _save() async {
    final argb = _argb;
    if (argb == null || _saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(categoriesRepositoryProvider);
    try {
      final existing = widget.existing;
      final Category saved;
      if (existing == null) {
        saved = await repo.insert(name: name, argb: argb, iconKey: _iconKey);
      } else {
        await repo.update(
          existing.id,
          name: name,
          argb: argb,
          iconKey: _iconKey,
        );
        saved = Category(
          id: existing.id,
          name: name,
          argb: argb,
          sortOrder: existing.sortOrder,
          iconKey: _iconKey,
        );
      }
      if (!mounted) return;
      refreshAllFinance(ref);
      Navigator.pop(context, saved);
    } on DuplicateCategoryNameException {
      if (!mounted) return;
      setState(() => _error = 'A category with this name already exists');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not save category')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final argb = _argb;
    final isPoolColor = argb != null && kCategoryAccentPool.contains(argb);
    // Until the suggested colour arrives, preview with the pool's first.
    final previewColor = Color(argb ?? kCategoryAccentPool.first);
    return SafeArea(
      bottom: false,
      child: KeyboardInset(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SheetTitle(
                      widget.existing == null
                          ? 'New category'
                          : 'Edit category',
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Column(
                        children: [
                          CategoryAvatar(
                            iconKey: _iconKey,
                            color: previewColor,
                            size: 56,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Preview',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _name,
                      autofocus: widget.existing == null,
                      maxLength: kCategoryNameMaxLength,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                      onSubmitted: (_) => _save(),
                      decoration: InputDecoration(
                        labelText: 'Name',
                        errorText: _error,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final c in kCategoryAccentPool)
                          _Swatch(
                            argb: c,
                            selected: c == argb,
                            onTap: () => setState(() => _argb = c),
                          ),
                        _CustomSwatch(
                          selectedArgb: isPoolColor ? null : argb,
                          onTap: _pickCustom,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('Icon', style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: (MediaQuery.sizeOf(context).height * 0.32).clamp(
                        160.0,
                        280.0,
                      ),
                      child: CategoryIconPicker(
                        selected: _iconKey,
                        color: previewColor,
                        onSelected: (k) => setState(() => _iconKey = k),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: argb == null || _saving ? null : _save,
                  child: const Text('Save'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.argb,
    required this.selected,
    required this.onTap,
  });

  final int argb;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        key: selected
            ? ValueKey('swatch-selected-${formatHexRgb(argb)}')
            : ValueKey('swatch-${formatHexRgb(argb)}'),
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: Color(argb),
          shape: BoxShape.circle,
          border: selected
              ? Border.all(color: scheme.onSurface, width: 2)
              : null,
        ),
        child: selected
            ? Icon(Icons.check, size: 18, color: scheme.surface)
            : null,
      ),
    );
  }
}

/// Rainbow "+" that opens the full picker; shows the custom color once one is
/// chosen.
class _CustomSwatch extends StatelessWidget {
  const _CustomSwatch({required this.selectedArgb, required this.onTap});

  final int? selectedArgb;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final custom = selectedArgb;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        key: const ValueKey('swatch-custom'),
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: custom == null ? null : Color(custom),
          gradient: custom == null
              ? const SweepGradient(
                  colors: [
                    Color(0xFFFF5F5F),
                    Color(0xFFFFD35F),
                    Color(0xFF8FFF5F),
                    Color(0xFF5FFFE0),
                    Color(0xFF5F8FFF),
                    Color(0xFFD35FFF),
                    Color(0xFFFF5F5F),
                  ],
                )
              : null,
          border: custom == null
              ? null
              : Border.all(color: scheme.onSurface, width: 2),
        ),
        child: Icon(
          custom == null ? Icons.add : Icons.check,
          size: 18,
          color: custom == null ? Colors.white : scheme.surface,
        ),
      ),
    );
  }
}
