import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

const folderPurple = Color(0xff7047eb),
    folderYellow = Color(0xffffc94d),
    folderLime = Color(0xffcddf89),
    folderBlue = Color(0xff70bdeb),
    folderPink = Color(0xfff394b1),
    folderDark = Color(0xff252525),
    folderDone = Color(0xff777777),
    folderError = Color(0xffd93636),
    homeSecondary = Color(0xff303030),
    homeSurface = Color(0xff262626),
    homeMuted = Color(0xffb9bbc0);
const homeBackground = Color(0xFF141517);
const homeGlass = Color(0xFF29282A);
const homeOrange = Color(0xFFFF8700);
const homeHighlight = Color(0xFFFFAE55);

bool homeReducedMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.accessibleNavigationOf(context);

// Called after layout or from a timer/scroll notification, not during build.
bool homeRegionVisible(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) {
    return false;
  }
  if (RenderAbstractViewport.maybeOf(box) case final RenderBox viewport) {
    if (viewport.attached && viewport.hasSize) {
      final origin = box.localToGlobal(Offset.zero, ancestor: viewport);
      return (origin & box.size).overlaps(Offset.zero & viewport.size);
    }
  }
  return true;
}

/// Full-surface fill; painting never changes the foreground or domain state.
class LiquidFillContainer extends StatefulWidget {
  const LiquidFillContainer({
    super.key,
    required this.fraction,
    required this.fill,
    required this.track,
    required this.child,
    this.vertical = false,
    this.highlight,
    this.radius = 14,
    this.animateWave = true,
  });
  final double fraction;
  final Color fill;
  final Color track;
  final bool vertical;
  final Color? highlight;
  final double radius;
  final bool animateWave;
  final Widget child;

  @override
  State<LiquidFillContainer> createState() => _LiquidFillContainerState();
}

class _LiquidFillContainerState extends State<LiquidFillContainer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5000),
  );
  ScrollPosition? _position;
  bool _enabled = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_updateWave);
      _position = position;
      _position?.addListener(_updateWave);
    }
    _enabled =
        !homeReducedMotion(context) && TickerMode.valuesOf(context).enabled;
    _afterLayout();
  }

  @override
  void didUpdateWidget(covariant LiquidFillContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _afterLayout();
  }

  void _afterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _updateWave();
      }
    });
  }

  void _updateWave() {
    if (!mounted) {
      return;
    }
    final animate =
        _enabled &&
        _foreground &&
        widget.animateWave &&
        widget.fraction > 0 &&
        widget.fraction < 1 &&
        (ModalRoute.of(context)?.isCurrent ?? true) &&
        homeRegionVisible(context);
    if (animate && !_wave.isAnimating) {
      _wave.repeat();
    } else if (!animate && _wave.isAnimating) {
      _wave.stop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updateWave();
  }

  @override
  void dispose() {
    _position?.removeListener(_updateWave);
    WidgetsBinding.instance.removeObserver(this);
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = homeReducedMotion(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(
                  end: widget.fraction.clamp(0.0, 1.0).toDouble(),
                ),
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 650),
                curve: Curves.easeInOutCubic,
                builder: (context, fraction, _) => CustomPaint(
                  painter: _LiquidPainter(
                    fraction: fraction,
                    wave: _wave,
                    fill: widget.fill,
                    track: widget.track,
                    highlight: widget.highlight,
                    vertical: widget.vertical,
                    moving: widget.animateWave && !reduce,
                  ),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _LiquidPainter extends CustomPainter {
  _LiquidPainter({
    required this.fraction,
    required this.wave,
    required this.fill,
    required this.track,
    required this.highlight,
    required this.vertical,
    required this.moving,
  }) : super(repaint: wave);
  final double fraction;
  final Animation<double> wave;
  final Color fill;
  final Color track;
  final bool vertical;
  final Color? highlight;
  final bool moving;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = track);
    if (fraction <= 0 || size.isEmpty) {
      return;
    }
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [highlight ?? fill, fill],
      ).createShader(rect);
    if (fraction >= 1) {
      canvas.drawRect(rect, paint);
      return;
    }
    if (vertical) {
      canvas.translate(0, size.height);
      canvas.rotate(-math.pi / 2);
      size = Size(size.height, size.width);
    }
    final boundary = size.width * fraction;
    final amplitude = moving
        ? math.min(4.0, math.min(boundary, size.width - boundary) * .55)
        : 0.0;
    final edge = Path();
    for (var i = 0; i <= 48; i++) {
      final y = size.height * i / 48;
      final x =
          boundary +
          amplitude * math.sin(i / 48 * math.pi * 2 + wave.value * math.pi * 2);
      if (i == 0) {
        edge.moveTo(x, y);
      } else {
        edge.lineTo(x, y);
      }
    }
    final path = Path.from(edge)
      ..lineTo(0, size.height)
      ..lineTo(0, 0)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _LiquidPainter oldDelegate) =>
      vertical != oldDelegate.vertical ||
      fraction != oldDelegate.fraction ||
      fill != oldDelegate.fill ||
      track != oldDelegate.track ||
      highlight != oldDelegate.highlight ||
      moving != oldDelegate.moving ||
      wave != oldDelegate.wave;
}
