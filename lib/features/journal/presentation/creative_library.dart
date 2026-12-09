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
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      title: Text(initialNotes ? 'Quick Notes' : 'Daily Journal'),
    ),
    body: SafeArea(
      child: CreativeShelf(notes: initialNotes, date: date),
    ),
  );
}

Future<void> openNewNotebook(BuildContext context, {DateTime? date}) async {
  var title = '';
  final name = await showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setLocal) => AlertDialog(
        title: const Text('New notebook'),
        content: TextField(
          autofocus: true,
          maxLength: 100,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Notebook title'),
          onChanged: (value) => setLocal(() => title = value),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) {
              Navigator.pop(dialogContext, value.trim());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: title.trim().isEmpty
                ? null
                : () => Navigator.pop(dialogContext, title.trim()),
            child: const Text('Next'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || name == null) {
    return;
  }
  await _createAndOpen(context, note: false, title: name, date: date);
}

Future<void> openNewQuickNote(BuildContext context) async {
  await _createAndOpen(context, note: true, title: '');
}

Future<void> _createAndOpen(
  BuildContext context, {
  required bool note,
  required String title,
  DateTime? date,
}) async {
  final repository = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(creativeRepositoryProvider);
  final document = CreativeDocument.create(
    note: note,
    title: title,
    color: note ? 0xFFFFE070 : 0xFF8B5CF6,
    date: date,
  );
  try {
    await repository.save(document);
    if (context.mounted) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => CreativeEditorScreen(document: document),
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
  const HomeQuickNotesBoard({super.key});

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Quick Notes',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => const CreativeJournalHub(initialNotes: true),
                ),
              ),
              child: const Text('All notes'),
            ),
            IconButton(
              tooltip: _expanded ? 'Collapse notes' : 'Show notes',
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            ),
            IconButton.filled(
              tooltip: 'New quick note',
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFFF9F1C),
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
              child: const Text('Unable to load notes. Retry'),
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
                  ),
                );
              }
              return SizedBox(
                height: 146,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: notes.length,
                  separatorBuilder: (_, index) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final note = notes[index];
                    final color = Color(note.color);
                    final ink = color.computeLuminance() > .36
                        ? const Color(0xFF222222)
                        : Colors.white;
                    final preview = _notePreview(note);
                    return SizedBox(
                      width: 166,
                      child: Material(
                        color: color,
                        borderRadius: BorderRadius.circular(10),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  CreativeEditorScreen(document: note),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 4, 4, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (note.pinned)
                                      Icon(Icons.push_pin, color: ink, size: 16)
                                    else
                                      Icon(
                                        Icons.sticky_note_2_outlined,
                                        color: ink,
                                        size: 16,
                                      ),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: 'Hide from Home',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => _setHomeVisibility(
                                        context,
                                        ref.read(creativeRepositoryProvider),
                                        note,
                                        false,
                                      ),
                                      icon: Icon(
                                        Icons.visibility_off_outlined,
                                        color: ink,
                                        size: 18,
                                      ),
                                    ),
                                  ],
                                ),
                                if (note.title.trim().isNotEmpty)
                                  Text(
                                    note.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: ink,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                Expanded(
                                  child: Text(
                                    preview.isEmpty
                                        ? 'Write something…'
                                        : preview,
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: ink, fontSize: 13),
                                  ),
                                ),
                                Text(
                                  _date(note.updatedAt),
                                  style: TextStyle(color: ink, fontSize: 10),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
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

  Future<void> _open(CreativeDocument document) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CreativeEditorScreen(document: document),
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
        await openNewNotebook(context, date: widget.date);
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
      'type': 'sticky',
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
    final color = Color(doc.color);
    final ink = color.computeLuminance() > .36
        ? const Color(0xFF222222)
        : Colors.white;
    return Material(
      color: color,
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
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              if (doc.isNote)
                Expanded(
                  child: Text(
                    _notePreview(doc).isEmpty
                        ? 'Write a quick note…'
                        : _notePreview(doc),
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: ink, fontSize: 13),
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
                        _inRange(doc.updatedAt) &&
                        ('${doc.title} ${doc.isNote ? doc.body : ''}')
                            .toLowerCase()
                            .contains(_query),
                  )
                  .toList();
              final legacy = widget.notes
                  ? <Journal>[]
                  : widget.legacy
                        .where(
                          (row) =>
                              !isCreativeId(row.id) &&
                              _inRange(row.journalDate),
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
                        color: const Color(0xFF8B5CF6),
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
              return CustomScrollView(
                slivers: [
                  if (_grid)
                    SliverPadding(
                      padding: const EdgeInsets.all(12),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          childAspectRatio: widget.notes ? .80 : .70,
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
              );
            },
          ),
        ),
      ],
    );
  }
}
