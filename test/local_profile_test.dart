import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/profile/domain/local_profile.dart';
import 'package:hds/features/profile/presentation/profile_view_model.dart';

class _MemoryRepository implements LocalProfileRepository {
  LocalProfile current = LocalProfile.guest();
  bool fail = false;

  @override
  Future<LocalProfile> read() async => current;

  @override
  Future<void> write(LocalProfile profile) async {
    if (fail) throw StateError('Storage error');
    current = profile;
  }
}

void main() {
  test('profile validates and round trips', () {
    final profile = LocalProfile(name: '  Student  ', bio: '  Hello  ');
    final decoded = LocalProfile.fromJson(profile.toJson());
    expect(decoded.name, 'Student');
    expect(decoded.bio, 'Hello');
    expect(() => LocalProfile(name: ' ', bio: ''), throwsFormatException);
  });

  test('view model saves and reloads through repository', () async {
    final repository = _MemoryRepository();
    final container = ProviderContainer(
      overrides: [localProfileRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    expect(
      (await container.read(profileViewModelProvider.future)).name,
      'Guest User',
    );
    await container
        .read(profileViewModelProvider.notifier)
        .save(LocalProfile(name: 'Student', bio: 'Offline'));
    container.invalidate(profileViewModelProvider);
    expect(
      (await container.read(profileViewModelProvider.future)).name,
      'Student',
    );
  });

  test('failed save leaves previous profile intact', () async {
    final repository = _MemoryRepository();
    final container = ProviderContainer(
      overrides: [localProfileRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    await container.read(profileViewModelProvider.future);
    repository.fail = true;
    await expectLater(
      container
          .read(profileViewModelProvider.notifier)
          .save(LocalProfile(name: 'Student', bio: '')),
      throwsStateError,
    );
    expect(
      (await container.read(profileViewModelProvider.future)).name,
      'Guest User',
    );
  });
}
