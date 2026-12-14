import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class GuestEntryStore {
  Future<bool> read();
  Future<void> write(bool guest);
}

class SecureGuestEntryStore implements GuestEntryStore {
  const SecureGuestEntryStore(this.storage);

  final FlutterSecureStorage storage;
  static const key = 'hds.entry.guest.v1';

  @override
  Future<bool> read() async => await storage.read(key: key) == 'true';

  @override
  Future<void> write(bool guest) async {
    if (guest) {
      await storage.write(key: key, value: 'true');
    } else {
      await storage.delete(key: key);
    }
  }
}

final guestEntryStoreProvider = Provider<GuestEntryStore>(
  (ref) => const SecureGuestEntryStore(
    FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: false)),
  ),
);

final guestEntryProvider = AsyncNotifierProvider<GuestEntryViewModel, bool>(
  GuestEntryViewModel.new,
);

class GuestEntryViewModel extends AsyncNotifier<bool> {
  @override
  Future<bool> build() => ref.watch(guestEntryStoreProvider).read();

  Future<void> setGuest(bool guest) async {
    // Wait for the initial read, so it cannot overwrite the new selection.
    try {
      await future;
    } catch (_) {
      // An explicit new choice may repair an unreadable preference.
      // A failed secure-storage write still propagates to the caller.
    }
    await ref.read(guestEntryStoreProvider).write(guest);
    state = AsyncData(guest);
  }
}
