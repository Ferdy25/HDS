import 'package:flutter/material.dart';

/// Crop inside the JPEG edge so the light matte never reaches the corners.
class HdsMark extends StatelessWidget {
  const HdsMark({super.key, required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .30),
    child: Transform.scale(
      scale: 1.055,
      child: Image.asset(
        'android/app/src/main/res/drawable-nodpi/hds_book.jpg',
        width: size,
        height: size,
        fit: BoxFit.cover,
        semanticLabel: 'HDS',
        filterQuality: FilterQuality.medium,
      ),
    ),
  );
}

class HdsBootLogo extends StatelessWidget {
  const HdsBootLogo({super.key});
  @override
  Widget build(BuildContext context) {
    const mark = HdsMark(size: 112);
    return Scaffold(
      backgroundColor: const Color(0xff141517),
      body: Center(
        child: MediaQuery.disableAnimationsOf(context)
            ? mark
            : TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 530),
                curve: Curves.easeOutCubic,
                child: mark,
                builder: (_, t, child) => Transform.translate(
                  offset: Offset(0, 10 * (1 - t)),
                  child: Transform.scale(scale: .9 + .1 * t, child: child),
                ),
              ),
      ),
    );
  }
}
