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

  Future<void> _run(
    Future<IdentityState> Function() operation, {
    bool preserveOnClientError = false,
  }) async {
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
      if (preserveOnClientError &&
          previous.status == IdentityStatus.verified &&
          error is IdentityFailure &&
          (error.statusCode == 400 ||
              error.statusCode == 409 ||
              error.statusCode == 429)) {
        state = AsyncData(
          _current(IdentityStatus.verified, message: error.message),
        );
      } else {
        state = AsyncData(_unavailable(error));
      }
    } finally {
      _running = false;
    }
  }

  Future<void> verify() => _run(_verify);

  Future<void> authenticate({
    required String email,
    required String password,
    String? name,
    String? code,
    bool google = false,
  }) => _run(() async {
    if (_session != null) {
      return _current(
        IdentityStatus.reauthenticationRequired,
        message: 'Sign out of the current server account first.',
      );
    }
    final next = google
        ? await _advanced.loginWithGoogle()
        : name == null
        ? await _repo.login(email, password)
        : code == null
        ? await _repo.register(email, password, name)
        : await _advanced.registerVerified(email, password, name, code);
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

  AdvancedIdentityRepository get _advanced {
    final Object repo = _repo;
    if (repo is AdvancedIdentityRepository) {
      return repo;
    }
    throw const IdentityFailure('Advanced authentication is unavailable.');
  }

  Future<void> requestEmailCode(String purpose, String email) => _run(() async {
    final session = _session;
    if (purpose == 'verify') {
      final verified = await _verify();
      if (verified.status != IdentityStatus.verified) {
        return verified;
      }
      await _advanced.requestCode(
        purpose,
        _session!.account.email,
        access: _session!.accessToken,
      );
      return _current(
        IdentityStatus.verified,
        message: 'If delivery succeeds, check your email for the code.',
      );
    }
    if (session != null) {
      throw const IdentityFailure('Sign out before continuing.');
    }
    await _advanced.requestCode(purpose, email);
    return _current(
      IdentityStatus.guest,
      message: 'If eligible, check your email for the code.',
    );
  }, preserveOnClientError: true);

  RegistrationFlowRepository get _registrationFlow {
    final Object repo = _repo;
    if (repo is RegistrationFlowRepository) {
      return repo;
    }
    throw const IdentityFailure('Registration flow is unavailable.');
  }

  Future<bool> checkRegistrationCode(String email, String code) async {
    var accepted = false;
    await _run(() async {
      if (_session != null) {
        throw const IdentityFailure('Sign out before continuing.');
      }
      await _registrationFlow.checkRegistrationCode(email, code);
      accepted = true;
      return _current(IdentityStatus.guest);
    });
    return accepted;
  }

  Future<bool> createAccountForLogin(
    String email,
    String password,
    String name,
    String code,
  ) async {
    var created = false;
    await _run(() async {
      if (_session != null) {
        throw const IdentityFailure('Sign out before continuing.');
      }
      await _registrationFlow.createAccountForLogin(
        email,
        password,
        name,
        code,
      );
      created = true;
      return _current(IdentityStatus.guest);
    });
    return created;
  }

  Future<void> verifyEmailCode(String code) => _run(() async {
    final verified = await _verify();
    if (verified.status != IdentityStatus.verified) {
      return verified;
    }
    await _advanced.verifyEmail(_session!.accessToken, code);
    return _current(IdentityStatus.verified, message: 'Email verified.');
  }, preserveOnClientError: true);

  Future<void> resetPassword(String email, String code, String password) =>
      _run(() async {
        if (_session != null) {
          throw const IdentityFailure(
            'Sign out before resetting your password.',
          );
        }
        await _advanced.resetPassword(email, code, password);
        return _current(
          IdentityStatus.guest,
          message: 'Password reset. Sign in with your new password.',
        );
      });

  Future<void> linkGoogle(String password) => _run(() async {
    final verified = await _verify();
    if (verified.status != IdentityStatus.verified) {
      return verified;
    }
    await _advanced.linkGoogle(_session!.accessToken, password);
    return _current(IdentityStatus.verified, message: 'Google account linked.');
  }, preserveOnClientError: true);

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
    await ref.read(guestEntryProvider.notifier).setGuest(true);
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
      await ref.read(guestEntryProvider.notifier).setGuest(true);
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
