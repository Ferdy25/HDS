part of 'creative_editor.dart';

/// Native recording starts only on an explicit language tap. No audio is saved
/// to the notebook or sent to HDS. The provider may require a connection.
class _VoiceSheet extends StatefulWidget {
  const _VoiceSheet();
  @override
  State<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<_VoiceSheet> {
  bool busy = false;
  String? problem;
  final voice = JournalSpeech();

  Future<void> start(String lang) async {
    if (busy) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final text = await voice.listen(lang);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, text?.trim());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        problem = switch (e is PlatformException ? e.code : '') {
          'not-allowed' ||
          'service-not-allowed' => 'Allow microphone access to dictate.',
          'no-speech' => 'No speech detected. Try speaking again.',
          'network' => 'Check your connection and try again.',
          'unavailable' => 'Speech recognition is unavailable on this device.',
          _ => 'Could not recognize speech. Try again.',
        };
      });
    }
  }

  @override
  void dispose() {
    voice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.mic_none_rounded, color: homeHighlight),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    busy ? 'Listening…' : 'Voice to text',
                    style: const TextStyle(
                      color: hdsInk,
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cancel',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, color: hdsInk),
                ),
              ],
            ),
            if (!busy) ...[
              Text(
                problem ?? 'Choose a language to start. Your speech service may process audio online.',
                style: const TextStyle(color: hdsMuted),
              ),
              const SizedBox(height: 12),
              for (final item in [
                ('id-ID', 'Bahasa Indonesia'),
                ('en-US', 'English'),
              ])
                ListTile(
                  onTap: () => start(item.$1),
                  title: Text(item.$2, style: const TextStyle(color: hdsInk)),
                  trailing: const Icon(
                    Icons.mic_none_rounded,
                    color: homeHighlight,
                  ),
                ),
            ] else
              const LinearProgressIndicator(color: homeHighlight),
          ],
        ),
      ),
    );
  }
}

extension _Dictation on _CreativeEditorScreenState {
  Future<void> _dictate() async {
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
    try {
      final text = await showModalBottomSheet<String>(
        context: _toolContext,
        backgroundColor: homeGlass,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => const _VoiceSheet(),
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
      _voiceOpen = false;
    }
  }
}
