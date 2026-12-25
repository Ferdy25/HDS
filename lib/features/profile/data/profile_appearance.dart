import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/database/workspace_key.dart';
import '../../../core/sync/habit_sync_transport.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/hds_database.dart';
import '../../../core/providers/database_providers.dart';

const profileColors = <String, int>{
  'Amber': 0xffb95013,
  'Clay': 0xffa43447,
  'Orchid': 0xff7953a2,
  'Indigo': 0xff36569e,
  'Ocean': 0xff176679,
  'Pine': 0xff226442,
  'Graphite': 0xff4d505d,
};

class ProfileAppearance {
  const ProfileAppearance({this.avatar, this.banner, this.color = 0xffb95013});
  final Uint8List? avatar, banner;
  final int color;
}

final profileAppearanceProvider = FutureProvider.autoDispose<ProfileAppearance>(
  (ref) {
    final store = ProfileAppearanceStore(ref.watch(hdsDatabaseProvider));
    void refresh() => ref.invalidateSelf();
    store.changed.addListener(refresh);
    ref.onDispose(() => store.changed.removeListener(refresh));
    return store.read();
  },
  dependencies: [hdsDatabaseProvider],
);

class ProfileAppearanceStore {
  ProfileAppearanceStore(this.db);
  final HdsDatabase db;
  Future<void> _prepare() => db.customStatement(
    'CREATE TABLE IF NOT EXISTS profile_appearance (id INTEGER PRIMARY KEY CHECK(id=1),color INTEGER NOT NULL,avatar BLOB,banner BLOB)',
  );
  Future<ProfileAppearance> read() async {
    await _prepare();
    final r = await db
        .customSelect('SELECT * FROM profile_appearance WHERE id=1')
        .getSingleOrNull();
    if (r == null) return const ProfileAppearance();
    return ProfileAppearance(
      color: r.read<int>('color'),
      avatar: r.readNullable<Uint8List>('avatar'),
      banner: r.readNullable<Uint8List>('banner'),
    );
  }

  Future<void> _write(ProfileAppearance look) async {
    await db.customStatement(
      'INSERT OR REPLACE INTO profile_appearance(id,color,avatar,banner) VALUES(1,?,?,?)',
      [look.color, look.avatar, look.banner],
    );
  }

  static final _events = Expando<ValueNotifier<int>>();
  ValueNotifier<int> get changed => _events[db] ??= ValueNotifier(0);

  Future<({int rev, int dirty, int generation})> _state() async {
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS profile_replica(id INTEGER PRIMARY KEY CHECK(id=1),rev INTEGER NOT NULL,dirty INTEGER NOT NULL,generation INTEGER NOT NULL)',
    );
    await db.customStatement(
      'INSERT OR IGNORE INTO profile_replica VALUES(1,0,0,0)',
    );
    final r = await db
        .customSelect('SELECT * FROM profile_replica WHERE id=1')
        .getSingle();
    return (
      rev: r.read<int>('rev'),
      dirty: r.read<int>('dirty'),
      generation: r.read<int>('generation'),
    );
  }

  Future<void> save(
    ProfileAppearance look, {
    ProfileAppearance? original,
  }) async {
    await db.transaction(() async {
      final current = await read();
      final before = original ?? current;
      final mask =
          (listEquals(before.avatar, look.avatar) ? 0 : 1) |
          (listEquals(before.banner, look.banner) ? 0 : 2) |
          (before.color == look.color ? 0 : 4);
      if (mask == 0) return;
      await _write(
        ProfileAppearance(
          avatar: mask & 1 != 0 ? look.avatar : current.avatar,
          banner: mask & 2 != 0 ? look.banner : current.banner,
          color: mask & 4 != 0 ? look.color : current.color,
        ),
      );
      if (db.workspaceKey != guestWorkspaceKey) {
        await _state();
        await db.customStatement(
          'UPDATE profile_replica SET dirty=dirty | ?,generation=generation+1 WHERE id=1',
          [mask],
        );
      }
    });
    changed.value++;
  }
}

typedef AppearanceExchange = Future<HabitSyncResponse> Function(
  String,
  Map<String, dynamic>,
);
final profileCloudProvider = Provider<ProfileCloud?>(
  (ref) => null,
  dependencies: [],
);

class ProfileCloud {
  ProfileCloud(HdsDatabase db, this.access, this.exchange)
    : store = ProfileAppearanceStore(db);
  final ProfileAppearanceStore store;
  final Future<String?> Function() access;
  final AppearanceExchange exchange;
  bool _closed = false, _again = false;
  Future<bool>? _running;
  Future<void> close() async {
    _closed = true;
    await _running;
  }

  Future<bool> sync() {
    if (_closed || store.db.workspaceKey == guestWorkspaceKey) {
      return Future.value(false);
    }
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _drain().whenComplete(() => _running = null);
  }

  Future<bool> _drain() async {
    bool success = false;
    do {
      _again = false;
      try {
        success = await _round();
      } catch (_) {
        success = false;
      }
    } while (_again && !_closed);
    return success;
  }

  Future<bool> _round() async {
    final token = await access();
    if (_closed || token == null) return false;
    final db = store.db;
    final state = await store._state();
    final seed = <String, dynamic>{}, edits = <String, dynamic>{};
    if (state.rev == 0 || state.dirty != 0) {
      final look = await store.read();
      void field(
        String name,
        int bit,
        Object? value, {
        bool defaultValue = false,
      }) {
        final dirty = state.dirty & bit != 0;
        if (!dirty && (state.rev != 0 || value == null || defaultValue)) return;
        (dirty ? edits : seed)[name] = value is Uint8List
            ? base64Encode(value)
            : value;
      }

      field('avatar', 1, look.avatar);
      field('banner', 2, look.banner);
      field(
        'color',
        4,
        look.color,
        defaultValue: look.color == const ProfileAppearance().color,
      );
    }
    if (_closed) return false;
    final response = await exchange(token, {
      'revision': state.rev,
      'seed': seed,
      'edits': edits,
    });
    if (_closed || response.status != 200) return false;
    final rev = response.body['revision'], value = response.body['appearance'];
    if (rev is! int || rev < state.rev) return false;
    if (value == null) return rev == state.rev && edits.isEmpty && seed.isEmpty;
    if (value is! Map || rev == 0) return false;
    Uint8List? decode(String key) {
      if (value[key] == null) return null;
      final bytes = base64Decode(value[key] as String);
      if (bytes.isEmpty || bytes.length > 4 * 1024 * 1024) {
        throw const FormatException();
      }
      return bytes;
    }

    final look = ProfileAppearance(
      avatar: decode('avatar'),
      banner: decode('banner'),
      color: value['color'] as int? ?? const ProfileAppearance().color,
    );
    final applied = await db.transaction(() async {
      if (_closed) return false;
      if (await store._state() != state) {
        _again = true;
        return false;
      }
      await store._prepare();
      await store._write(look);
      await db.customStatement(
        'UPDATE profile_replica SET rev=?,dirty=0 WHERE id=1',
        [rev],
      );
      return true;
    });
    if (applied && !_closed) store.changed.value++;
    return applied;
  }
}
