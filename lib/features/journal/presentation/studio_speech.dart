part of 'creative_editor.dart';

class _VoiceDrag {
  _VoiceDrag(this.down);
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
            point.dy < MediaQuery.paddingOf(context).top + 124,
          );
          unawaited(widget.open(hold));
        },
        onLongPressMoveUpdate: (e) {
          final h = hold;
          if (h != null) {
            h.voice?.move(e.offsetFromOrigin.dy * (h.down ? 1 : -1), -e.offsetFromOrigin.dx);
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

class _VoiceTime extends StatefulWidget {
  const _VoiceTime(this.voice);
  final VoiceSession voice;
  @override
  State<_VoiceTime> createState() => _VoiceTimeState();
}

class _VoiceTimeState extends State<_VoiceTime> {
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final time = widget.voice.elapsed.elapsed;
    return Text(
      '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}',
      style: const TextStyle(color: hdsMuted, fontSize: 13),
    );
  }
}

class _VoiceLane extends StatelessWidget {
  const _VoiceLane(this.voice, {this.down = false, this.button, this.handsFree});
  final VoiceSession voice;
  final bool down;
  final Widget? button;
  final VoidCallback? handsFree;

  @override
  Widget build(BuildContext context) {
    final text = voice.transcript;
    final active = voice.recording || voice.finishing;
    final hint = voice.finishing
        ? 'Finishing…'
        : voice.locked
        ? (button == null && handsFree == null ? 'Hands-free' : 'Locked')
        : down ? 'Slide down to lock' : 'Slide up to lock';
    return Row(
      crossAxisAlignment: down ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: homeBackground,
              borderRadius: BorderRadius.circular(24),
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (active) ...[
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 68),
                    child: SingleChildScrollView(
                      primary: false,
                      reverse: true,
                      child: Text(
                        text.isNotEmpty ? text : voice.ready ? 'Listening…' : '…',
                        key: const ValueKey('live-words'),
                        style: const TextStyle(color: hdsInk, fontSize: 16, height: 1.32),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    children: [
                      _VoiceTime(voice),
                      Text(
                        voice.locked || voice.finishing ? hint : '‹  Slide to cancel',
                        style: const TextStyle(color: homeHighlight, fontSize: 13),
                      ),
                    ],
                  ),
                ] else ...[
                  Text(
                    voice.hasRun ? 'Hold to add more' : 'Hold to talk',
                    style: const TextStyle(color: hdsInk, fontWeight: FontWeight.bold),
                  ),
                  Text(hint, style: const TextStyle(color: hdsMuted)),
                  if (handsFree != null)
                    TextButton.icon(
                      onPressed: handsFree,
                      icon: const Icon(Icons.lock_outline, size: 18),
                      label: const Text('Hands-free'),
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 4),
        SizedBox(
          width: 72,
          height: voice.locked || voice.finishing ? 66 : 128,
          child: Stack(
            alignment: down ? Alignment.topCenter : Alignment.bottomCenter,
            children: [
              if (voice.locked || voice.finishing)
                const CircleAvatar(
                  backgroundColor: homeOrange, radius: 29,
                  child: Icon(Icons.mic_rounded, color: homeBackground, size: 28),
                )
              else
                IgnorePointer(child: _LockTrack(voice, down: down)),
              ?button,
            ],
          ),
        ),
      ],
    );
  }
}

class _HoldHint extends StatelessWidget {
  const _HoldHint(this.voice, this.hold);
  final VoiceSession voice;
  final _VoiceDrag hold;
  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: voice,
        builder: (c, _) => Stack(
          children: [
            if (!voice.discarded)
              Positioned(
                left: 8,
                right: 8,
                bottom: math.max(media.padding.bottom, media.viewInsets.bottom) + 8,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: Material(
                      color: homeGlass,
                      borderRadius: BorderRadius.circular(28),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: voice.error != null
                            ? Text(voice.error!, style: const TextStyle(color: hdsInk))
                            : _VoiceLane(voice, down: hold.down),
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
  final controlsKey = GlobalKey();
  int? pointer;
  Offset origin = Offset.zero;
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
  }

  void updated() {
    if (mounted) setState(sync);
  }

  @override
  void dispose() {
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
        origin = e.position;
        begin();
      },
      onPointerMove: (e) {
        if (e.pointer == pointer) {
          voice.move(origin.dy - e.position.dy, origin.dx - e.position.dx);
        }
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
    if (voice.downloading) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!voice.paused || voice.finishing)
          _VoiceLane(
            voice,
            button: voice.locked || voice.finishing ? null : holdButton(),
            handsFree: voice.recording || voice.finishing ? null : () => begin(locked: true),
          ),
        if (voice.finishing)
          const LinearProgressIndicator(color: homeHighlight)
        else if (voice.locked || voice.paused)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: voice.paused
                    ? () => begin(locked: true)
                    : () => voice.finish(pause: true),
                icon: Icon(voice.paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
                label: Text(voice.paused ? 'Resume' : 'Pause'),
              ),
              FilledButton.icon(
                onPressed: () => voice.finish(),
                icon: const Icon(Icons.stop_rounded),
                label: const Text('Stop'),
              ),
            ],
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
            'Indonesian · Browser speech. Audio may be processed online.',
          _ => 'Indonesian · Device speech may process audio online. For mixed speech, download the offline pack.',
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
                    if (voice.hasRun && !voice.recording && !voice.finishing)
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
                ],
                const SizedBox(height: 8),
                KeyedSubtree(key: controlsKey, child: controls()),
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
        if (voice.discarded) return;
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
