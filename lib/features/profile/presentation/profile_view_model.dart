import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/secure_profile_repository.dart';
import '../domain/local_profile.dart';

final localProfileRepositoryProvider = Provider<LocalProfileRepository>((ref) {
  return const SecureProfileRepository(
    FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: false)),
  );
});

final profileViewModelProvider =
    AsyncNotifierProvider<ProfileViewModel, LocalProfile>(ProfileViewModel.new);

class ProfileViewModel extends AsyncNotifier<LocalProfile> {
  @override
  Future<LocalProfile> build() =>
      ref.watch(localProfileRepositoryProvider).read();

  Future<void> save(LocalProfile profile) async {
    await ref.read(localProfileRepositoryProvider).write(profile);
    state = AsyncData(profile);
  }
}
