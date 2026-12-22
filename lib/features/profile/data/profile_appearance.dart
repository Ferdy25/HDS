import 'dart:typed_data';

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
  (ref) => ProfileAppearanceStore(ref.watch(hdsDatabaseProvider)).read(),
  dependencies: [hdsDatabaseProvider],
);

// Each workspace owns a separate database. Images stay on this device and
// are never placed in an account request or a journal replication payload.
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

  Future<void> save(ProfileAppearance look) async {
    await _prepare();
    await db.customStatement(
      'INSERT OR REPLACE INTO profile_appearance(id,color,avatar,banner) VALUES(1,?,?,?)',
      [look.color, look.avatar, look.banner],
    );
  }
}
