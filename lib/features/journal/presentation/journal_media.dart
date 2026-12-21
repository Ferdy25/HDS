import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import 'media_io.dart' if (dart.library.js_interop) 'media_web.dart';
import '../data/creative_repository.dart';

class JournalImage extends ConsumerStatefulWidget {
  const JournalImage(
    this.owner,
    this.asset, {
    super.key,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.pixels = 1080,
  });
  final String owner, asset;
  final BoxFit fit;
  final Alignment alignment;
  final int pixels;
  @override
  ConsumerState<JournalImage> createState() => _JournalImageState();
}

class _JournalImageState extends ConsumerState<JournalImage> {
  late Future<Uint8List> bytes;
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    bytes = ref
        .read(creativeRepositoryProvider)
        .readAsset(widget.owner, widget.asset);
  }

  @override
  void didUpdateWidget(JournalImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset != widget.asset || oldWidget.owner != widget.owner) {
      load();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: bytes,
    builder: (context, s) {
      if (s.hasError) {
        return const Center(child: Icon(Icons.broken_image));
      }
      if (s.connectionState != ConnectionState.done || !s.hasData) {
        return const SizedBox.shrink();
      }
      return Image.memory(
        s.requireData,
        fit: widget.fit,
        alignment: widget.alignment,
        cacheWidth: widget.pixels,
        errorBuilder: (context, error, stack) =>
            const Center(child: Icon(Icons.broken_image)),
      );
    },
  );
}

class JournalVideo extends StatefulWidget {
  const JournalVideo(
    this.repository,
    this.owner,
    this.asset,
    this.mime, {
    super.key,
  });
  final CreativeRepository repository;
  final String owner, asset, mime;
  @override
  State<JournalVideo> createState() => _JournalVideoState();
}

class _JournalVideoState extends State<JournalVideo> {
  VideoPlayerController? player;
  Future<void> Function()? cleanup;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final bytes = await widget.repository.readAsset(
        widget.owner,
        widget.asset,
      );
      if (!mounted) {
        return;
      }
      final (controller, release) = await prepareVideo(bytes, widget.mime);
      if (!mounted) {
        await controller.dispose();
        await release();
        return;
      }
      player = controller;
      cleanup = release;
      await controller.initialize();
      if (mounted) {
        setState(() {});
      }
    } catch (_) {
      if (mounted) {
        setState(() => failed = true);
      }
    }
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
    shutdown();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = player;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('Video')),
      body: Center(
        child: failed
            ? const Text(
                'Cannot play this format on this device.',
                style: TextStyle(color: Colors.white),
              )
            : c == null || !c.value.isInitialized
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: AspectRatio(
                      aspectRatio: c.value.aspectRatio,
                      child: VideoPlayer(c),
                    ),
                  ),
                  VideoProgressIndicator(
                    c,
                    allowScrubbing: true,
                    padding: const EdgeInsets.all(16),
                  ),
                  ValueListenableBuilder<VideoPlayerValue>(
                    valueListenable: c,
                    builder: (context, v, child) => IconButton(
                      color: Colors.white,
                      onPressed: () => v.isPlaying ? c.pause() : c.play(),
                      icon: Icon(v.isPlaying ? Icons.pause : Icons.play_arrow),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
