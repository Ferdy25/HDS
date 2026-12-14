import '../../../core/database/workspace_key.dart';
import '../../../core/providers/database_providers.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/secure_profile_repository.dart';
import '../domain/local_profile.dart';

final localProfileRepositoryProvider = Provider<LocalProfileRepository>((ref) {
  final key = ref.watch(hdsDatabaseProvider).workspaceKey;
  return SecureProfileRepository(
    const FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: false)),
    key: key == guestWorkspaceKey
        ? SecureProfileRepository.storageKey
        : '${SecureProfileRepository.storageKey}.$key',
  );
}, dependencies: [hdsDatabaseProvider]);

final profileViewModelProvider =
    AsyncNotifierProvider<ProfileViewModel, LocalProfile>(
      ProfileViewModel.new,
      dependencies: [localProfileRepositoryProvider],
    );

class ProfileViewModel extends AsyncNotifier<LocalProfile> {
  @override
  Future<LocalProfile> build() =>
      ref.watch(localProfileRepositoryProvider).read();

  Future<void> save(LocalProfile profile) async {
    await ref.read(localProfileRepositoryProvider).write(profile);
    state = AsyncData(profile);
  }
}
