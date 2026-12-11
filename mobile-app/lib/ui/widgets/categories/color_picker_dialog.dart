import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import '../../../utils/hex_color.dart';

/// Full color picker: saturation/value area, hue slider, preview and a hex
/// field. Resolves to the chosen opaque ARGB, or null when cancelled.
Future<int?> showCategoryColorPicker(
  BuildContext context, {
  required int initialArgb,
}) {
  return showDialog<int>(
    context: context,
    builder: (_) => _ColorPickerDialog(initialArgb: initialArgb),
  );
}

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({required this.initialArgb});

  final int initialArgb;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late HSVColor _hsv = HSVColor.fromColor(Color(widget.initialArgb));
  late final TextEditingController _hex = TextEditingController(
    text: formatHexRgb(widget.initialArgb),
  );
  late int _argb = widget.initialArgb;
  bool _hexValid = true;

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _onPicked(HSVColor hsv) {
    setState(() {
      _hsv = hsv;
      _argb = hsv.toColor().toARGB32();
      _hexValid = true;
      _hex.text = formatHexRgb(_argb);
    });
  }

  void _onHexChanged(String text) {
    final argb = parseHexArgb(text);
    setState(() {
      _hexValid = argb != null;
      if (argb != null) {
        _argb = argb;
        _hsv = HSVColor.fromColor(Color(argb));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Pick a color'),
      content: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  // The area's gradient takes the size it is given; without
                  // an explicit width the Column hands it zero.
                  width: double.infinity,
                  height: 180,
                  child: ColorPickerArea(_hsv, _onPicked, PaletteType.hsv),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 40,
                child: ColorPickerSlider(TrackType.hue, _hsv, _onPicked),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    key: const ValueKey('color-preview'),
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Color(_argb),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: _hex,
                      onChanged: _onHexChanged,
                      autocorrect: false,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 7,
                      decoration: InputDecoration(
                        prefixText: '#',
                        counterText: '',
                        errorText: _hexValid
                            ? null
                            : 'Enter 6 hex digits, e.g. A6DA95',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _hexValid ? () => Navigator.pop(context, _argb) : null,
          child: const Text('Use color'),
        ),
      ],
    );
  }
}
