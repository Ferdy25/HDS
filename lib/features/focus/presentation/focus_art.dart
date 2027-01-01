part of 'focus_garden.dart';

// Landscape is a separate display list. Only the moving layer repaints.
const _tau = math.pi * 2;
double _unit(num v) => v.clamp(0.0, 1.0).toDouble();
double _ease(num v) => Curves.easeInOutCubic.transform(_unit(v));

class _Art {
  _Art(this.c);
  final Canvas c;
  final p = Paint();
  void oval(double x, double y, double w, double h, int col) {
    c.drawOval(
      Rect.fromCenter(center: Offset(x, y), width: w, height: h),
      p..color = Color(col),
    );
  }

  void glow(Offset center, double r, int col) {
    final color = Color(col);
    c.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(colors: [color, color.withAlpha(0)])
            .createShader(Rect.fromCircle(center: center, radius: r)),
    );
  }

  void line(Offset a, Offset b, int color, double width) {
    c.drawLine(
      a,
      b,
      Paint()
        ..color = Color(color)
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
  }

  Paint shade(Rect rect, List<int> colors, {bool horizontal = false}) {
    return Paint()
      ..shader = LinearGradient(
        begin: horizontal ? Alignment.centerLeft : Alignment.topCenter,
        end: horizontal ? Alignment.centerRight : Alignment.bottomCenter,
        colors: colors.map(Color.new).toList(),
      ).createShader(rect);
  }

  void slab(Rect box, double r, List<int> colors, {bool horizontal = false}) {
    c.drawRRect(
      RRect.fromRectAndRadius(box, Radius.circular(r)),
      shade(box, colors, horizontal: horizontal),
    );
  }
}

class _Vista extends CustomPainter {
  const _Vista(this.ship);
  final bool ship;
  @override
  void paint(Canvas c, Size size) {
    final a = _Art(c), w = size.width, h = size.height, u = size.shortestSide;
    final box = Offset.zero & size;
    c.drawRect(
      box,
      a.shade(
        box,
        ship
            ? [0xff182e54, 0xff174964, 0xff25536c, 0xff102640]
            : [0xff25906b, 0xff257f5e, 0xff28684f, 0xff114b40],
      ),
    );
    // Soft atmospheric light painted once, separate from the animated subject.
    a.glow(Offset(w * .10, h * .19), u * .9, ship ? 0x99478ed0 : 0x997ab85d);
    a.glow(Offset(w * .93, h * .36), u * .95, ship ? 0x8075aad5 : 0x90b0cf72);
    a.glow(Offset(w * .52, h * .47), u * .42, ship ? 0x7045c9df : 0x90b6df86);
    if (ship) {
      final rng = math.Random(41);
      for (int i = 0; i < 66; i++) {
        final x = rng.nextDouble() * w;
        final y = rng.nextDouble() * h * .72;
        final r = .8 + rng.nextDouble() * 2;
        a.oval(x, y, r, r, 0xb5fff8e5);
      }
      final moon = Offset(.84 * w, .207 * h);
      final radius = u * .085;
      a.glow(moon, radius * 2, 0x90c1e7f3);
      c.drawCircle(
        moon,
        radius,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-.45, -.5),
            colors: [Color(0xfffffff3), Color(0xffbdc9df)],
          ).createShader(Rect.fromCircle(center: moon, radius: radius)),
      );
      for (int i = 0; i < 11; i++) {
        final point =
            moon +
            Offset.fromDirection(
              rng.nextDouble() * _tau,
              rng.nextDouble() * radius * .72,
            );
        final d = (.07 + rng.nextDouble() * .15) * radius;
        a.oval(point.dx, point.dy, d, d, 0x50918caa);
      }
    }
  }

  @override
  bool shouldRepaint(_Vista old) => old.ship != ship;
}

class _Motion extends CustomPainter {
  _Motion(
    this.ship,
    this.level,
    this.lost,
    this.motion,
    this.finish,
    this.wide,
    this.reduced,
  ) : super(repaint: motion);
  final bool ship, finish, wide, reduced;
  final double level, lost;
  final Animation<double> motion;
  @override
  bool shouldRepaint(_Motion old) =>
      old.ship != ship ||
      old.level != level ||
      old.lost != lost ||
      old.wide != wide ||
      old.finish != finish ||
      old.reduced != reduced ||
      old.motion != motion;
  @override
  void paint(Canvas c, Size size) {
    final t = reduced ? (finish ? 1.0 : 0.0) : motion.value;
    final x = size.width * (wide ? 0.265 : .50),
        y = size.height * (wide ? .51 : .425);
    final scale =
        math.min(
          size.width * (wide ? .40 : .59),
          size.height * (wide ? .62 : .36),
        ) /
        320;
    final a = _Art(c);
    if (ship) {
      final flight = finish ? _ease((t - .12) / .74) : 0.0;
      final start = Offset(x, y + (finish ? 0 : math.sin(t * _tau) * 4));
      final target = Offset(size.width * .84, size.height * .207);
      final pos =
          Offset.lerp(start, target, flight)! +
          Offset(-size.width * .14 * math.sin(flight * math.pi), 0);
      if (flight > .05) {
        final wake = Path()
          ..moveTo(start.dx, start.dy)
          ..quadraticBezierTo(x - size.width * .15, y * .73, pos.dx, pos.dy);
        c.drawPath(
          wake,
          Paint()
            ..strokeWidth = 6 * scale * (1 - flight)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xb3fff2ac),
        );
      }
      c.save();
      c.translate(pos.dx, pos.dy);
      c.rotate(.46 + .68 * flight);
      final s = scale * .87 * (1 - flight * .94);
      c.scale(s, s);
      _craft(a, level, t, finish);
      c.restore();
      if (flight > .9) {
        a.glow(target, scale * (18 + 120 * (flight - .9) * 10), 0xadfffcd2);
      }
    } else {
      c.save();
      c.translate(x, y);
      c.scale(scale, scale);
      _bouquet(a, level, t);
      c.restore();
    }
    if (reduced) return;
    final count = finish
        ? (ship ? 25 : 78)
        : (ship ? 10 : 8 + (lost * 35).floor());
    for (int i = 0; i < count; i++) {
      final f = (t * (finish ? 1.6 : 1) + i * .618) % 1;
      final dx = (i * 77.53 % size.width) + math.sin(f * 8 + i) * 22;
      final dy = size.height * (ship ? 1 - f : f);
      if (ship || (!finish && i < 8)) {
        a.oval(dx, dy, 3, ship ? 6 : 3, 0xeaffffce);
        continue;
      }
      c.save();
      c.translate(dx, dy);
      c.rotate(f * 9 + i);
      final r = scale * (.56 + (i % 7) * .16);
      c.scale(r, r);
      final petal = Path()
        ..moveTo(0, 7)
        ..quadraticBezierTo(-11, -6, -3, -7)
        ..quadraticBezierTo(0, -6, 3, -7)
        ..quadraticBezierTo(10, -4, 0, 7);
      c.drawPath(
        petal,
        a.shade(petal.getBounds(), [
          0xffffe4ea,
          [0xffef558c, 0xffff9277, 0xffda66e4, 0xffffbc2d][i % 4],
        ]),
      );
      c.restore();
    }
  }
}

void _bouquet(_Art a, double level, double t) {
  final c = a.c;
  final stem = Paint()
    ..color = const Color(0xff27794e)
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.9;
  const buds = [
    (-12, -40, 56, 0),
    (55, -62, 42, 1),
    (-78, -13, 38, 2),
    (89, 3, 48, 3),
    (-52, -102, 34, 1),
    (-121, 34, 24, 3),
    (14, -128, 25, 0),
    (104, -87, 24, 2),
    (-117, -69, 20, 0),
    (-46, 35, 49, 3),
    (41, 24, 43, 0),
    (130, -21, 15, 1),
  ];
  const palette = [
    [0xffffe4e6, 0xffff6192, 0xffb41b54],
    [0xfffff6d9, 0xffff993d, 0xffcd4530],
    [0xffffecfb, 0xffc078ef, 0xff692a9b],
    [0xfffff0ea, 0xffff8094, 0xffdf3267],
  ];
  // A seedling is visible even before the first bloom.
  final sprout = Path()
    ..moveTo(0, 116)
    ..quadraticBezierTo(-9, 79, 5, 48);
  c.drawPath(
    sprout,
    Paint()
      ..color = const Color(0xffb4da73)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5
      ..style = PaintingStyle.stroke,
  );
  for (final sign in [-1.0, 1.0]) {
    final leaf = Path()
      ..moveTo(0, 80)
      ..quadraticBezierTo(sign * 12, 42, sign * 47, 44)
      ..quadraticBezierTo(sign * 39, 75, 0, 80);
    c.drawPath(
      leaf,
      a.shade(leaf.getBounds(), [0xffe2ee9a, 0xff69b968, 0xff287d4e]),
    );
  }
  for (final (i, b) in buds.indexed) {
    final k = Curves.easeOut.transform(_unit((level * 13 - i) / 1.8));
    if (k <= 0) continue;
    final x = b.$1 * k + math.sin(t * _tau + i) * 3.8,
        y = 121 + (b.$2 - 121) * k;
    final color = palette[b.$4];
    c.drawPath(
      Path()
        ..moveTo(i % 2 == 0 ? 9 : -9, 121)
        ..quadraticBezierTo(x * .39, 64, x, y),
      stem,
    );
    for (int j = 0; j < 3; j++) {
      final dir = (i + j) % 2 == 0 ? 1 : -1;
      c.save();
      c.translate(x * (.26 + .17 * j), 112 + (y - 112) * (.23 + .165 * j));
      c.rotate(dir * (.72 + j * .28));
      c.scale(k * (1 - j * .08));
      final leaf = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(-25, -28, 1, -54)
        ..quadraticBezierTo(22, -24, 0, 0);
      c.drawPath(
        leaf,
        a.shade(leaf.getBounds(), [0xffa9df58, 0xff349c56, 0xff10684e]),
      );
      a.line(Offset.zero, const Offset(1, -47), 0xa2dcf891, 1);
      for (int n = 0; n < 3; n++) {
        a.line(
          Offset(0, -9 - n * 9),
          Offset(dir * 8.0, -18 - n * 9),
          0x74c0e281,
          .9,
        );
      }
      c.restore();
    }
    c.save();
    c.translate(x, y);
    c.rotate(i * .93 + .065 * math.sin(t * _tau + i));
    final radius = b.$3 * k;
    c.scale(radius / 50, radius / 50);

    // Overlapping curled petals. Outer petals unfurl before the spiral centre.
    for (int row = 0; row < 4; row++) {
      final n = 8 - row;
      c.save();
      c.scale(1 - row * .21);
      c.rotate(row * .41);
      for (int j = 0; j < n; j++) {
        c.rotate(_tau / n);
        final d = math.sin(i + 3 * j) * 4;
        final petal = Path()
          ..moveTo(-4, 1)
          ..cubicTo(-10, -6, -36, -23, -22, -44 + d)
          ..quadraticBezierTo(-7, -56 + d, 7, -48 + d)
          ..cubicTo(39, -47 + d, 29, -8, -4, 1);
        c.drawPath(
          petal,
          a.shade(petal.getBounds(), [color.first, color[1], color[2]]),
        );
        final lip = Path()
          ..moveTo(-22, -43 + d)
          ..quadraticBezierTo(-12, -55 + d, 7, -48 + d)
          ..quadraticBezierTo(18, -47 + d, 23, -36 + d)
          ..quadraticBezierTo(6, -46 + d, -4, -39 + d)
          ..quadraticBezierTo(-17, -36 + d, -22, -43 + d);
        c.drawPath(
          lip,
          a.shade(lip.getBounds(), [
            color.first,
            Color.lerp(Color(color.first), Color(color[1]), .50)!.toARGB32(),
          ]),
        );
      }
      c.restore();
    }
    a.oval(0, 0, 14, 13, color[2]);
    c.drawArc(
      const Rect.fromLTWH(-6, -6, 13, 11),
      .1,
      4.8,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Color(color.first),
    );
    c.restore();
  }
  for (final dir in [-1, 1]) {
    c.save();
    c.scale(dir.toDouble(), 1);
    for (int i = 0; i < 3; i++) {
      final leaf = Path()
        ..moveTo(0, 126)
        ..quadraticBezierTo(35, 74 - i * 4, 110 + i * 14, 62 - i * 11)
        ..quadraticBezierTo(68, 118, 0, 126);
      c.drawPath(leaf, a.shade(leaf.getBounds(), [0xff88c948, 0xff17784e]));
      c.rotate(.19);
    }
    c.restore();
  }
  // Wrapped stems and ribbon.
  final paper = Path()
    ..moveTo(-74, 84)
    ..lineTo(57, 126)
    ..lineTo(5, 158)
    ..close();
  c.drawPath(paper, a.shade(paper.getBounds(), [0xfffff9e8, 0xffffb883]));
  final fold = Path()
    ..moveTo(74, 83)
    ..lineTo(30, 156)
    ..lineTo(-46, 125)
    ..close();
  c.drawPath(fold, a.shade(fold.getBounds(), [0xfffff7ce, 0xffffc990]));
  a.slab(const Rect.fromLTWH(-33, 125, 67, 11), 4, [0xffff7d88, 0xffdb316e]);
  for (final side in [-1, 1]) {
    c.save();
    c.scale(side.toDouble(), 1);
    final bow = Path()
      ..moveTo(0, 130)
      ..cubicTo(58, 67, 69, 156, 0, 130);
    c.drawPath(
      bow,
      a.shade(bow.getBounds(), [0xffffb0a0, 0xfff05177, 0xffbc1956]),
    );
    c.restore();
  }
  a.oval(0, 128, 23, 20, 0xfff4376e);
}

void _craft(_Art a, double level, double t, bool launch) {
  final c = a.c;
  const white = [0xff7f92a9, 0xfff6feff, 0xffc6d9ea, 0xff849cb7, 0xff526886];
  const alloy = [0xff222f49, 0xff5f7797, 0xffb8cddd, 0xff3a5075, 0xff212d54];
  const copper = [0xffa13931, 0xffffbd62, 0xffff852d, 0xffc74727];
  double phase(double from) => _ease((level - from) / .17);
  void engine(double x, double y, double r) {
    c.save();
    c.translate(x, y);
    c.scale(r, r);
    final burn = launch ? _unit(t * 7) : _unit((level - .80) * 5);
    if (burn > 0) {
      final length =
          burn * ((launch ? 149 : 62) + 11 * math.sin(t * _tau * 12));
      a.glow(const Offset(0, 22), 57, 0xab40efff);
      final jet = Path()
        ..moveTo(-17, 4)
        ..quadraticBezierTo(-12, 44, 0, 19 + length)
        ..quadraticBezierTo(18, 34, 16, 4)
        ..close();
      c.drawPath(
        jet,
        a.shade(jet.getBounds(), [
          0xffffffff,
          0xffaaffff,
          0xff5acbff,
          0x001f83ff,
        ]),
      );
      a.oval(0, 8 + length * .22, 15, 18 + length * .48, 0xe5ffffff);
    }
    for (var k = 0; k < 4; k++) {
      a.slab(
        Rect.fromLTWH(-21.0 - k, 7.0 * k - 13, 42.0 + 2 * k, 6),
        1,
        alloy,
        horizontal: true,
      );
    }
    a.oval(0, 14, 47, 10, 0xff173751);
    a.oval(0, 14, 41, 6, burn > 0 ? 0xff84ffff : 0xff6396bb);
    c.restore();
  }

  engine(0, 115, 1.22);
  a.slab(const Rect.fromLTWH(-26, -63, 52, 172), 12, alloy, horizontal: true);
  for (int j = 0; j < 8; j++) {
    a.slab(Rect.fromLTWH(-26, -52 + j * 19, 52, 6), 2, white, horizontal: true);
    a.line(
      Offset(-14, -45 + j * 19),
      Offset(-14, -38 + j * 19),
      0xff58ecff,
      2.8,
    );
  }
  for (final dir in [-1, 1]) {
    final wing = phase(dir == 1 ? 0.11 : .025);
    if (wing == 0) continue;
    c.save();
    c.scale(dir.toDouble(), 1);
    c.translate((1 - wing) * 124, 0);
    final foil = Path()
      ..moveTo(17, -52)
      ..lineTo(132, 57)
      ..lineTo(128, 99)
      ..lineTo(28, 64)
      ..close();
    c.drawPath(
      foil,
      a.shade(foil.getBounds(), [0xfffbfcff, 0xffd6e6f0, 0xff556e96]),
    );
    final ridge = Path()
      ..moveTo(27, -35)
      ..lineTo(122, 65)
      ..lineTo(118, 75)
      ..lineTo(28, 36)
      ..close();
    c.drawPath(ridge, a.shade(ridge.getBounds(), alloy));
    a.line(const Offset(38, 36), const Offset(118, 79), 0xffff9328, 4);
    a.slab(const Rect.fromLTWH(113, 24, 16, 77), 6, alloy, horizontal: true);
    final pod = phase(dir == 1 ? 0.37 : .27);
    if (pod > 0) {
      c.translate((1 - pod) * 77, (1 - pod) * 79);
      engine(82, 91, .81);
      final shell = Path()
        ..moveTo(84, -75)
        ..quadraticBezierTo(54, -56, 58, 66)
        ..lineTo(66, 86)
        ..lineTo(100, 86)
        ..quadraticBezierTo(117, -46, 84, -75);
      c.drawPath(shell, a.shade(shell.getBounds(), white, horizontal: true));
      for (final y in [-20, 42, 61]) {
        a.slab(
          Rect.fromLTWH(59, y.toDouble(), 46, 8),
          1,
          y == 42 ? copper : alloy,
          horizontal: true,
        );
      }
      a.slab(const Rect.fromLTWH(74, -8, 16, 39), 5, alloy);
      for (int j = 0; j < 4; j++) {
        a.line(Offset(77, j * 7), Offset(87, j * 7), 0xff92f4ff, 2);
      }
    }
    c.restore();
  }
  final hull = phase(.43);
  if (hull > 0) {
    c.save();
    c.translate(0, -195 * (1 - hull));
    final body = Path()
      ..moveTo(0, -164)
      ..cubicTo(-39, -118, -47, 26, -32, 97)
      ..lineTo(-23, 108)
      ..lineTo(23, 108)
      ..lineTo(32, 97)
      ..cubicTo(47, 26, 39, -118, 0, -164);
    c.drawPath(body, a.shade(body.getBounds(), white, horizontal: true));
    c.save();
    c.clipPath(body);
    for (int j = 0; j < 12; j++) {
      a.line(
        Offset(-46, 24 * j - 151),
        Offset(46, 24 * j - 151),
        0x8364798a,
        1,
      );
    }
    a.slab(const Rect.fromLTWH(-40, -151, 80, 12), 0, copper, horizontal: true);
    a.slab(const Rect.fromLTWH(-42, 79, 84, 18), 0, copper, horizontal: true);
    for (final d in [-1, 1]) {
      for (int j = 0; j < 6; j++) {
        a.line(
          Offset(d * 24.0, j * 9 + 13),
          Offset(d * 34.0, j * 9 + 11),
          0xff3f597a,
          3,
        );
      }
    }
    c.restore();
    final canopy = phase(.60);
    if (canopy > 0) {
      c.save();
      c.translate(0, -64 * (1 - canopy));
      c.scale(canopy, canopy);
      final glass = Path()
        ..moveTo(0, -107)
        ..quadraticBezierTo(-27, -92, -27, -41)
        ..lineTo(0, -23)
        ..lineTo(27, -41)
        ..quadraticBezierTo(27, -92, 0, -107);
      c.drawPath(
        glass,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0xff334364)
          ..strokeWidth = 6,
      );
      c.drawPath(
        glass,
        a.shade(glass.getBounds(), [
          0xff17496a,
          0xff23c5e9,
          0xffa3f0ff,
          0xff366195,
        ]),
      );
      a.line(const Offset(0, -104), const Offset(0, -23), 0xff254061, 3);
      a.line(const Offset(-26, -63), const Offset(26, -63), 0xff395276, 3);
      a.line(const Offset(-21, -69), const Offset(-11, -91), 0xffc5fbff, 3);
      c.restore();
    }
    a.slab(const Rect.fromLTWH(-11, 8, 22, 51), 6, alloy, horizontal: true);
    for (var j = 0; j < 4; j++) {
      a.oval(
        0,
        17 + j * 11,
        7,
        6,
        level > .7 + j * .07 ? 0xff6cffff : 0xff233855,
      );
    }
    c.restore();
  }
  for (int i = 0; i < 9 && !launch; i++) {
    final pos = Offset.fromDirection(
      i * .72 + _tau * t,
      118 + 14 * math.sin(t * _tau + i),
    );
    a.oval(pos.dx, pos.dy, 3, 3, 0xffffffbe);
  }
}
