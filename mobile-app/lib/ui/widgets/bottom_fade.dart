import 'package:flutter/material.dart';

/// Fades the bottom edge of a scroll area to hint at more content.
class BottomFade extends StatelessWidget {
  const BottomFade({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (rect) => const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
      stops: [0, 0.9, 1],
    ).createShader(rect),
    child: child,
  );
}
