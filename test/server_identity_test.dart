import 'package:hds/features/auth/presentation/identity_greeting.dart';
import 'package:hds/features/auth/presentation/active_workspace_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hds/features/auth/presentation/guest_entry_view_model.dart';
import 'package:hds/features/auth/presentation/startup_identity_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/auth/data/server_identity_repository.dart';
import 'package:hds/features/auth/domain/server_identity.dart';
import 'package:hds/features/auth/presentation/server_identity_view_model.dart';

const _account = ServerAccount(
  id: 'account-a',
  email: 'test@example.invalid',
  displayName: 'Test',
  bio: '',
);
const _session = ServerSession(
  account: _account,
  accessToken: 'access-one',
  refreshToken: 'refresh-one',
);
const _rotated = ServerSession(
  account: _account,
  accessToken: 'access-two',
  refreshToken: 'refresh-two',
);

class _FakeRepository implements IdentityRepository {
  ServerSession? saved;
  bool unauthorized = false;
  bool offline = false;
  bool failRefresh = false;
  int refreshes = 0;
  int logouts = 0;

  @override
  Future<ServerSession?> read() async => saved;

  @override
  Future<void> write(ServerSession session) async {
    saved = session;
  }

  @override
  Future<void> clear() async {
    saved = null;
  }

  @override
  Future<ServerSession> login(String email, String password) async => _session;

  @override
  Future<ServerSession> register(
    String email,
    String password,
    String name,
  ) async => _session;

  @override
  Future<ServerAccount> me(String accessToken) async {
    if (offline) {
      throw const IdentityFailure('Offline');
    }
    if (unauthorized) {
      throw const IdentityFailure('Expired', statusCode: 401);
    }
    return _account;
  }

  @override
  Future<ServerSession> refresh(String refreshToken) async {
    refreshes++;
    if (saved?.refreshPending != true) {
      throw StateError('Rotation was not persisted first');
    }
    if (failRefresh) {
      throw const IdentityFailure('Connection lost');
    }
    unauthorized = false;
    return _rotated;
  }

  @override
  Future<void> logout(String refreshToken) async {
    logouts++;
    if (offline) {
      throw const IdentityFailure('Offline');
    }
  }

  @override
  Future<ServerAccount> update(
    String accessToken,
    String name,
    String bio,
  ) async => ServerAccount(
    id: _account.id,
    email: _account.email,
    displayName: name,
    bio: bio,
  );
}

class _GuestStore implements GuestEntryStore {
  _GuestStore([this.saved = false]);
  bool saved;

  @override
  Future<bool> read() async => saved;

  @override
  Future<void> write(bool guest) async {
    saved = guest;
  }
}

ProviderContainer _container(_FakeRepository repo, [_GuestStore? guestStore]) {
  final container = ProviderContainer(
    overrides: [
      identityRepositoryProvider.overrideWithValue(repo),
      guestEntryStoreProvider.overrideWithValue(guestStore ?? _GuestStore()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('workspace identity follows entry and canonical account id', () async {
    final repo = _FakeRepository();
    final container = _container(repo, _GuestStore());
    await container.read(serverIdentityProvider.future);
    await container.read(guestEntryProvider.future);
    expect(container.read(activeWorkspaceIdentityProvider), isNull);
    await container.read(guestEntryProvider.notifier).setGuest(true);
    final guest = container.read(activeWorkspaceIdentityProvider)!;
    expect(guest.isGuest, isTrue);
    expect(guest.accountId, isNull);
    final vm = container.read(serverIdentityProvider.notifier);
    await vm.authenticate(email: _account.email, password: 'test-password-123');
    final account = container.read(activeWorkspaceIdentityProvider)!;
    expect(account.isGuest, isFalse);
    expect(account.accountId, _account.id);
    expect(account.displayName, _account.displayName);
    await vm.updateProfile('Updated', 'Bio');
    expect(
      container.read(activeWorkspaceIdentityProvider)?.accountId,
      _account.id,
    );
    expect(
      container.read(activeWorkspaceIdentityProvider)?.displayName,
      'Updated',
    );
    await vm.logout();
    expect(container.read(activeWorkspaceIdentityProvider)?.isGuest, isTrue);
  });

  test(
    'saved offline account keeps its canonical workspace identity',
    () async {
      final repo = _FakeRepository()
        ..saved = _session
        ..offline = true;
      final container = _container(repo);
      await container.read(serverIdentityProvider.future);
      final identity = container.read(activeWorkspaceIdentityProvider)!;
      expect(identity.accountId, _account.id);
      expect(identity.displayName, _account.displayName);
    },
  );

  test(
    'reauthentication does not resolve to guest or account workspace',
    () async {
      final repo = _FakeRepository()..saved = _session.markRefreshPending();
      final container = _container(repo, _GuestStore(true));
      await container.read(guestEntryProvider.future);
      await container.read(serverIdentityProvider.future);
      expect(container.read(activeWorkspaceIdentityProvider), isNull);
    },
  );

  testWidgets('Home greeting follows authenticated name and profile updates', (
    tester,
  ) async {
    final container = _container(_FakeRepository(), _GuestStore(true));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: HdsIdentityGreeting('Hello, User!')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hello, User!'), findsOneWidget);
    final vm = container.read(serverIdentityProvider.notifier);
    await vm.authenticate(email: _account.email, password: 'test-password-123');
    await tester.pumpAndSettle();
    expect(find.text('Hello, Test!'), findsOneWidget);
    await vm.updateProfile('Updated', 'Bio');
    await tester.pumpAndSettle();
    expect(find.text('Hello, Updated!'), findsOneWidget);
    await vm.logout();
    await tester.pumpAndSettle();
    expect(find.text('Hello, User!'), findsOneWidget);
    expect(find.text('Hello, Updated!'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('rich Home greeting preserves styling and follows account', (
    tester,
  ) async {
    final container = _container(_FakeRepository(), _GuestStore(true));
    const nameStyle = TextStyle(
      fontWeight: FontWeight.bold,
      color: Colors.orange,
    );
    const span = TextSpan(
      text: 'Hello, ',
      children: [
        TextSpan(text: 'User!', style: nameStyle),
        TextSpan(text: ' 👋'),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                HdsIdentityRichGreeting(span),
                HdsIdentityRichText(text: span),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hello, User! 👋', findRichText: true), findsNWidgets(2));
    final vm = container.read(serverIdentityProvider.notifier);
    await vm.authenticate(email: _account.email, password: 'test-password-123');
    await tester.pumpAndSettle();
    expect(find.text('Hello, Test! 👋', findRichText: true), findsNWidgets(2));
    final text = tester.widget<Text>(
      find.descendant(
        of: find.byType(HdsIdentityRichGreeting),
        matching: find.byType(Text),
      ),
    );
    final child = (text.textSpan as TextSpan).children!.first as TextSpan;
    expect(child.style, nameStyle);
    await vm.updateProfile('Updated', 'Bio');
    await tester.pumpAndSettle();
    expect(
      find.text('Hello, Updated! 👋', findRichText: true),
      findsNWidgets(2),
    );
    await vm.logout();
    await tester.pumpAndSettle();
    expect(find.text('Hello, User! 👋', findRichText: true), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('release refuses cleartext; emulator debug permits local API', () {
    expect(
      () => identityApiBase('http://10.0.2.2:8080', debug: false),
      throwsA(isA<IdentityFailure>()),
    );
    expect(identityApiBase('', debug: true).host, '10.0.2.2');
    expect(
      () => identityApiBase('http://example.com', debug: true),
      throwsA(isA<IdentityFailure>()),
    );
    expect(
      identityApiBase('https://api.example.com', debug: false).scheme,
      'https',
    );
  });

  test('session round trip and rotation preserve identity', () {
    final loaded = ServerSession.fromJson(_session.toJson());
    expect(loaded.account.id, _account.id);
    expect(loaded.markRefreshPending().refreshPending, isTrue);
    expect(loaded.acceptRotation(_rotated).refreshToken, 'refresh-two');
    expect(() => loaded.acceptRotation(_session), throwsFormatException);
    expect(
      () => loaded.withAccount(
        const ServerAccount(
          id: 'account-b',
          email: 'b@example.invalid',
          displayName: 'B',
          bio: '',
        ),
      ),
      throwsFormatException,
    );
  });

  test('login stores session; server profile and logout work', () async {
    final repo = _FakeRepository();
    final container = _container(repo);
    expect(
      (await container.read(serverIdentityProvider.future)).status,
      IdentityStatus.guest,
    );
    final vm = container.read(serverIdentityProvider.notifier);
    await vm.authenticate(email: _account.email, password: 'test-password-123');
    expect(repo.saved?.account.id, _account.id);
    await vm.updateProfile('Updated', 'Bio');
    expect(repo.saved?.account.displayName, 'Updated');
    await vm.logout();
    expect(repo.logouts, 1);
    expect(repo.saved, isNull);
    expect(
      container.read(serverIdentityProvider).asData?.value.status,
      IdentityStatus.guest,
    );
  });

  test('expired access token rotates refresh exactly once', () async {
    final repo = _FakeRepository()
      ..saved = _session
      ..unauthorized = true;
    final container = _container(repo);
    final value = await container.read(serverIdentityProvider.future);
    expect(value.status, IdentityStatus.verified);
    expect(repo.refreshes, 1);
    expect(repo.saved?.refreshToken, 'refresh-two');
    expect(repo.saved?.refreshPending, isFalse);
  });

  test('offline cached identity never claims server verification', () async {
    final repo = _FakeRepository()
      ..saved = _session
      ..offline = true;
    final container = _container(repo);
    final value = await container.read(serverIdentityProvider.future);
    expect(value.status, IdentityStatus.offline);
    expect(repo.saved?.refreshToken, 'refresh-one');
    expect(repo.refreshes, 0);
    await container.read(serverIdentityProvider.notifier).logout();
    expect(repo.saved, isNotNull);
  });

  test(
    'ambiguous refresh is not replayed after failure or new container',
    () async {
      final repo = _FakeRepository()
        ..saved = _session
        ..unauthorized = true
        ..failRefresh = true;
      final container = _container(repo);
      expect(
        (await container.read(serverIdentityProvider.future)).status,
        IdentityStatus.reauthenticationRequired,
      );
      expect(repo.saved?.refreshPending, isTrue);
      await container.read(serverIdentityProvider.notifier).verify();
      expect(repo.refreshes, 1);
      final restarted = _container(repo);
      expect(
        (await restarted.read(serverIdentityProvider.future)).status,
        IdentityStatus.reauthenticationRequired,
      );
      expect(repo.refreshes, 1);
    },
  );

  test('guest entry survives rebuilding the provider container', () async {
    final guestStore = _GuestStore();
    final first = _container(_FakeRepository(), guestStore);
    expect(await first.read(guestEntryProvider.future), isFalse);
    await first.read(guestEntryProvider.notifier).setGuest(true);
    expect(guestStore.saved, isTrue);
    final restarted = _container(_FakeRepository(), guestStore);
    expect(await restarted.read(guestEntryProvider.future), isTrue);
  });

  test('successful logout clears session and opens Guest', () async {
    final guestStore = _GuestStore(true);
    final repo = _FakeRepository()..saved = _session;
    final container = _container(repo, guestStore);
    await container.read(serverIdentityProvider.future);
    await container.read(serverIdentityProvider.notifier).logout();
    expect(repo.saved, isNull);
    expect(guestStore.saved, isTrue);
    expect(container.read(guestEntryProvider).asData?.value, isTrue);
  });

  testWidgets(
    'responsive entry starts collapsed and registration advances from name',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final container = _container(_FakeRepository());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: StartupIdentityGate(child: Text('Workspace ready')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNothing);
      await tester.ensureVisible(find.text('Login with another method'));
      await tester.tap(find.text('Login with another method'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(2));
      await tester.ensureVisible(find.text('Register'));
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();
      expect(find.text('Step 1 of 4'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'Test Name');
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 4'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('fresh install starts on credentials rather than Home', (
    tester,
  ) async {
    final container = _container(_FakeRepository());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: StartupIdentityGate(child: Text('Workspace ready')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Welcome back!'), findsOneWidget);
    expect(find.text('Workspace ready'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('saved guest entry opens Home without credentials', (
    tester,
  ) async {
    final container = _container(_FakeRepository(), _GuestStore(true));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: StartupIdentityGate(child: Text('Workspace ready')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Workspace ready'), findsOneWidget);
    expect(find.text('Welcome back!'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('saved account restores Home; sign out returns to Guest', (
    tester,
  ) async {
    final repo = _FakeRepository()..saved = _session;
    final container = _container(repo, _GuestStore(true));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: StartupIdentityGate(child: Text('Workspace ready')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Workspace ready'), findsOneWidget);
    await container.read(serverIdentityProvider.notifier).logout();
    await tester.pumpAndSettle();
    expect(find.text('Workspace ready'), findsOneWidget);
    expect(find.text('Welcome back!'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
