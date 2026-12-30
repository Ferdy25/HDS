import 'dart:convert';

import 'creative_document.dart';

/// Reversible edits, serialized independently so closed editors retain no
/// document tree in RAM. Media references stay references.
class EditHistory {
  static const maxBytes = 5 * 1024 * 1024, maxSteps = 200;
  final _past = <String>[], _future = <String>[];
  int _size = 0;
  bool get canUndo => _past.isNotEmpty;
  bool get canRedo => _future.isNotEmpty;

  JournalMap export() => {'past': List.of(_past), 'future': List.of(_future)};
  void restore(JournalMap value) {
    final past = (value['past'] as List).cast<String>().toList();
    final future = (value['future'] as List).cast<String>().toList();
    final bytes = [
      ...past,
      ...future,
    ].fold<int>(0, (n, s) => n + utf8.encode(s).length);
    if (past.length + future.length > maxSteps || bytes > maxBytes) return;
    _past
      ..clear()
      ..addAll(past);
    _future
      ..clear()
      ..addAll(future);
    _size = bytes;
  }

  void prepend(JournalMap value) {
    // New input may arrive while the encrypted history is still being read.
    if (!canUndo && !canRedo) return;
    for (final entry in (value['past'] as List).cast<String>().reversed) {
      final bytes = utf8.encode(entry).length;
      if (_size + bytes > maxBytes ||
          _past.length + _future.length >= maxSteps) {
        break;
      }
      _past.insert(0, entry);
      _size += bytes;
    }
  }

  void record(JournalMap before, JournalMap after, {bool mergePrevious = false}) {
    final merge = mergePrevious && _past.isNotEmpty && _future.isEmpty;
    final base = merge ? _applyStep(before, _past.last, forward: false) : before;
    final ops = <List<dynamic>>[];
    _diff(base, after, [], ops);
    if (ops.isEmpty && !merge) return;
    if (merge) {
      _size -= utf8.encode(_past.removeLast()).length;
    }
    if (ops.isEmpty) return;
    final step = jsonEncode(ops);
    for (final entry in _future) {
      _size -= utf8.encode(entry).length;
    }
    _future.clear();
    _past.add(step);
    _size += utf8.encode(step).length;
    while (_past.length > maxSteps || _size > maxBytes) {
      _size -= utf8.encode(_past.removeAt(0)).length;
    }
  }

  static bool sameContent(JournalMap a, JournalMap b) =>
      _same({...a}..remove('revisions'), {...b}..remove('revisions'));

  static bool _same(dynamic a, dynamic b) {
    if (a == b) return true;
    if (a is Map && b is Map) {
      return a.length == b.length &&
          a.keys.every((k) => b.containsKey(k) && _same(a[k], b[k]));
    }
    if (a is List && b is List && a.length == b.length) {
      for (var i = 0; i < a.length; i++) {
        if (!_same(a[i], b[i])) return false;
      }
      return true;
    }
    return false;
  }

  static void _diff(
    dynamic a,
    dynamic b,
    List<dynamic> path,
    List<List<dynamic>> ops,
  ) {
    if (a == b) return;
    if (a is Map && b is Map) {
      for (final key in {...a.keys, ...b.keys}) {
        if (path.isEmpty && key == 'revisions') continue;
        if (!a.containsKey(key) || !b.containsKey(key)) {
          ops.add([
            path,
            key,
            if (a.containsKey(key)) [a[key]] else [],
            if (b.containsKey(key)) [b[key]] else [],
          ]);
        } else {
          _diff(a[key], b[key], [...path, key], ops);
        }
      }
    } else if (a is List && b is List) {
      var start = 0, left = a.length, right = b.length;
      while (start < left && start < right && _same(a[start], b[start])) {
        start++;
      }
      while (start < left &&
          start < right &&
          _same(a[left - 1], b[right - 1])) {
        left--;
        right--;
      }
      if (left == right) {
        for (var i = start; i < left; i++) {
          _diff(a[i], b[i], [...path, i], ops);
        }
      } else {
        ops.add([path, start, a.sublist(start, left), b.sublist(start, right)]);
      }
    } else {
      ops.add([
        path.sublist(0, path.length - 1),
        path.last,
        [a],
        [b],
      ]);
    }
  }

  JournalMap apply(JournalMap current, {required bool forward}) {
    final from = forward ? _future : _past;
    final to = forward ? _past : _future;
    final result = _applyStep(current, from.last, forward: forward);
    to.add(from.removeLast());
    return result;
  }

  static JournalMap _applyStep(JournalMap current, String step, {required bool forward}) {
    // Copy just the edited paths, including legacy dynamically typed maps.
    final result = {...current}..remove('revisions');
    final owned = Set<Object>.identity()..add(result);
    final entries = jsonDecode(step) as List;
    for (final entry in forward ? entries : entries.reversed) {
      dynamic parent = result;
      for (final part in entry[0]) {
        dynamic child = parent[part];
        if (!owned.contains(child)) {
          child = child is List
              ? List<dynamic>.of(child)
              : JournalMap.from(child as Map);
          parent[part] = child;
          owned.add(child);
        }
        parent = child;
      }
      final key = entry[1];
      final before = entry[forward ? 2 : 3] as List;
      final after = entry[forward ? 3 : 2] as List;
      if (parent is List) {
        parent.replaceRange(key, key + before.length as int, after);
      } else if (after.isEmpty) {
        parent.remove(key);
      } else {
        parent[key] = after.single;
      }
    }
    return result;
  }
}
