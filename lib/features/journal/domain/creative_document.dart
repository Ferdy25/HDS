import 'dart:math';

typedef JournalMap = Map<String, dynamic>;

JournalMap copyJournalMap(JournalMap value) => {
  for (final entry in value.entries) entry.key: _copyValue(entry.value),
};

dynamic _copyValue(dynamic value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        entry.key as String: _copyValue(entry.value),
    };
  }
  if (value is List) {
    return <dynamic>[for (final item in value) _copyValue(item)];
  }
  return value;
}

// Avoid traversing the complete revision history just to discard it.
JournalMap journalSnapshot(JournalMap data) =>
    copyJournalMap({...data}..remove('revisions'));

String journalId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

const journalColors = <int>[
  0xFFFF9F1C,
  0xFFFF4FA3,
  0xFF22C55E,
  0xFF8B5CF6,
  0xFF38BDF8,
  0xFFFFE070,
  0xFFFFB5D5,
  0xFFA7EAB6,
  0xFFD0B9FF,
  0xFFFFFFFF,
  0xFF222222,
];

JournalMap newJournalPage() => {
  'id': journalId(),
  'paper': 'Dotted',
  'landscape': false,
  'elements': <JournalMap>[],
  'strokes': <JournalMap>[],
};

class CreativeDocument {
  CreativeDocument(this.id, this.createdAt, this.updatedAt, JournalMap data)
    : data = copyJournalMap(data);

  // The caller transfers a freshly decoded or copy-on-write tree.
  CreativeDocument.owned(this.id,this.createdAt,this.updatedAt,this.data);
  final String id;
  final DateTime createdAt;
  final DateTime updatedAt;
  final JournalMap data;
  bool get isNote => id.startsWith('hds-note-');
  String get title => data['title'] as String? ?? 'Untitled';
  int get color => data['color'] as int? ?? journalColors.first;
  bool get pinned => data['pinned'] == true;
  String get body => data['body'] as String? ?? '';
  List<JournalMap> get pages =>
      (data['pages'] as List? ?? const []).cast<JournalMap>();
  List<JournalMap> get revisions =>
      (data['revisions'] as List? ?? const []).cast<JournalMap>();

  static CreativeDocument create({
    required bool note,
    required String title,
    required int color,
    DateTime? date,
  }) {
    final now = DateTime.now();
    return CreativeDocument(
      'hds-${note ? 'note' : 'book'}-${journalId()}',
      date ?? now,
      now,
      {
        'version': 1,
        'title': title,
        'color': color,
        'pinned': false,
        'body': '',
        'pages': note ? <JournalMap>[] : [newJournalPage()],
        'revisions': <JournalMap>[],
      },
    );
  }

  CreativeDocument withData(JournalMap next) =>
      CreativeDocument(id, createdAt, DateTime.now(), next);

  JournalMap snapshot() => journalSnapshot(data);
}
