import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollCacheExtent;

import '../../../models/finance/category.dart';

/// One-line, sideways-scrolling category picker used in the edit sheet.
/// Opens scrolled to the selected chip; tapping the selected chip clears it.
class CategoryChipRow extends StatefulWidget {
  const CategoryChipRow({
    required this.categories,
    required this.selectedId,
    required this.onChanged,
    required this.onAddNew,
    super.key,
  });

  final List<Category> categories;
  final int? selectedId;
  final ValueChanged<int?> onChanged;
  final VoidCallback onAddNew;

  @override
  State<CategoryChipRow> createState() => _CategoryChipRowState();
}

class _CategoryChipRowState extends State<CategoryChipRow> {
  static const double height = 40;
  static const double _fade = 20;

  final _selectedKey = GlobalKey();
  final _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollToSelectedAfterFrame();
  }

  @override
  void didUpdateWidget(CategoryChipRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedId != widget.selectedId ||
        !listEquals(oldWidget.categories, widget.categories)) {
      _scrollToSelectedAfterFrame();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scrollToSelectedAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final obj = _selectedKey.currentContext?.findRenderObject();
      if (obj == null) return;
      // Move only this list, never an enclosing scroll view
      // (Scrollable.ensureVisible would nudge every ancestor).
      final target = RenderAbstractViewport.of(
        obj,
      ).getOffsetToReveal(obj, 0.5).offset;
      final pos = _controller.position;
      _controller.jumpTo(
        target.clamp(pos.minScrollExtent, pos.maxScrollExtent),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) {
          final f = rect.width == 0 ? 0.0 : _fade / rect.width;
          return LinearGradient(
            colors: const [
              Color(0x00000000),
              Color(0xFF000000),
              Color(0xFF000000),
              Color(0x00000000),
            ],
            stops: [0, f, 1 - f, 1],
          ).createShader(rect);
        },
        child: ListView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          // Build every chip so the selected one exists to scroll to. Large
          // but finite: an infinite extent trips a semantics assertion.
          scrollCacheExtent: const ScrollCacheExtent.pixels(100000),
          padding: const EdgeInsets.symmetric(horizontal: _fade),
          children: [
            for (final c in widget.categories)
              _chip(
                key: c.id == widget.selectedId ? _selectedKey : null,
                label: c.name,
                dotKey: ValueKey('chip-dot-${c.id}'),
                color: Color(c.argb),
                selected: c.id == widget.selectedId,
                onTap: () =>
                    widget.onChanged(c.id == widget.selectedId ? null : c.id),
              ),
            _chip(
              label: '+ New',
              color: scheme.onSurfaceVariant,
              selected: false,
              onTap: widget.onAddNew,
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip({
    Key? key,
    Key? dotKey,
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      key: key,
      padding: const EdgeInsets.only(right: 8),
      child: Center(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: selected ? 0.28 : 0.14),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected ? color : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dotKey != null) ...[
                  Container(
                    key: dotKey,
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
