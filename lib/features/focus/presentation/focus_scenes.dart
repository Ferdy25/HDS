part of 'focus_garden.dart';

enum FocusLook { timer, flowers, ship }

const _blue = Color(0xff152e48);

class GardenChoice extends StatelessWidget {
  const GardenChoice({
    super.key,
    required this.selected,
    required this.onChanged,
    this.light = false,
  });
  final FocusLook selected;
  final ValueChanged<FocusLook> onChanged;
  final bool light;
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 324),
      child: Material(
        color: light ? const Color(0xfff9fcff) : homeGlass,
        borderRadius: BorderRadius.circular(28),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: LayoutBuilder(
            builder: (_, b) {
              final compact = b.maxWidth < 275;
              return Row(
                children: [
                  for (final (v, label, icon) in [
                    (FocusLook.timer, 'Timer', Icons.timer_outlined),
                    (
                      FocusLook.flowers,
                      'Flowers',
                      Icons.local_florist_outlined,
                    ),
                    (FocusLook.ship, 'Ship', Icons.rocket_launch_outlined),
                  ])
                    Expanded(
                      flex: v == FocusLook.flowers ? 12 : 10,
                      child: Semantics(
                        selected: selected == v,
                        child: TextButton(
                          onPressed: () => onChanged(v),
                          style: TextButton.styleFrom(
                            backgroundColor: selected == v
                                ? homeHighlight
                                : null,
                            foregroundColor: selected == v
                                ? homeBackground
                                : light
                                ? _blue
                                : hdsInk,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size(0, 44),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!compact) ...[
                                  Icon(icon, size: 18),
                                  const SizedBox(width: 5),
                                ],
                                Text(
                                  label,
                                  style: const TextStyle(
                                    fontFamily: 'HdsSans',
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

class FocusDial extends StatelessWidget {
  const FocusDial({
    super.key,
    required this.title,
    required this.time,
    required this.mode,
    required this.remaining,
    this.onBreak = false,
  });
  final String title, time, mode;
  final double remaining;
  final bool onBreak;
  @override
  Widget build(BuildContext context) => Center(
    child: LayoutBuilder(
      builder: (_, box) {
        final diameter = math.max(1.0, math.min(310.0, box.maxWidth - 8));
        return SizedBox.square(
          dimension: diameter,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: remaining.clamp(0.0, 1.0),
                  color: homeOrange,
                  backgroundColor: hdsSelected,
                  strokeWidth: 9,
                  strokeCap: StrokeCap.round,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                    width: 260,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          onBreak ? Icons.coffee_outlined : Icons.spa_outlined,
                          color: homeOrange,
                          size: 35,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: hdsInk,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            time,
                            style: const TextStyle(
                              fontSize: 56,
                              fontWeight: FontWeight.w800,
                              color: hdsInk,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: hdsSelected,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            mode,
                            style: const TextStyle(
                              color: homeHighlight,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class FocusLandscape extends StatelessWidget {
  const FocusLandscape({
    super.key,
    required this.look,
    required this.level,
    required this.lost,
    required this.title,
    required this.time,
    required this.onSelect,
    required this.onExit,
    required this.controls,
    this.exitLabel = 'Minimize session',
    this.paused = false,
  });
  final FocusLook look;
  final double level, lost;
  final String title, time, exitLabel;
  final ValueChanged<FocusLook> onSelect;
  final VoidCallback onExit;
  final bool paused;
  final Widget controls;
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xff24644a),
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > box.maxHeight * 1.16 && box.maxWidth > 550;
        final panel = Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
          child: DefaultTextStyle(
            style: const TextStyle(
              fontFamily: 'Poppins',
              color: Colors.white,
              fontSize: 14,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (wide)
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    time,
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                      height: 1.16,
                      fontSize: 62,
                      letterSpacing: -1.3,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 9),
                controls,
              ],
            ),
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            FocusGarden(
              key: ValueKey(look),
              progress: level,
              lost: lost,
              ship: look == FocusLook.ship,
              paused: paused,
              wide: wide,
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Material(
                          color: Colors.white,
                          shape: const CircleBorder(),
                          child: IconButton(
                            tooltip: exitLabel,
                            icon: const Icon(Icons.close, color: _blue),
                            onPressed: onExit,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Align(
                            alignment: wide
                                ? Alignment.centerRight
                                : Alignment.center,
                            child: GardenChoice(
                              selected: look,
                              light: true,
                              onChanged: onSelect,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (!wide)
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'Poppins',
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    Expanded(
                      child: Align(
                        alignment: wide
                            ? Alignment.centerRight
                            : Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: wide
                                ? math.min(370, box.maxWidth * .48)
                                : 410,
                            maxHeight: wide
                                ? box.maxHeight
                                : box.maxHeight * .60,
                          ),
                          child: SingleChildScrollView(
                            child: SizedBox(
                              width: double.infinity,
                              child: panel,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class FocusFinale extends StatefulWidget {
  const FocusFinale({super.key, required this.look, required this.onDone});
  final FocusLook look;
  final VoidCallback onDone;
  @override
  State<FocusFinale> createState() => _FinaleState();
}

class _FinaleState extends State<FocusFinale>
    with SingleTickerProviderStateMixin {
  late final AnimationController animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4900),
  );
  bool started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (started) return;
    started = true;
    if (homeReducedMotion(context)) {
      animation.duration = const Duration(milliseconds: 1600);
    }
    animation.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    child: Stack(
      fit: StackFit.expand,
      children: [
        FocusGarden(
          progress: 1,
          lost: 0,
          ship: widget.look == FocusLook.ship,
          finale: animation,
        ),
        SafeArea(
          child: Align(
            alignment: const Alignment(0, .83),
            child: FilledButton.icon(
              onPressed: widget.onDone,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: _blue,
                padding: const EdgeInsets.symmetric(
                  vertical: 17,
                  horizontal: 25,
                ),
              ),
              icon: const Icon(Icons.check_circle, color: Color(0xff008462)),
              label: const Text(
                'Session complete',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class FocusGarden extends StatefulWidget {
  const FocusGarden({
    super.key,
    required this.progress,
    required this.lost,
    this.ship = false,
    this.paused = false,
    this.wide = false,
    this.finale,
  });
  final double progress, lost;
  final bool ship, paused, wide;
  final Animation<double>? finale;
  @override
  State<FocusGarden> createState() => _SceneState();
}

class _SceneState extends State<FocusGarden>
    with SingleTickerProviderStateMixin {
  late final AnimationController breeze = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  bool reduced = false;
  void update() {
    if (reduced || widget.paused || widget.finale != null) {
      breeze.stop();
    } else if (!breeze.isAnimating) {
      breeze.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduced = homeReducedMotion(context);
    update();
  }

  @override
  void didUpdateWidget(FocusGarden old) {
    super.didUpdateWidget(old);
    update();
  }

  @override
  void dispose() {
    breeze.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(isComplex: true, painter: _Vista(widget.ship)),
        ),
        RepaintBoundary(
          child: TweenAnimationBuilder<double>(
            tween: Tween(
              begin: (widget.progress + widget.lost * .38).clamp(0.0, 1.0),
              end: widget.progress,
            ),
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 820),
            curve: Curves.easeOut,
            builder: (_, level, _) => CustomPaint(
              willChange: !reduced,
              painter: _Motion(
                widget.ship,
                level,
                widget.lost,
                widget.finale ?? breeze,
                widget.finale != null,
                widget.wide,
                reduced,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
