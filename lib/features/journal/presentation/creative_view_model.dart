import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/creative_repository.dart';
import '../domain/creative_document.dart';

final creativeEditorProvider = NotifierProvider.autoDispose
    .family<CreativeEditorViewModel, CreativeEditorState, CreativeDocument>(
      CreativeEditorViewModel.new,
      dependencies: [creativeRepositoryProvider],
    );

class CreativeEditorState {
  const CreativeEditorState(
    this.document,
    this.status,
    this.canUndo,
    this.canRedo,
  );
  final CreativeDocument document;
  final String status;
  final bool canUndo;
  final bool canRedo;
}

class CreativeEditorViewModel extends Notifier<CreativeEditorState> {
  CreativeEditorViewModel(this.initial);
  final CreativeDocument initial;
  final _undo = <JournalMap>[];
  final _redo = <JournalMap>[];
  JournalMap? _gestureBase;
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;
  late CreativeRepository _repository;
  CreativeDocument? _dirtyDocument;

  @override
  CreativeEditorState build() {
    _repository = ref.watch(creativeRepositoryProvider);
    _repository.editing.add(initial.id);
    ref.onDispose(() {
      _repository.editing.remove(initial.id);
      _disposed = true;
      _timer?.cancel();
      final pending = _dirtyDocument;
      if (pending != null) {
        unawaited(_repository.save(pending).catchError((Object _) {}));
      }
    });
    return CreativeEditorState(initial, 'Saved', false, false);
  }

  void _publish(JournalMap data, String status) {
    final next = state.document.withData(data);
    _dirtyDocument = next;
    state = CreativeEditorState(
      next,
      status,
      _undo.isNotEmpty,
      _redo.isNotEmpty,
    );
  }

  void _remember(JournalMap previous, JournalMap next) {
    final revisions = (next['revisions'] as List? ?? []).cast<JournalMap>();
    final now = DateTime.now();
    final last = revisions.isEmpty
        ? null
        : DateTime.tryParse(revisions.last['at'] as String? ?? '');
    // Keep durable checkpoints at most once a minute, separate from live undo.
    if (last == null || now.difference(last) >= const Duration(minutes: 1)) {
      revisions.add({
        'at': now.toIso8601String(),
        'snapshot': copyJournalMap(previous)..remove('revisions'),
      });
      if (revisions.length > 20) {
        revisions.removeAt(0);
      }
    }
    next['revisions'] = revisions;
  }

  void _checkpoint(JournalMap previous, JournalMap next) {
    _undo.add(copyJournalMap(previous)..remove('revisions'));
    if (_undo.length > 40) {
      _undo.removeAt(0);
    }
    _redo.clear();
    _remember(previous, next);
  }

  void change(void Function(JournalMap data) edit) {
    final previous = state.document.data;
    final next = copyJournalMap(previous);
    edit(next);
    _checkpoint(previous, next);
    _publish(next, 'Saving…');
    _schedule();
  }

  void beginGesture() {
    _gestureBase ??= copyJournalMap(state.document.data);
  }

  void preview(void Function(JournalMap data) edit) {
    final next = copyJournalMap(state.document.data);
    edit(next);
    _publish(next, 'Editing…');
  }

  void endGesture() {
    final previous = _gestureBase;
    _gestureBase = null;
    if (previous == null) {
      return;
    }
    final next = copyJournalMap(state.document.data);
    if (jsonEncode(previous) == jsonEncode(next)) {
      if (state.status == 'Editing…') {
        _publish(next, 'Saving…');
        _schedule();
      }
      return;
    }
    _checkpoint(previous, next);
    _publish(next, 'Saving…');
    _schedule();
  }

  void undo() {
    if (_undo.isEmpty) {
      return;
    }
    _redo.add(state.document.snapshot());
    final next = _undo.removeLast();
    next['revisions'] = state.document.revisions;
    _publish(next, 'Saving…');
    _schedule();
  }

  void redo() {
    if (_redo.isEmpty) {
      return;
    }
    _undo.add(state.document.snapshot());
    final next = _redo.removeLast();
    next['revisions'] = state.document.revisions;
    _publish(next, 'Saving…');
    _schedule();
  }

  void restore(JournalMap revision) {
    change((data) {
      final saved = copyJournalMap(revision);
      final revisions = data['revisions'];
      data
        ..clear()
        ..addAll(saved);
      data['revisions'] = revisions;
    });
  }

  void _schedule() {
    _generation++;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 450), () {
      unawaited(flush());
    });
  }

  bool _deleting = false;

  Future<bool> deleteNote() async {
    if (!state.document.isNote || _deleting) {
      return false;
    }
    _timer?.cancel();
    _generation++;
    _deleting = true;
    final pending = _dirtyDocument;
    _dirtyDocument = null;
    try {
      // The repository serializes this after any in-flight save.
      await _repository.delete(state.document.id);
      return true;
    } catch (_) {
      _deleting = false;
      _dirtyDocument = pending;
      if (!_disposed && pending != null) {
        _schedule();
      }
      return false;
    }
  }

  Future<bool> flush() async {
    if (_deleting) {
      return false;
    }
    if (_dirtyDocument == null) {
      return true;
    }
    _timer?.cancel();
    final generation = ++_generation;
    final doc = state.document;
    final repository = _repository;
    try {
      await repository.save(doc);
      if (!_disposed && generation == _generation) {
        _dirtyDocument = null;
        state = CreativeEditorState(
          state.document,
          'Saved',
          _undo.isNotEmpty,
          _redo.isNotEmpty,
        );
      }
      return true;
    } catch (_) {
      if (!_disposed && generation == _generation) {
        state = CreativeEditorState(
          state.document,
          'Save failed — retry',
          _undo.isNotEmpty,
          _redo.isNotEmpty,
        );
      }
      return false;
    }
  }
}
