import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/server_identity_repository.dart';
import '../domain/server_identity.dart';
import 'guest_entry_view_model.dart';

final identityRepositoryProvider = Provider<IdentityRepository>(
  (ref) => ServerIdentityRepository(),
);

final serverIdentityProvider =
    AsyncNotifierProvider<ServerIdentityViewModel, IdentityState>(
      ServerIdentityViewModel.new,
    );

class ServerIdentityViewModel extends AsyncNotifier<IdentityState> {
  ServerSession? _session;
  bool _running = false;
  bool _loaded = false;

  IdentityRepository get _repo => ref.read(identityRepositoryProvider);

  @override
  Future<IdentityState> build() async {
    _session = await _repo.read();
    _loaded = true;
    return _verify();
  }

  IdentityState _current(IdentityStatus status, {String? message}) =>
      IdentityState(
        account: _session?.account,
        status: status,
        message: message,
      );

  IdentityState _unavailable(Object error) {
    final message = error is IdentityFailure
        ? error.message
        : 'Could not verify or save the session.';
    if (_session == null) {
      return _current(IdentityStatus.guest, message: message);
    }
    return _current(
      _session!.refreshPending
          ? IdentityStatus.reauthenticationRequired
          : IdentityStatus.offline,
      message: message,
    );
  }

  Future<IdentityState> _verify() async {
    final session = _session;
    if (session == null) {
      return _current(IdentityStatus.guest);
    }
    if (session.refreshPending) {
      return _current(
        IdentityStatus.reauthenticationRequired,
        message: 'A refresh was interrupted. Sign out, then sign in again.',
      );
    }
    try {
      final profile = await _repo.me(session.accessToken);
      final updated = session.withAccount(profile);
      await _repo.write(updated);
      _session = updated;
      return _current(IdentityStatus.verified);
    } on IdentityFailure catch (error) {
      if (error.statusCode != 401) {
        return _unavailable(error);
      }
    } catch (error) {
      return _unavailable(error);
    }

    // Persist before sending. Never retry an ambiguous refresh automatically.
    try {
      final pending = session.markRefreshPending();
      await _repo.write(pending);
      _session = pending;
      final rotated = session.acceptRotation(
        await _repo.refresh(session.refreshToken),
      );
      await _repo.write(rotated);
      _session = rotated;
      return _current(IdentityStatus.verified);
    } catch (error) {
      return _unavailable(error);
    }
  }

  Future<void> _run(Future<IdentityState> Function() operation) async {
    final previous = state.asData?.value;
    if (!_loaded || _running || previous == null) {
      return;
    }
    _running = true;
    state = AsyncData(
      IdentityState(
        account: previous.account,
        status: previous.status,
        busy: true,
      ),
    );
    try {
      state = AsyncData(await operation());
    } catch (error) {
      state = AsyncData(_unavailable(error));
    } finally {
      _running = false;
    }
  }

  Future<void> verify() => _run(_verify);

  Future<void> authenticate({
    required String email,
    required String password,
    String? name,
  }) => _run(() async {
    if (_session != null) {
      return _current(
        IdentityStatus.reauthenticationRequired,
        message: 'Sign out of the current server account first.',
      );
    }
    final next = name == null
        ? await _repo.login(email, password)
        : await _repo.register(email, password, name);
    try {
      await _repo.write(next);
    } catch (_) {
      try {
        await _repo.logout(next.refreshToken);
      } catch (_) {
        // No token is logged or exposed. Server expiry remains the fallback.
      }
      rethrow;
    }
    _session = next;
    return _current(IdentityStatus.verified);
  });

  Future<void> updateProfile(String name, String bio) => _run(() async {
    final verified = await _verify();
    if (verified.status != IdentityStatus.verified) {
      return verified;
    }
    final session = _session!;
    final profile = await _repo.update(session.accessToken, name, bio);
    final updated = session.withAccount(profile);
    await _repo.write(updated);
    _session = updated;
    return _current(IdentityStatus.verified, message: 'Server profile saved.');
  });

  Future<void> logout({bool localOnly = false}) => _run(() async {
    final session = _session;
    if (session != null && !localOnly) {
      await _repo.logout(session.refreshToken);
    }
    await ref.read(guestEntryProvider.notifier).setGuest(false);
    await _repo.clear();
    _session = null;
    return _current(
      IdentityStatus.guest,
      message: localOnly
          ? 'Local session removed. Server revocation was not confirmed.'
          : 'Signed out.',
    );
  });

  // Explicit recovery for unreadable storage; never wipes unrelated keys.
  Future<void> discardUnreadableSession() async {
    if (_running || state.asError == null) {
      return;
    }
    _running = true;
    try {
      await ref.read(guestEntryProvider.notifier).setGuest(false);
      await _repo.clear();
      _session = null;
      _loaded = true;
      state = AsyncData(
        _current(
          IdentityStatus.guest,
          message:
              'Local session removed. Server revocation was not confirmed.',
        ),
      );
    } catch (_) {
      state = AsyncError(
        const IdentityFailure('Unable to clear the local session.'),
        StackTrace.current,
      );
    } finally {
      _running = false;
    }
  }
}
