import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/hds_database.dart';
import '../../features/date_context/data/date_context_store.dart';

final hdsDatabaseProvider = Provider<HdsDatabase>((ref) {
  throw StateError('No active workspace database');
}, dependencies: []);

final workspaceDateProvider = Provider<DateContextStore>((ref) {
  throw StateError('No active workspace date context');
}, dependencies: []);
