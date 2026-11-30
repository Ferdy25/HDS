import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/hds_database.dart';

final hdsDatabaseProvider = Provider<HdsDatabase>((ref) {
  final database = HdsDatabase();
  ref.onDispose(database.close);
  return database;
});
