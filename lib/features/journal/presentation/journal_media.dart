import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../home/presentation/widgets/hds_dark_theme.dart';
import 'media_io.dart' if (dart.library.js_interop) 'media_web.dart';
import '../data/creative_repository.dart';

class JournalImage extends ConsumerStatefulWidget {
  const JournalImage(
    this.owner,
    this.asset, {
    super.key,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.pixels = 960,
    this.paper = false,
    this.videoMime,
    this.posterMs = 0,
  });
  final String owner, asset;
  final BoxFit fit;
  final Alignment alignment;
  final int pixels, posterMs;
  final bool paper;
  final String? videoMime;
  @override
  ConsumerState<JournalImage> createState() => _JournalImageState();
}

class _JournalImageState extends ConsumerState<JournalImage> {
  // Decode previews in series. Queued widgets that left the viewport skip I/O.
  static Future<void> _posters = Future.value();
  int _generation = 0;
  ImageProvider? _image;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  void reset() {
    _generation++;
    final old = _image;
    _image = null;
    if (old != null) unawaited(old.evict());
    failed = false;
  }

  @override
  void didUpdateWidget(JournalImage old) {
    super.didUpdateWidget(old);
    if (old.owner != widget.owner ||
        old.asset != widget.asset ||
        old.pixels != widget.pixels ||
        old.posterMs != widget.posterMs ||
        old.videoMime != widget.videoMime) {
      reset();
      load();
    }
  }

  @override
  void dispose() {
    reset();
    super.dispose();
  }

  void load() {
    final epoch = _generation;
    if (widget.videoMime == null) {
      unawaited(decode(epoch));
    } else {
      _posters = _posters.then((_) => decode(epoch));
    }
  }

  Future<void> decode(int epoch) async {
    if (!mounted || epoch != _generation) return;
    try {
      final repo = ref.read(creativeRepositoryProvider);
      final mime = widget.videoMime;
      final data = mime == null
          ? await repo.readAsset(widget.owner, widget.asset)
          : await videoFrame(
              repo.assetBlocks(widget.owner, widget.asset),
              mime,
              widget.posterMs,
            );
      if (!mounted || epoch != _generation) return;
      if (data == null || data.isEmpty) throw const FormatException();
      final pixels = widget.pixels.clamp(64, widget.paper ? 2160 : 1440);
      setState(
        () => _image = ResizeImage(
          MemoryImage(data),
          width: pixels,
          height: pixels,
          policy: ResizeImagePolicy.fit,
        ),
      );
    } catch (_) {
      if (mounted && epoch == _generation) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isVideo = widget.videoMime != null;
    Widget error() => Center(
      child: Icon(
        isVideo ? Icons.movie_outlined : Icons.broken_image,
        color: hdsMuted,
      ),
    );
    if (failed) return error();
    if (_image == null) return const SizedBox.shrink();
    return Image(
      image: _image!,
      fit: widget.fit,
      filterQuality: widget.paper ? FilterQuality.high : FilterQuality.medium,
      alignment: widget.alignment,
      errorBuilder: (_, _, _) => error(),
    );
  }
}

// Only timestamps are stored. The encrypted source can be used for Undo,
// another crop or a different clip without a second copy.
(int, int) videoBounds(int length, int start, int? end) {
  if (length <= 0) return (0, 0);
  final minimum = math.min(length, 150);
  final left = start.clamp(0, length - minimum);
  return (left, (end ?? length).clamp(left + minimum, length));
}

class JournalVideo extends StatefulWidget {
  const JournalVideo(
    this.repository,
    this.owner,
    this.asset,
    this.mime, {
    super.key,
    this.from = 0,
    this.to,
    this.trim = false,
    this.crop = 1,
    this.ax = 0,
    this.ay = 0,
    this.frameRatio,
    this.contain = true,
  });
  final CreativeRepository repository;
  final String owner, asset, mime;
  final bool trim, contain;
  final int from;
  final int? to;
  final double crop, ax, ay;
  final double? frameRatio;
  @override
  State<JournalVideo> createState() => _JournalVideoState();
}

class _JournalVideoState extends State<JournalVideo> {
  VideoPlayerController? player;
  Future<void> Function()? cleanup;
  bool failed = false, ready = false;
  int length = 0, left = 0, right = 0, position = 0;
  Timer? stop;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final (c, release) = await prepareVideo(
        widget.repository.assetBlocks(widget.owner, widget.asset),
        widget.mime,
      );
      if (!mounted) {
        await c.dispose();
        await release();
        return;
      }
      player = c;
      cleanup = release;
      await c.initialize();
      if (!mounted) return;
      length = c.value.duration.inMilliseconds;
      if (length <= 0) throw const FormatException();
      final bounds = videoBounds(length, widget.from, widget.to);
      left = bounds.$1;
      right = bounds.$2;
      await c.seekTo(Duration(milliseconds: left));
      if (!mounted) return;
      position = left;
      c.addListener(tick);
      setState(() => ready = true);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void tick() {
    final v = player!.value;
    if (!mounted) return;
    final ms = v.position.inMilliseconds;
    if (v.isPlaying && ms >= right) {
      pauseAtEnd();
      return;
    }
    if (position != ms) setState(() => position = ms);
  }

  void pauseAtEnd() {
    stop?.cancel();
    final c = player;
    if (c == null || !mounted) return;
    if (c.value.isPlaying) unawaited(c.pause());
    if (c.value.position.inMilliseconds > right) {
      unawaited(c.seekTo(Duration(milliseconds: right)));
    }
  }

  Future<void> toggle() async {
    final c = player!;
    stop?.cancel();
    if (c.value.isPlaying) {
      await c.pause();
      return;
    }
    if (position >= right - 30 || position < left) {
      await c.seekTo(Duration(milliseconds: left));
    }
    if (!mounted) return;
    await c.play();
    if (!mounted || !c.value.isPlaying) return;
    stop = Timer(
      Duration(
        milliseconds: math.max(1, right - c.value.position.inMilliseconds),
      ),
      pauseAtEnd,
    );
  }

  Future<void> seek(int at) async {
    stop?.cancel();
    final c = player!;
    if (c.value.isPlaying) await c.pause();
    if (mounted) await c.seekTo(Duration(milliseconds: at));
  }

  Future<void> shutdown() async {
    try {
      await player?.dispose();
    } finally {
      await cleanup?.call();
    }
  }

  @override
  void dispose() {
    stop?.cancel();
    player?.removeListener(tick);
    unawaited(shutdown());
    super.dispose();
  }

  String label(int ms) =>
      '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, "0")}.${ms ~/ 100 % 10}';
  @override
  Widget build(BuildContext context) {
    final c = player;
    final anchor = Alignment(widget.ax, widget.ay);
    return Theme(
      data: hdsDarkTheme(context),
      child: Scaffold(
        backgroundColor: homeBackground,
        appBar: AppBar(
          title: Text(widget.trim ? 'Trim video' : 'Video'),
          actions: [
            if (widget.trim && ready)
              TextButton(
                onPressed: () => Navigator.pop(context, (left, right)),
                child: const Text(
                  'Apply',
                  style: TextStyle(color: homeHighlight),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: failed
              ? const Center(
                  child: Text(
                    'Cannot play this format on this device.',
                    style: TextStyle(color: Colors.white),
                  ),
                )
              : c == null || !ready
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: widget.frameRatio ?? c.value.aspectRatio,
                          child: ClipRect(
                            child: Transform.scale(
                              scale: widget.crop,
                              alignment: anchor,
                              child: FittedBox(
                                fit: widget.contain
                                    ? BoxFit.contain
                                    : BoxFit.cover,
                                alignment: anchor,
                                child: SizedBox.fromSize(
                                  size: c.value.size,
                                  child: VideoPlayer(c),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (widget.trim) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Text(
                            '${label(left)}  –  ${label(right)}',
                            style: const TextStyle(color: hdsInk),
                          ),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                left = 0;
                                right = length;
                              });
                              seek(0);
                            },
                            child: const Text('Reset'),
                          ),
                        ],
                      ),
                      RangeSlider(
                        min: 0,
                        max: length.toDouble(),
                        values: RangeValues(left.toDouble(), right.toDouble()),
                        labels: RangeLabels(label(left), label(right)),
                        onChangeStart: (_) {
                          stop?.cancel();
                          c.pause();
                        },
                        onChanged: (v) {
                          final (a, b) = videoBounds(
                            length,
                            v.start.round(),
                            v.end.round(),
                          );
                          setState(() {
                            position = a != left ? a : b;
                            left = a;
                            right = b;
                          });
                        },
                        onChangeEnd: (_) => seek(
                          position == right ? math.max(left, right - 45) : left,
                        ),
                      ),
                    ],
                    Row(
                      children: [
                        ValueListenableBuilder<VideoPlayerValue>(
                          valueListenable: c,
                          builder: (_, v, _) => IconButton(
                            tooltip: v.isPlaying ? 'Pause' : 'Play',
                            color: homeHighlight,
                            onPressed: toggle,
                            icon: Icon(
                              v.isPlaying
                                  ? Icons.pause_circle_filled
                                  : Icons.play_circle_filled,
                              size: 32,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            min: left.toDouble(),
                            max: right.toDouble(),
                            value: position.clamp(left, right).toDouble(),
                            onChangeStart: (_) {
                              stop?.cancel();
                              c.pause();
                            },
                            onChanged: (v) =>
                                setState(() => position = v.round()),
                            onChangeEnd: (v) => seek(v.round()),
                          ),
                        ),
                        Text(
                          label(position.clamp(left, right)),
                          style: const TextStyle(color: hdsInk),
                        ),
                        const SizedBox(width: 18),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
