import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Folds the sheet at the perpendicular bisector of the corner and the finger.
/// Both the front clip and the reflected reverse face use the same crease.
class PaperFold {
  PaperFold(this.size, this.corner, this.finger);
  final Size size;
  final Offset corner, finger;
  Offset get middle => (corner + finger) / 2;
  Offset get normal {
    final d = corner - finger;
    return d.distance < .01 ? const Offset(1, 0) : d / d.distance;
  }

  double side(Offset p) {
    final d = p - middle;
    return d.dx * normal.dx + d.dy * normal.dy;
  }

  Offset reflect(Offset p) => p - normal * (2 * side(p));
  List<Offset> polygon(bool fold) {
    final vertices = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(size.width, size.height),
      Offset(0, size.height),
    ];
    final result = <Offset>[];
    for (var i = 0; i < vertices.length; i++) {
      final a = vertices[i], b = vertices[(i + 1) % vertices.length];
      final da = side(a), db = side(b);
      final useA = fold ? da >= 0 : da <= 0;
      final useB = fold ? db >= 0 : db <= 0;
      if (useA) result.add(a);
      if (useA != useB) result.add(a + (b - a) * (da / (da - db)));
    }
    return result;
  }

  Path front() => Path()..addPolygon(polygon(false), true);
  Path back() => Path()..addPolygon(polygon(true).map(reflect).toList(), true);
}

class FoldFrontClip extends CustomClipper<Path> {
  const FoldFrontClip(this.fold);
  final PaperFold fold;
  @override
  Path getClip(Size size) => fold.front();
  @override
  bool shouldReclip(covariant FoldFrontClip oldClipper) => true;
}

class FoldBackPainter extends CustomPainter {
  const FoldBackPainter(this.fold, this.paper);
  final PaperFold fold;
  final Color paper;
  @override
  void paint(Canvas canvas, Size size) {
    final path = fold.back();
    if (path.getBounds().isEmpty) return;
    canvas.drawShadow(path, Colors.black.withValues(alpha: .65), 8, false);
    final n = fold.normal;
    final width = math.max(12.0, (fold.corner - fold.finger).distance / 2);
    final shade = LinearGradient(
      colors: [
        Color.lerp(paper, Colors.black, .24)!,
        paper,
        Color.lerp(paper, Colors.white, .2)!,
      ],
      stops: const [0, .3, 1],
    ).createShader(Rect.fromLTWH(0, 0, width, 1));
    final angle = math.atan2(-n.dy, -n.dx);
    canvas.save();
    canvas.clipPath(path);
    canvas.translate(fold.middle.dx, fold.middle.dy);
    canvas.rotate(angle);
    canvas.drawRect(
      Rect.fromLTWH(0, -size.longestSide * 3, width * 3, size.longestSide * 6),
      Paint()..shader = shade,
    );
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .6
        ..color = Colors.black26,
    );
  }

  @override
  bool shouldRepaint(covariant FoldBackPainter oldDelegate) => true;
}

class DeliberatePagePhysics extends PageScrollPhysics {
  const DeliberatePagePhysics({super.parent});
  @override
  DeliberatePagePhysics applyTo(ScrollPhysics? ancestor) =>
      DeliberatePagePhysics(parent: buildParent(ancestor));
  @override
  double get dragStartDistanceMotionThreshold => 18;
  @override
  double get minFlingDistance => 45;
  @override
  double get minFlingVelocity => 450;
}
