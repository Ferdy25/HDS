part of 'creative_editor.dart';

class _VoiceDrag {
  _VoiceDrag(this.point, this.down);
  final Offset point;
  final bool down;
  final released = Completer<void>();
  VoiceSession? voice;
  void end() {
    if (!released.isCompleted) released.complete();
  }
}

// A toolbar hold keeps the original pointer until release. Pushing a route
// sooner would cancel the gesture, especially with the keyboard visible.
class _VoiceButton extends StatefulWidget {
  const _VoiceButton(
    this.open, {
    this.background = homeGlass,
    this.foreground = hdsInk,
  });
  final Future<void> Function([_VoiceDrag?]) open;
  final Color background, foreground;
  @override
  State<_VoiceButton> createState() => _VoiceButtonState();
}

class _VoiceButtonState extends State<_VoiceButton> {
  _VoiceDrag? hold;
  void end() {
    hold?.end();
    hold = null;
  }

  @override
  void dispose() {
    end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Voice to text',
    triggerMode: TooltipTriggerMode.manual,
    child: Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.open(),
        onLongPressStart: (e) {
          final point = e.globalPosition;
          hold = _VoiceDrag(
            point,
            point.dy < MediaQuery.paddingOf(context).top + 124,
          );
          unawaited(widget.open(hold));
        },
        onLongPressMoveUpdate: (e) {
          final h = hold;
          if (h != null) {
            h.voice?.move(e.offsetFromOrigin.dy * (h.down ? 1 : -1));
          }
        },
        onLongPressEnd: (_) => end(),
        onLongPressCancel: end,
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: CircleAvatar(
              radius: 20,
              backgroundColor: widget.background,
              child: Icon(
                Icons.mic_none_rounded,
                size: 22,
                color: widget.foreground,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _LockTrack extends StatelessWidget {
  const _LockTrack(this.voice, {this.down = false});
  final VoiceSession voice;
  final bool down;
  @override
  Widget build(BuildContext context) {
    double y(double position) => down ? 68 - position : position;
    return SizedBox(
      width: 60,
      height: 128,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned(
            top: y(0) + 10,
            child: Icon(
              voice.locked ? Icons.lock : Icons.lock_outline_rounded,
              size: 25,
              color: voice.locked ? homeOrange : hdsMuted,
            ),
          ),
          Positioned(
            top: y(32) + 1,
            child: Icon(
              down ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up,
              size: 20,
              color: hdsMuted,
            ),
          ),
          Positioned(
            top: y(68 * (1 - voice.drag)),
            child: CircleAvatar(
              radius: 29,
              backgroundColor: voice.recording ? homeOrange : homeHighlight,
              child: Icon(
                voice.locked ? Icons.lock : Icons.mic_rounded,
                color: homeBackground,
                size: 28,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HoldHint extends StatelessWidget {
  const _HoldHint(this.voice, this.hold);
  final VoiceSession voice;
  final _VoiceDrag hold;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: voice,
        builder: (c, _) => Stack(
          children: [
            Positioned(
              left: (hold.point.dx - 34).clamp(
                0.0,
                math.max(0.0, size.width - 68),
              ),
              top: (hold.point.dy - (hold.down ? 34 : 102)).clamp(
                0.0,
                math.max(0.0, size.height - 136),
              ),
              child: Material(
                color: homeGlass,
                borderRadius: BorderRadius.circular(36),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: _LockTrack(voice, down: hold.down),
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: hold.down ? null : MediaQuery.paddingOf(context).top + 8,
              bottom: hold.down ? 18 : null,
              child: Center(
                child: Material(
                  color: homeGlass,
                  borderRadius: BorderRadius.circular(22),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 11,
                    ),
                    child: Text(
                      voice.error ??
                          (voice.locked
                              ? 'Locked · Release to continue'
                              : voice.ready
                              ? 'Listening · Slide to lock'
                              : 'Starting microphone…'),
                      style: const TextStyle(
                        color: hdsInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VoiceSheet extends StatefulWidget {
  const _VoiceSheet(this.voice, this.fits);
  final VoiceSession voice;
  final bool Function(String) fits;
  @override
  State<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<_VoiceSheet> {
  VoiceSession get voice => widget.voice;
  final editor = TextEditingController();
  Timer? tick;
  int? pointer;
  double origin = 0;
  bool editing = false;

  @override
  void initState() {
    super.initState();
    voice.addListener(updated);
    sync();
  }

  void sync() {
    final show = voice.hasRun && !voice.recording && !voice.finishing;
    if (show && !editing) {
      editor.value = TextEditingValue(
        text: voice.draft,
        selection: TextSelection.collapsed(offset: voice.draft.length),
      );
    }
    editing = show;
    if (!voice.recording || voice.locked) pointer = null;
    if (voice.recording) {
      tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      tick?.cancel();
      tick = null;
    }
  }

  void updated() {
    if (mounted) setState(sync);
  }

  @override
  void dispose() {
    tick?.cancel();
    voice.removeListener(updated);
    editor.dispose();
    super.dispose();
  }

  void begin({bool locked = false}) {
    if (editing) voice.draft = editor.text;
    FocusManager.instance.primaryFocus?.unfocus();
    voice.begin(handsFree: locked);
  }

  void release(PointerEvent event) {
    if (pointer != event.pointer) return;
    pointer = null;
    voice.release();
  }

  Widget holdButton() => Semantics(
    label: 'Hold to talk',
    button: true,
    onTap: () => begin(locked: true),
    child: Listener(
      key: const ValueKey('voice-hold'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (pointer != null || voice.recording || voice.downloading) return;
        pointer = e.pointer;
        origin = e.position.dy;
        begin();
      },
      onPointerMove: (e) {
        if (e.pointer == pointer) voice.move(origin - e.position.dy);
      },
      onPointerUp: release,
      onPointerCancel: release,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (_) {},
        child: const SizedBox(width: 72, height: 64),
      ),
    ),
  );

  Widget controls() {
    if (voice.finishing) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: LinearProgressIndicator(color: homeHighlight),
      );
    }
    if (voice.downloading) return const SizedBox.shrink();
    if (voice.locked || voice.paused) {
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        children: [
          OutlinedButton.icon(
            onPressed: voice.paused
                ? () => begin(locked: true)
                : () => voice.finish(pause: true),
            icon: Icon(
              voice.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            ),
            label: Text(voice.paused ? 'Resume' : 'Pause'),
          ),
          FilledButton.icon(
            onPressed: () => voice.finish(),
            icon: const Icon(Icons.stop_rounded),
            label: const Text('Stop'),
          ),
        ],
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          height: 132,
          width: 76,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              IgnorePointer(child: _LockTrack(voice)),
              holdButton(),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                voice.hasRun && !voice.recording
                    ? 'Hold to add more'
                    : 'Hold to talk',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: hdsInk,
                  fontSize: 16,
                ),
              ),
              const Text('Slide up to lock', style: TextStyle(color: hdsMuted)),
              TextButton.icon(
                onPressed: voice.recording ? null : () => begin(locked: true),
                icon: const Icon(Icons.lock_outline, size: 18),
                label: const Text('Hands-free'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget pack() {
    if (voice.downloading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Downloading · ${voice.progress}%',
            style: const TextStyle(color: hdsInk),
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: voice.progress / 100,
            color: homeHighlight,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(switch (voice.engine) {
          'local' => 'Offline · Automatic language detection. Audio stays on this device.',
          'auto' => 'Automatic ID / EN when supported. Device speech may process audio online.',
          'browser' =>
            'Uses browser speech settings. Audio may be processed online.',
          _ => 'Device speech may use one language and process audio online. For mixed speech, download the offline pack.',
        }, style: const TextStyle(color: hdsMuted, fontSize: 13, height: 1.35)),
        if (!kIsWeb)
          TextButton.icon(
            onPressed: () => voice.setting(voice.local ? 'remove' : 'download'),
            icon: Icon(
              voice.local ? Icons.delete_outline : Icons.download_rounded,
              size: 20,
            ),
            label: Text(
              voice.local
                  ? 'Remove offline pack'
                  : 'Download multilingual pack · 161 MB',
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final elapsed = voice.elapsed.elapsed;
    final duration =
        '${elapsed.inMinutes.toString().padLeft(2, "0")}:${(elapsed.inSeconds % 60).toString().padLeft(2, "0")}';
    final title = voice.finishing
        ? 'Transcribing…'
        : voice.paused
        ? 'Paused'
        : voice.recording
        ? (voice.locked
              ? 'Locked'
              : voice.ready
              ? 'Listening…'
              : 'Starting…')
        : editing
        ? 'Review text'
        : 'Voice to text';
    final value = editor.text.trim();
    final fits = widget.fits(value);
    final preview = voice.transcript;
    return Theme(
      data: hdsDarkTheme(context),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: inset),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      voice.locked ? Icons.lock : Icons.mic_none_rounded,
                      color: homeHighlight,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: hdsInk,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (voice.hasRun)
                      Text(duration, style: const TextStyle(color: hdsMuted)),
                    IconButton(
                      tooltip: 'Cancel dictation',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: hdsInk),
                    ),
                  ],
                ),
                if (voice.error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      voice.error!,
                      style: const TextStyle(color: homeHighlight),
                    ),
                  ),
                if (editing) ...[
                  TextField(
                    controller: editor,
                    key: const ValueKey('voice-review'),
                    minLines: 2,
                    maxLines: size.height - inset < 440 ? 3 : 6,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (s) {
                      voice.draft = s;
                      setState(() {});
                    },
                    style: const TextStyle(
                      color: hdsInk,
                      fontSize: 17,
                      height: 1.45,
                    ),
                    cursorColor: homeHighlight,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: homeBackground,
                      hintText: 'Edit your transcript',
                      hintStyle: const TextStyle(color: hdsMuted),
                      errorText: fits
                          ? null
                          : 'Shorten the text to fit the note.',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (!voice.paused)
                    FilledButton.icon(
                      onPressed: value.isEmpty || !fits || voice.downloading
                          ? null
                          : () => Navigator.pop(context, value),
                      icon: const Icon(Icons.check),
                      label: const Text('Apply'),
                    ),
                ] else if (voice.recording || voice.finishing)
                  Container(
                    padding: const EdgeInsets.all(14),
                    height: 100,
                    decoration: BoxDecoration(
                      color: homeBackground,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: SingleChildScrollView(
                      reverse: true,
                      child: Text(
                        preview.isEmpty
                            ? (voice.local
                                  ? 'Speak naturally. Text appears after each phrase.'
                                  : 'Your words will appear here.')
                            : preview,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.45,
                          color: preview.isEmpty ? hdsMuted : hdsInk,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                controls(),
                if (!voice.recording &&
                    !voice.finishing &&
                    !voice.paused &&
                    (!voice.hasRun || voice.error != null || voice.downloading))
                  pack(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension _Dictation on _CreativeEditorScreenState {
  Future<void> _dictate([_VoiceDrag? hold]) async {
    if (_closing || _voiceOpen) return;
    final quick = _doc.isNote;
    final page = quick ? null : _doc.pages[_pageIndex]['id'];
    final id = _typing;
    final controller = quick
        ? _body
        : id == null
        ? null
        : _inline;
    final before = controller?.value;
    final at = controller == null ? _drop : Offset.zero;
    _voiceOpen = true;
    final voice = VoiceSession();
    try {
      if (hold != null) {
        hold.voice = voice;
        voice.begin();
        final hint = OverlayEntry(builder: (context) => _HoldHint(voice, hold));
        Overlay.of(_toolContext, rootOverlay: true).insert(hint);
        try {
          await hold.released.future;
        } finally {
          hold.voice = null;
          hint.remove();
          hint.dispose();
        }
        if (!mounted || _closing) return;
        voice.release();
      }
      final text = await showModalBottomSheet<String>(
        context: _toolContext,
        backgroundColor: homeGlass,
        showDragHandle: false,
        enableDrag: false,
        isDismissible: false,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (_) => _VoiceSheet(
          voice,
          (text) =>
              (before == null ? text : insertSpeech(before, text).text)
                  .characters
                  .length <=
              10000,
        ),
      );
      if (!mounted || _closing || text == null || text.isEmpty) return;
      if (!quick && (page != _doc.pages[_pageIndex]['id'] || _typing != id)) {
        return;
      }
      if (controller == null) {
        if (text.characters.length > 10000) {
          _message('Text limit is 10,000 characters.');
          return;
        }
        _hand.reset();
        final draft = <String, dynamic>{
          'type': 'text',
          'x': at.dx,
          'y': at.dy,
          ..._textPreset(at),
        };
        final temp = RunController(text, draft);
        _measureText(draft, temp);
        temp.dispose();
        _newElement('text', content: text, at: at, extra: draft);
        return;
      }
      if (!quick &&
          (controller != _inline ||
              _controllerId != id ||
              _element(id) == null ||
              _element(id)?['locked'] == true)) {
        return;
      }
      if (before == null || controller.text != before.text) return;
      final value = insertSpeech(before, text);
      if (value.text.characters.length > 10000) {
        _message('Text limit is 10,000 characters.');
        return;
      }
      if (before.selection.isValid) controller.selection = before.selection;
      controller.value = value;
      if (quick) {
        _saveBody(value.text);
        _bodyFocus.requestFocus();
      } else {
        _saveInline(id!, controller);
      }
    } finally {
      voice.dispose();
      _voiceOpen = false;
    }
  }
}
