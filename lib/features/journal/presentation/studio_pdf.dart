part of 'creative_editor.dart';

const _input = MethodChannel('hds/journal/input');

/// The physical PDF page ratio is independent of the screen and raster DPI.
JournalMap importedPdfPage(int number, int width, int height, String asset) {
  if (width <= 0 || height <= 0) throw const FormatException();
  final scale = 480 / math.min(width, height);
  final w = width * scale, h = height * scale;
  return newJournalPage()..addAll({
    'paper': 'Blank',
    'size': 'PDF',
    'landscape': width > height,
    'longSide': math.max(w, h),
    'tint': 0xffffffff,
    'elements': [
      makeBlock('image', 'PDF page $number', 0, 0, w, h)..addAll({
        'asset': asset,
        'radius': 0.0,
        'locked': true,
        'contain': true,
        'pdfPage': number,
      }),
    ],
  });
}

Future<({int width, int height, Uint8List bytes})> _renderPdf(
  int id,
  int index, {
  bool thumbnail = false,
}) async {
  final frame = await _input.invokeMapMethod<String, dynamic>('page', {
    'id': id,
    'index': index,
    'thumbnail': thumbnail,
  });
  if (frame == null ||
      frame['bytes'] is! Uint8List ||
      (frame['bytes'] as Uint8List).isEmpty) {
    throw const FormatException();
  }
  return (
    width: frame['width'] as int,
    height: frame['height'] as int,
    bytes: frame['bytes'] as Uint8List,
  );
}

class _PdfRange extends StatefulWidget {
  const _PdfRange(this.id, this.count);
  final int id, count;
  @override
  State<_PdfRange> createState() => _PdfRangeState();
}

class _PdfRangeState extends State<_PdfRange> {
  int first = 1;
  late int last = widget.count;
  late Future<Uint8List> preview = _thumbnail(1);
  Timer? _debounce;
  Future<Uint8List> _thumbnail(int number) async =>
      (await _renderPdf(widget.id, number - 1, thumbnail: true)).bytes;
  bool get valid => first > 0 && last >= first && last <= widget.count;
  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget field(bool start) => Expanded(
      child: TextFormField(
        initialValue: start ? '1' : '${widget.count}',
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: start ? 'From' : 'To',
          border: const OutlineInputBorder(),
        ),
        style: const TextStyle(color: hdsInk),
        onChanged: (s) {
          final number = int.tryParse(s) ?? 0;
          setState(() {
            if (start) {
              first = number;
            } else {
              last = number;
            }
          });
          if (!start) return;
          _debounce?.cancel();
          if (number >= 1 && number <= widget.count) {
            _debounce = Timer(const Duration(milliseconds: 320), () {
              if (mounted && ModalRoute.isCurrentOf(context) == true) {
                final next = _thumbnail(number);
                setState(() {
                  preview = next;
                });
              }
            });
          }
        },
      ),
    );
    return Theme(
      data: hdsDarkTheme(context),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Import PDF',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: hdsInk,
                        fontSize: 19,
                      ),
                    ),
                  ),
                  Text(
                    '${widget.count} pages',
                    style: const TextStyle(color: hdsMuted),
                  ),
                  IconButton(
                    tooltip: 'Cancel',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: hdsInk),
                  ),
                ],
              ),
              SizedBox(
                height: math.min(
                  205.0,
                  MediaQuery.sizeOf(context).height * .25,
                ),
                child: FutureBuilder<Uint8List>(
                  future: preview,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(
                        child: Text(
                          'Preview unavailable',
                          style: TextStyle(color: hdsMuted),
                        ),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Center(
                        child: CircularProgressIndicator(color: homeHighlight),
                      );
                    }
                    return Image.memory(
                      snapshot.data!,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.picture_as_pdf_outlined,
                        color: hdsMuted,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  field(true),
                  const SizedBox(width: 12),
                  field(false),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: valid
                    ? () => Navigator.pop(context, (first, last))
                    : null,
                child: Text(
                  valid
                      ? (last == first
                            ? 'Import 1 page'
                            : 'Import ${last - first + 1} pages')
                      : 'Choose pages 1–${widget.count}',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension _ImportPdf on _CreativeEditorScreenState {
  Future<void> _insertPdf() async {
    if (_importing || _closing) return;
    _refreshTools(() {
      _importing = true;
      _stopPdf = false;
    });
    final repo = ref.read(creativeRepositoryProvider);
    final owner = _doc.id;
    final after = _doc.pages[_pageIndex]['id'];
    final pages = <JournalMap>[];
    final staged = <String>[];
    int? session;
    bool active() => mounted && !_closing && !_stopPdf && _doc.id == owner;
    Future<void> stage(int number, int w, int h, Uint8List bytes) async {
      if (!active()) return;
      final id = await repo.putAsset(owner, bytes);
      staged.add(id);
      pages.add(importedPdfPage(number, w, h, id));
      if (active()) _refreshTools(() => _pdfDone = pages.length);
    }

    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final pdf = await _input.invokeMapMethod<String, int>('pickPdf');
        if (pdf == null) return;
        final id = session = pdf['id']!;
        final count = pdf['count']!;
        if (!mounted || !active()) return;
        if (count <= 0) throw const FormatException();
        if (count > 1) _refreshTools(() => _choosingPdf = true);
        final range = count == 1
            ? (1, 1)
            : await showModalBottomSheet<(int, int)>(
                context: _toolContext,
                isScrollControlled: true,
                showDragHandle: true,
                backgroundColor: homeGlass,
                builder: (_) => _PdfRange(id, count),
              );
        if (range == null || !active()) return;
        _refreshTools(() {
          _choosingPdf = false;
          _pdfTotal = range.$2 - range.$1 + 1;
          _pdfDone = 0;
        });
        for (int i = range.$1; i <= range.$2 && active(); i++) {
          final frame = await _renderPdf(id, i - 1);
          await stage(i, frame.width, frame.height, frame.bytes);
        }
      } else {
        final file = await openFile(
          acceptedTypeGroups: const [
            XTypeGroup(
              label: 'PDF',
              extensions: ['pdf'],
              mimeTypes: ['application/pdf'],
              uniformTypeIdentifiers: ['com.adobe.pdf'],
            ),
          ],
        );
        if (file == null || !active()) return;
        _refreshTools(() => _pdfDone = 0);
        await for (final page in Printing.raster(
          await file.readAsBytes(),
          dpi: 160,
        )) {
          if (!active()) break;
          await stage(
            pages.length + 1,
            page.width,
            page.height,
            await page.toPng(),
          );
        }
      }
      if (!active()) return;
      if (pages.isEmpty) throw const FormatException();
      final current = _doc.pages.indexWhere((p) => p['id'] == after);
      if (current < 0) {
        _message('The original page was removed. Import cancelled.');
        return;
      }
      final index = current + 1;
      _vm.change((d) => (d['pages'] as List).insertAll(index, pages));
      staged.clear();
      _refreshTools(() {
        _hand.reset();
        _liveInk.clear();
        _page = index;
        _resetView();
        _replaceReader();
        _typing = _selected = null;
        _mode = 'Object';
      });
      _message(
        pages.length == 1
            ? 'Added 1 PDF page'
            : 'Added ${pages.length} PDF pages',
      );
    } catch (e) {
      if (active()) {
        _message(switch (e is PlatformException ? e.code : '') {
          'protected' =>
            'Choose an unlocked PDF that you can open on this device.',
          'memory' => 'This page is too complex to render. Try a smaller PDF.',
          'provider' || 'unavailable' =>
            'The file picker could not open this file. Try a local PDF.',
          'pdf' =>
            'Could not open this PDF. Check that it is valid and unlocked.',
          _ => 'PDF import failed. Check the document and free storage.',
        });
      }
    } finally {
      try {
        if (session != null) {
          await _input.invokeMethod<void>('closePdf', {'id': session});
        }
      } catch (_) {
        // The Android activity also releases the renderer when destroyed.
      }
      try {
        if (staged.isNotEmpty) {
          await repo.discardUnpublishedAssets(owner, staged);
        }
      } catch (_) {
        if (mounted && !_closing) {
          _message('Could not clean up incomplete PDF pages.');
        }
      } finally {
        if (mounted) {
          _refreshTools(() {
            _choosingPdf = false;
            _importing = false;
            _pdfTotal = _pdfDone = null;
          });
        }
      }
    }
  }
}
