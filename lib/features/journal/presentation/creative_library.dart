import '../../home/presentation/widgets/hds_dark_theme.dart';
import 'notebook_setup.dart';
import 'note_canvas.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/hds_database.dart';
import '../data/creative_repository.dart';
import '../domain/creative_document.dart';
import 'creative_editor.dart';

String _date(DateTime date) =>
    '${date.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][date.month - 1]} ${date.year}';

// Each route has a single document type. No cross-navigation tabs.
class CreativeJournalHub extends StatelessWidget {
  const CreativeJournalHub({super.key, this.initialNotes = false, this.date});
  final bool initialNotes;
  final DateTime? date;

  @override
  Widget build(BuildContext context) => Theme(
    data: hdsDarkTheme(context),
    child: Scaffold(
      backgroundColor: homeBackground,
      appBar: AppBar(
        backgroundColor: homeBackground,
        foregroundColor: hdsInk,
        surfaceTintColor: homeBackground,
        title: Text(initialNotes ? 'Quick Notes' : 'Daily Journal'),
      ),
      body: SafeArea(
        child: CreativeShelf(notes: initialNotes, date: date),
      ),
    ),
  );
}

Future<void> openNewNotebook(
  BuildContext context, {
  DateTime? date,
  String folder = '',
}) async {
  final kind = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: const Color(0xff1d1e20),
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Create New',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                for (final v in [
                  ('Notebook', Icons.menu_book_outlined),
                  ('Whiteboard', Icons.grid_4x4),
                ])
                  Expanded(
                    child: Card(
                      color: const Color(0xff2a2b2d),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => Navigator.pop(c, v.$1),
                        child: Padding(
                          padding: const EdgeInsets.all(21),
                          child: Column(
                            children: [
                              Icon(v.$2, size: 32, color: Colors.white),
                              const SizedBox(height: 12),
                              Text(
                                v.$1,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || kind == null) return;
  final setup = await Navigator.push<BookSetup>(
    context,
    MaterialPageRoute(
      builder: (c) => Theme(
        data: hdsDarkTheme(c),
        child: NotebookSetup(board: kind == 'Whiteboard'),
      ),
    ),
  );
  if (context.mounted && setup != null) {
    await _createAndOpen(
      context,
      note: false,
      title: setup.title,
      date: date,
      setup: setup,
      folder: folder,
    );
  }
}

Future<void> openNewQuickNote(BuildContext context) async {
  await _createAndOpen(context, note: true, title: '');
}

Future<void> _createAndOpen(
  BuildContext context, {
  required bool note,
  required String title,
  DateTime? date,
  BookSetup? setup,
  bool code = false,
  String folder = "",
}) async {
  final repository = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(creativeRepositoryProvider);
  var document = CreativeDocument.create(
    note: note,
    title: title,
    color: note ? (code ? 0xff20242d : 0xFFFFE070) : setup!.color,
    date: date,
  );
  try {
    if (setup != null) {
      final asset = setup.image == null
          ? null
          : await repository.putAsset(document.id, setup.image!);
      document = document.withData({
        ...document.data,
        'pages': [
          if (setup.layout != 'Infinite') setup.cover(asset),
          setup.page(),
        ],
        'board': setup.layout == 'Infinite',
        'layout': setup.layout == 'Book' ? 'Book' : 'Vertical',
        'folder': folder,
      });
    } else if (code) {
      document = document.withData({...document.data, 'code': true});
    }
    await repository.save(document);
    if (context.mounted) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => CreativeEditorScreen(
            document: document,
            initialPage: note || setup?.layout == 'Infinite' ? 0 : 1,
          ),
        ),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to create entry. Please check storage and retry.',
          ),
        ),
      );
    }
  }
}

bool _visibleOnHome(CreativeDocument doc) =>
    doc.isNote && doc.data['showOnHome'] != false;

String _notePreview(CreativeDocument doc) {
  final tasks = (doc.data['tasks'] as List? ?? const []).cast<JournalMap>();
  return [
    if (doc.body.trim().isNotEmpty) doc.body,
    for (final task in tasks)
      '${task['done'] == true ? '☑' : '☐'} ${task['text']}',
  ].join('\n');
}

Future<void> _setHomeVisibility(
  BuildContext context,
  CreativeRepository repo,
  CreativeDocument doc,
  bool visible,
) async {
  if (!doc.isNote) {
    return;
  }
  try {
    await repo.save(
      doc.withData(copyJournalMap(doc.data)..['showOnHome'] = visible),
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to update note visibility.')),
      );
    }
  }
}

class HomeQuickNotesBoard extends ConsumerStatefulWidget {
  const HomeQuickNotesBoard({super.key, this.grid = false});
  final bool grid;

  @override
  ConsumerState<HomeQuickNotesBoard> createState() =>
      _HomeQuickNotesBoardState();
}

class _HomeQuickNotesBoardState extends ConsumerState<HomeQuickNotesBoard> {
  bool _expanded = true;
  bool _creating = false;

  Future<void> _newNote() async {
    if (_creating) {
      return;
    }
    setState(() => _creating = true);
    try {
      await openNewQuickNote(context);
    } finally {
      if (mounted) {
        setState(() => _creating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(creativeLibraryProvider);
    final noteSize =
        (widget.grid ? 118.0 : 104.0) *
        (MediaQuery.textScalerOf(context).scale(12) / 12)
            .clamp(1.0, 2.5)
            .toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  const Icon(
                    Icons.sticky_note_2_outlined,
                    color: Color(0xFFFFAE55),
                    size: 17,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Quick Notes',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: widget.grid ? 19 : 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => const CreativeJournalHub(initialNotes: true),
                ),
              ),
              child: const Text(
                'All notes',
                style: TextStyle(color: Color(0xFFFFAE55), fontSize: 12),
              ),
            ),
            IconButton(
              tooltip: _expanded ? 'Collapse notes' : 'Show notes',
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(
                _expanded ? Icons.expand_less : Icons.expand_more,
                color: Colors.white,
              ),
            ),
            IconButton.filled(
              tooltip: 'New quick note',
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFFF8700),
                foregroundColor: const Color(0xFF222222),
              ),
              onPressed: _creating ? null : _newNote,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        if (_expanded)
          library.when(
            loading: () => const LinearProgressIndicator(),
            error: (error, stack) => TextButton(
              onPressed: () => ref.invalidate(creativeLibraryProvider),
              child: const Text(
                'Unable to load notes. Retry',
                style: TextStyle(color: Color(0xFFFFAE55)),
              ),
            ),
            data: (all) {
              final notes = all.where(_visibleOnHome).toList();
              if (notes.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: OutlinedButton.icon(
                    onPressed: _creating ? null : _newNote,
                    icon: const Icon(Icons.sticky_note_2_outlined),
                    label: const Text('Write a quick note'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFFAE55),
                    ),
                  ),
                );
              }
              Widget tile(BuildContext context, int index) {
                final note = notes[index];
                final color = Color(note.color);
                final ink = readableNoteInk(
                  note.color,
                  note.data['fontColor'] as int?,
                );
                final family = journalFont(note.data['font']);
                final size = ((note.data['textSize'] as num? ?? 17) * .65)
                    .clamp(9.0, 22.0)
                    .toDouble();
                final previewStyle = TextStyle(
                  color: ink,
                  fontFamily: family,
                  height: 1.25,
                  fontSize: size,
                );
                final preview = _notePreview(note);
                Future<void> hideNote() async {
                  final hide = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: const Text('Hide from Home?'),
                      content: const Text(
                        'Your note remains available in All notes.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child: const Text('Hide'),
                        ),
                      ],
                    ),
                  );
                  if (hide == true && context.mounted) {
                    await _setHomeVisibility(
                      context,
                      ref.read(creativeRepositoryProvider),
                      note,
                      false,
                    );
                  }
                }

                return Padding(
                  padding: const EdgeInsets.fromLTRB(1, 2, 1, 6),
                  child: SizedBox(
                    width: noteSize,
                    height: noteSize,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Material(
                        color: color,
                        borderRadius: BorderRadius.circular(4),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  CreativeEditorScreen(document: note),
                            ),
                          ),
                          onLongPress: hideNote,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: CustomPaint(
                                    painter: NotePaper(
                                      note.data['paperArt'] as int? ?? 0,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: 13,
                                child: ColoredBox(
                                  color: Color.alphaBlend(
                                    const Color(0x22FFFFFF),
                                    color,
                                  ),
                                ),
                              ),
                              if (note.pinned)
                                const Positioned(
                                  right: 6,
                                  top: 0,
                                  child: Icon(
                                    Icons.push_pin,
                                    color: Color(0xFFAD4C00),
                                    size: 19,
                                  ),
                                ),
                              Positioned.fill(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    7,
                                    16,
                                    7,
                                    4,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (note.title.trim().isNotEmpty)
                                        Text(
                                          note.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: ink,
                                            fontSize: 12,
                                            fontFamily: family,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      Expanded(
                                        child: Text.rich(
                                          preview.isEmpty
                                              ? TextSpan(
                                                  text: 'Write something…',
                                                  style: previewStyle,
                                                )
                                              : notePreviewSpan(
                                                  preview,
                                                  note.data,
                                                  previewStyle,
                                                  dark:
                                                      color.computeLuminance() <
                                                      .28,
                                                ),
                                          maxLines: 5,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign:
                                              switch (note.data['alignment']) {
                                                'center' => TextAlign.center,
                                                'right' => TextAlign.right,
                                                _ => TextAlign.left,
                                              },
                                        ),
                                      ),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              _date(note.updatedAt),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: ink,
                                                fontSize: 9,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 15),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                width: 48,
                                height: 48,
                                child: Tooltip(
                                  message: 'Hide from Home',
                                  child: Semantics(
                                    button: true,
                                    label: 'Hide from Home',
                                    child: InkWell(
                                      onTap: hideNote,
                                      child: Align(
                                        alignment: Alignment.bottomRight,
                                        child: Padding(
                                          padding: const EdgeInsets.all(5),
                                          child: Icon(
                                            Icons.visibility_outlined,
                                            size: 13,
                                            color: ink,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }

              if (widget.grid) {
                return LayoutBuilder(
                  builder: (context, box) {
                    final count = ((box.maxWidth + 8) / (noteSize + 10))
                        .floor()
                        .clamp(1, 4);
                    final side = (box.maxWidth - 8 * (count - 1)) / count;
                    return SizedBox(
                      height:
                          (side + 8) *
                          ((notes.length / count).ceil().clamp(1, 2)),
                      child: GridView.builder(
                        primary: false,
                        padding: EdgeInsets.zero,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: count,
                          crossAxisSpacing: 8,
                          mainAxisExtent: side + 8,
                        ),
                        itemCount: notes.length,
                        itemBuilder: tile,
                      ),
                    );
                  },
                );
              }
              return SizedBox(
                height: noteSize + 8,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: notes.length,
                  separatorBuilder: (_, index) => const SizedBox(width: 8),
                  itemBuilder: tile,
                ),
              );
            },
          ),
      ],
    );
  }
}

class JournalHistoryPanel extends StatelessWidget {
  const JournalHistoryPanel({
    super.key,
    required this.days,
    required this.grid,
    required this.legacy,
  });
  final int days;
  final bool grid;
  final List<Journal> legacy;

  @override
  Widget build(BuildContext context) => CreativeShelf(
    notes: false,
    days: days,
    initialGrid: grid,
    legacy: legacy,
  );
}

class CreativeShelf extends ConsumerStatefulWidget {
  const CreativeShelf({
    super.key,
    required this.notes,
    this.days,
    this.date,
    this.initialGrid = true,
    this.legacy = const [],
  });
  final bool notes;
  final int? days;
  final DateTime? date;
  final bool initialGrid;
  final List<Journal> legacy;

  @override
  ConsumerState<CreativeShelf> createState() => _CreativeShelfState();
}

class _CreativeShelfState extends ConsumerState<CreativeShelf> {
  String _query = '';
  late bool _grid = widget.initialGrid;
  bool _busy = false;

  @override
  void didUpdateWidget(covariant CreativeShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialGrid != widget.initialGrid) {
      _grid = widget.initialGrid;
    }
  }

  bool _inRange(DateTime date) {
    final days = widget.days;
    if (days == null) {
      return true;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    return !day.isBefore(
          DateTime(today.year, today.month, today.day - days + 1),
        ) &&
        !day.isAfter(today);
  }

  String _folder = '';
  final _localFolders = <String>{};
  List<String> _folders(List<CreativeDocument> all) => {
    ..._localFolders,
    for (final d in all)
      if (!d.isNote && (d.data['folder'] ?? '') != '')
        d.data['folder'] as String,
  }.toList();
  Future<void> _folderMenu(BuildContext anchor, String folder) async {
    if (_busy || folder.isEmpty) return;
    final box = anchor.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
    final choice = await showMenu<bool>(
      context: context,
      color: const Color(0xff303135),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      position: RelativeRect.fromRect(origin & box.size, Offset.zero & overlay.size),
      items: const [
        PopupMenuItem(value: true, child: Text('Delete folder', style: TextStyle(color: Color(0xffff819b)))),
      ],
    );
    if (!mounted || choice != true || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xff252629),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('Delete folder "$folder"?'),
        content: const Text('The folder will be removed. Your notebooks will remain available in All.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xffe84b58), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(creativeRepositoryProvider).removeFolder(folder);
      if (mounted) {
        setState(() {
          _localFolders.remove(folder);
          if (_folder == folder) _folder = '';
        });
      }
    } catch (_) {
      if (mounted) _error();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseFolder(
    CreativeDocument doc,
    List<CreativeDocument> all,
  ) async {
    final value = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final f in ['', ..._folders(all)])
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(f.isEmpty ? 'No folder' : f),
                onTap: () => Navigator.pop(ctx, f),
              ),
          ],
        ),
      ),
    );
    if (!mounted || value == null) {
      return;
    }
    try {
      await ref
          .read(creativeRepositoryProvider)
          .save(doc.withData({...doc.data, 'folder': value}));
    } catch (_) {
      if (mounted) {
        _error();
      }
    }
  }

  Widget _bookCard(CreativeDocument doc, List<CreativeDocument> all) {
    final cover = doc.pages.where((p) => p['cover'] == true).firstOrNull;
    final date = doc.updatedAt;
    return SizedBox(
      height: _grid ? null : 228,
      child: InkWell(
        onTap: () => _open(doc),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Color(doc.color),
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(12),
                  ),
                  border: const Border(
                    right: BorderSide(color: Colors.white, width: 3),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black,
                      blurRadius: 7,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (doc.data['board'] == true && doc.pages.isNotEmpty)
                      PagePreview(doc, doc.pages.first, fit: BoxFit.cover)
                    else if (cover != null)
                      PagePreview(doc, cover, fit: BoxFit.cover)
                    else
                      Center(
                        child: Icon(
                          Icons.menu_book,
                          size: 40,
                          color: readableNoteInk(doc.color, null),
                        ),
                      ),
                    Align(
                      alignment: Alignment.topLeft,
                      child: IconButton(
                        tooltip: 'Favorite',
                        onPressed: () => _action('Pin', doc, all),
                        icon: Icon(
                          doc.pinned ? Icons.favorite : Icons.favorite_border,
                          color: doc.pinned
                              ? const Color(0xffff6b62)
                              : Colors.white,
                          shadows: const [
                            Shadow(color: Colors.black, blurRadius: 6),
                          ],
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: PopupMenuButton<String>(
                        icon: const CircleAvatar(
                          radius: 15,
                          backgroundColor: Color(0xff202124),
                          child: Icon(Icons.expand_more, color: Colors.white),
                        ),
                        onSelected: (v) {
                          if (v == 'Folder') {
                            _chooseFolder(doc, all);
                          } else if (v == 'Edit cover') {
                            _open(doc, cover: true);
                          } else {
                            _action(v, doc, all);
                          }
                        },
                        itemBuilder: (_) => [
                          for (final action in [
                            if (doc.data['board'] != true) 'Edit cover',
                            'Cover color',
                            'Folder',
                            'Delete',
                          ])
                            PopupMenuItem(value: action, child: Text(action)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              doc.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              '${date.day}/${date.month}/${date.year}',
              maxLines: 1,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _open(CreativeDocument document, {bool cover = false}) async {
    final found = _query.isEmpty
        ? -1
        : document.pages.indexWhere(
            (p) => pageText(p).toLowerCase().contains(_query),
          );
    var initial = found >= 0
        ? found
        : document.pages.length > 1 && document.pages.first['cover'] == true
        ? 1
        : 0;
    if (cover) {
      initial = document.pages.indexWhere((p) => p['cover'] == true);
      if (initial < 0) {
        final setup = BookSetup()..title = document.title;
        document = document.withData({
          ...document.data,
          'pages': [setup.cover(null), ...document.pages],
        });
        await ref.read(creativeRepositoryProvider).save(document);
        if (!mounted) {
          return;
        }
        initial = 0;
      }
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            CreativeEditorScreen(document: document, initialPage: initial),
      ),
    );
  }

  void _error() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to save journal. Please check storage and retry.',
          ),
        ),
      );
    }
  }

  Future<void> _create() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      if (widget.notes) {
        await openNewQuickNote(context);
      } else {
        await openNewNotebook(context, date: widget.date, folder: _folder);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _delete(CreativeDocument doc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${doc.isNote ? 'note' : 'notebook'}?'),
        content: Text(
          '${doc.title}\nThis removes the document and its revisions.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) {
      return;
    }
    try {
      await ref.read(creativeRepositoryProvider).delete(doc.id);
    } catch (_) {
      _error();
    }
  }

  Future<void> _copyToBook(
    CreativeDocument note,
    List<CreativeDocument> all,
  ) async {
    final books = all.where((d) => !d.isNote).toList();
    final book = await showModalBottomSheet<CreativeDocument>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Copy note into notebook')),
            if (books.isEmpty)
              const ListTile(title: Text('Create a notebook first.')),
            for (final item in books)
              ListTile(
                leading: const Icon(Icons.menu_book),
                title: Text(item.title),
                onTap: () => Navigator.pop(context, item),
              ),
          ],
        ),
      ),
    );
    if (!mounted || book == null) {
      return;
    }
    final data = copyJournalMap(book.data);
    final pages = (data['pages'] as List).cast<JournalMap>();
    final page = newJournalPage();
    final tasks = (note.data['tasks'] as List? ?? const []).cast<JournalMap>();
    final body = [
      note.title,
      note.body,
      for (final task in tasks)
        '${task['done'] == true ? '☑' : '☐'} ${task['text']}',
    ].where((s) => s.isNotEmpty).join('\n');
    (page['elements'] as List).add({
      'id': journalId(),
      'type': note.data['code'] == true ? 'code' : 'sticky',
      'text': body,
      'x': 35.0,
      'y': 40.0,
      'w': 410.0,
      'h': 550.0,
      'rotation': 0.0,
      'fontSize': 22.0,
      'font': 'Sans',
      'ink': 0xFF222222,
      'fill': note.color,
      'bold': false,
      'italic': false,
      'underline': false,
      'align': 'Left',
      'locked': false,
    });
    pages.add(page);
    final revisions = (data['revisions'] as List).cast<JournalMap>();
    revisions.add({
      'at': DateTime.now().toIso8601String(),
      'snapshot': book.snapshot(),
    });
    if (revisions.length > 20) {
      revisions.removeAt(0);
    }
    try {
      await ref.read(creativeRepositoryProvider).save(book.withData(data));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Copied to ${book.title}')));
      }
    } catch (_) {
      _error();
    }
  }

  Future<void> _action(
    String action,
    CreativeDocument doc,
    List<CreativeDocument> all,
  ) async {
    if (action == 'Cover color' && !doc.isNote) {
      final chosen = await quickJournalColor(
        context,
        doc.color,
        title: 'Cover color',
      );
      if (!mounted || chosen == null) {
        return;
      }
      try {
        await ref
            .read(creativeRepositoryProvider)
            .save(doc.withData(copyJournalMap(doc.data)..['color'] = chosen));
      } catch (_) {
        if (mounted) {
          _error();
        }
      }
      return;
    }
    if (action == 'Delete') {
      await _delete(doc);
      return;
    }
    if (action == 'Copy to notebook') {
      await _copyToBook(doc, all);
      return;
    }
    if (action == 'Home visibility') {
      await _setHomeVisibility(
        context,
        ref.read(creativeRepositoryProvider),
        doc,
        !_visibleOnHome(doc),
      );
      return;
    }
    if (action == 'Pin') {
      try {
        await ref
            .read(creativeRepositoryProvider)
            .save(
              doc.withData(copyJournalMap(doc.data)..['pinned'] = !doc.pinned),
            );
      } catch (_) {
        _error();
      }
    }
  }

  Widget _card(CreativeDocument doc, List<CreativeDocument> all) {
    if (!doc.isNote) {
      return _bookCard(doc, all);
    }
    final color = Color(doc.color);
    final ink = readableNoteInk(doc.color, null);
    return Material(
      color: color,
      elevation: 8,
      shadowColor: Colors.black,
      surfaceTintColor: color,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(doc),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    doc.isNote
                        ? Icons.sticky_note_2_outlined
                        : Icons.menu_book_outlined,
                    color: ink,
                  ),
                  if (doc.pinned) Icon(Icons.push_pin, size: 15, color: ink),
                  const Spacer(),
                  PopupMenuButton<String>(
                    icon: Icon(Icons.more_vert, color: ink),
                    onSelected: (value) => _action(value, doc, all),
                    itemBuilder: (_) => [
                      if (!doc.isNote)
                        const PopupMenuItem(
                          value: 'Cover color',
                          child: Text('Cover color'),
                        ),
                      PopupMenuItem(
                        value: 'Pin',
                        child: Text(doc.pinned ? 'Unpin' : 'Pin'),
                      ),
                      if (doc.isNote)
                        PopupMenuItem(
                          value: 'Home visibility',
                          child: Text(
                            _visibleOnHome(doc)
                                ? 'Hide from Home'
                                : 'Show on Home',
                          ),
                        ),
                      if (doc.isNote)
                        const PopupMenuItem(
                          value: 'Copy to notebook',
                          child: Text('Copy to notebook'),
                        ),
                      const PopupMenuItem(
                        value: 'Delete',
                        child: Text('Delete'),
                      ),
                    ],
                  ),
                ],
              ),
              if (!doc.isNote || doc.title.trim().isNotEmpty) ...[
                Text(
                  doc.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: doc.isNote ? FontWeight.w500 : FontWeight.w800,
                    fontFamily: doc.isNote
                        ? journalFont(doc.data['font'])
                        : null,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              if (doc.isNote)
                Expanded(
                  child: Text.rich(
                    _notePreview(doc).isEmpty
                        ? TextSpan(
                            text: 'Write a quick note…',
                            style: TextStyle(color: ink),
                          )
                        : notePreviewSpan(
                            _notePreview(doc),
                            doc.data,
                            TextStyle(
                              color: ink,
                              fontSize:
                                  ((doc.data['textSize'] as num? ?? 17) * .72)
                                      .toDouble(),
                              fontFamily: journalFont(doc.data['font']),
                              height: 1.25,
                            ),
                            factor: .72,
                            dark: Color(doc.color).computeLuminance() < .28,
                          ),
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              else ...[
                const Spacer(),
                Text(
                  '${doc.pages.length} ${doc.pages.length == 1 ? 'page' : 'pages'}',
                  style: TextStyle(color: ink, fontSize: 13),
                ),
              ],
              Text(
                _date(doc.updatedAt),
                style: TextStyle(color: ink, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(creativeLibraryProvider);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _query = v.toLowerCase()),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    hintText: widget.notes
                        ? 'Search notes'
                        : 'Search notebooks',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: _grid ? 'List view' : 'Grid view',
                onPressed: () => setState(() => _grid = !_grid),
                icon: Icon(_grid ? Icons.view_list : Icons.grid_view),
              ),
              IconButton.filled(
                tooltip: widget.notes ? 'New quick note' : 'New notebook',
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFFF9F1C),
                  foregroundColor: const Color(0xFF222222),
                ),
                onPressed: _busy ? null : _create,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        if (!widget.notes)
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final f in [
                        '',
                        ..._folders(library.asData?.value ?? []),
                      ])
                        Builder(builder: (anchor) => TextButton(
                          onPressed: () => setState(() => _folder = f),
                          onLongPress: f.isEmpty || _busy ? null : () => _folderMenu(anchor, f),
                          child: Text(
                            f.isEmpty ? 'All' : f,
                            style: TextStyle(
                              color: _folder == f
                                  ? const Color(0xffffb155)
                                  : Colors.white,
                              decoration: _folder == f
                                  ? TextDecoration.underline
                                  : null,
                            ),
                          ),
                        )),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'New folder',
                icon: const Icon(Icons.create_new_folder_outlined),
                onPressed: () async {
                  final name = await journalTextDialog(
                    context,
                    'New folder',
                    '',
                  );
                  if (mounted && name != null && name.trim().isNotEmpty) {
                    setState(() {
                      _folder = name.trim();
                      _localFolders.add(_folder);
                    });
                  }
                },
              ),
            ],
          ),
        Expanded(
          child: library.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, stack) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_outline, size: 36),
                    const Text(
                      'Unable to unlock journal. Existing entries have not been changed.',
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: () => ref.invalidate(creativeLibraryProvider),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
            data: (all) {
              final documents = all
                  .where(
                    (doc) =>
                        doc.isNote == widget.notes &&
                        (_query.isNotEmpty || _inRange(doc.updatedAt)) &&
                        (_folder.isEmpty || doc.data['folder'] == _folder) &&
                        (_query.isEmpty ||
                            documentText(doc).toLowerCase().contains(_query)),
                  )
                  .toList();
              final legacy = widget.notes
                  ? <Journal>[]
                  : widget.legacy
                        .where(
                          (row) =>
                              !isCreativeId(row.id) &&
                              _folder.isEmpty &&
                              (_query.isEmpty
                                  ? _inRange(row.journalDate)
                                  : row.content.toLowerCase().contains(_query)),
                        )
                        .toList();
              if (documents.isEmpty && legacy.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.notes
                            ? Icons.sticky_note_2_outlined
                            : Icons.menu_book_outlined,
                        size: 54,
                        color: const Color(0xFFFFAE55),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _query.isEmpty
                            ? 'Make it yours.'
                            : 'No matching entries.',
                      ),
                      if (_query.isEmpty)
                        TextButton(
                          onPressed: _busy ? null : _create,
                          child: Text(
                            widget.notes
                                ? 'Create a quick note'
                                : 'Create a notebook',
                          ),
                        ),
                    ],
                  ),
                );
              }
              return LayoutBuilder(
                builder: (context, box) => CustomScrollView(
                  slivers: [
                    if (_grid)
                      SliverPadding(
                        padding: const EdgeInsets.all(12),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount:
                                    (box.maxWidth / (widget.notes ? 220 : 164))
                                        .ceil()
                                        .clamp(widget.notes ? 2 : 3, 100),
                                childAspectRatio: widget.notes ? .80 : .56,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                          itemCount: documents.length,
                          itemBuilder: (context, index) =>
                              _card(documents[index], all),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.all(12),
                        sliver: SliverList.builder(
                          itemCount: documents.length,
                          itemBuilder: (context, index) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: SizedBox(
                              height: 180,
                              child: _card(documents[index], all),
                            ),
                          ),
                        ),
                      ),
                    if (legacy.isNotEmpty)
                      SliverList.list(
                        children: [
                          const ListTile(
                            title: Text('Previous journal records'),
                            subtitle: Text(
                              'Preserved; not migrated automatically.',
                            ),
                          ),
                          for (final row in legacy)
                            ListTile(
                              leading: const Icon(Icons.lock_outline),
                              title: Text(_date(row.journalDate)),
                              subtitle: const Text(
                                'Legacy journal — reader not available',
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
