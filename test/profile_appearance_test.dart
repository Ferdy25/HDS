import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/providers/database_providers.dart';
import 'package:hds/core/sync/habit_sync_status.dart';
import 'package:hds/features/auth/domain/server_identity.dart';
import 'package:hds/features/auth/presentation/boot_logo.dart';
import 'package:hds/features/auth/presentation/server_identity_view_model.dart';
import 'package:hds/features/profile/data/profile_appearance.dart';
import 'package:hds/features/profile/domain/local_profile.dart';
import 'package:hds/features/profile/presentation/profile_view_model.dart';
import 'package:hds/features/profile/presentation/profile_screen.dart';
import 'package:hds/features/profile/presentation/profile_customization.dart';

import 'journal_studio_test.dart' show isolated;

class _Account extends ServerIdentityViewModel {
  @override
  Future<IdentityState> build() async => const IdentityState(
    account: ServerAccount(
      id: 'id',
      email: 'ada@example.org',
      displayName: 'Ada',
      bio: 'Reader',
    ),
    status: IdentityStatus.verified,
  );
}

class _Guest implements LocalProfileRepository {
  @override
  Future<LocalProfile> read() async => LocalProfile.guest();
  @override
  Future<void> write(LocalProfile profile) async {}
}

void main() {
  test(
    'Photo, banner and color are local to their workspace and can be cleared',
    () async {
      final a = ProfileAppearanceStore(isolated().db);
      final b = ProfileAppearanceStore(isolated().db);
      await a.save(
        ProfileAppearance(
          color: 0xff112233,
          avatar: Uint8List.fromList([1, 2, 3]),
          banner: Uint8List.fromList([4, 5, 6]),
        ),
      );
      final saved = await a.read();
      expect(saved.color, 0xff112233);
      expect(saved.avatar, [1, 2, 3]);
      expect(saved.banner, [4, 5, 6]);
      expect((await b.read()).avatar, isNull);
      await a.save(const ProfileAppearance());
      expect((await a.read()).banner, isNull);
      expect((await a.read()).avatar, isNull);
    },
  );
  testWidgets(
    'Profile groups open and close, and the badge tracks the account',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 800);
      addTearDown(t.view.reset);
      final repo = isolated();
      final status = ValueNotifier('idle');
      addTearDown(status.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            hdsDatabaseProvider.overrideWithValue(repo.db),
            serverIdentityProvider.overrideWith(_Account.new),
            localProfileRepositoryProvider.overrideWithValue(_Guest()),
            habitSyncStatusProvider.overrideWithValue(
              HabitSyncStatus(status, () async {}, () {}),
            ),
            profileAppearanceProvider.overrideWith(
              (ref) async => const ProfileAppearance(),
            ),
          ],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Ada'), findsOneWidget);
      expect(find.text('Sync on'), findsOneWidget);
      status.value = 'authentication_required';
      await t.pumpAndSettle();
      expect(find.text('Sync off'), findsOneWidget);
      await t.tap(find.text('Sync off'));
      await t.pumpAndSettle();
      expect(find.text('Synchronization'), findsOneWidget);
      Navigator.pop(t.element(find.text('Synchronization')));
      await t.pumpAndSettle();
      for (final pair in [
        ('Account & data', 'Data & Synchronization'),
        ('Discipline controls', 'App Lock'),
        ('About', 'About HDS'),
      ]) {
        expect(find.text(pair.$2), findsNothing);
        await t.ensureVisible(find.text(pair.$1));
        await t.tap(find.text(pair.$1));
        await t.pumpAndSettle();
        expect(find.text(pair.$2), findsOneWidget);
        await t.tap(find.text(pair.$1));
        await t.pumpAndSettle();
        expect(find.text(pair.$2), findsNothing);
      }
      await t.ensureVisible(find.text('Edit profile'));
      await t.tap(find.text('Edit profile'));
      await t.pumpAndSettle();
      expect(find.byType(ProfileEditor), findsOneWidget);
      await t.tap(find.byTooltip('Ocean'));
      await t.pumpAndSettle();
      expect(
        t.widget<ProfileBanner>(find.byType(ProfileBanner).last).look.color,
        profileColors['Ocean'],
      );
      await t.tap(find.byTooltip('Cancel'));
      await t.pumpAndSettle();
      expect(
        t.widget<ProfileBanner>(find.byType(ProfileBanner)).look.color,
        profileColors['Amber'],
      );
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Edit a profile on a small phone with the keyboard open', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.reset);
    ProfileDraft? draft;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  draft = await showModalBottomSheet<ProfileDraft>(
                    isScrollControlled: true,
                    context: context,
                    builder: (_) => ProfileEditor(
                      profile: LocalProfile.guest(),
                      look: const ProfileAppearance(),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Indigo'));
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 290);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, 'Reader');
    await t.ensureVisible(find.text('Save'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(draft?.profile.name, 'Reader');
    expect(draft?.look.color, profileColors['Indigo']);
    expect(t.takeException(), isNull);
  });
  testWidgets('Launch respects reduced motion', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: HdsBootLogo(),
        ),
      ),
    );
    expect(find.byType(HdsMark), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(HdsBootLogo),
        matching: find.byType(TweenAnimationBuilder<double>),
      ),
      findsNothing,
    );
    await t.pumpWidget(const MaterialApp(home: HdsBootLogo()));
    expect(
      find.descendant(
        of: find.byType(HdsBootLogo),
        matching: find.byType(TweenAnimationBuilder<double>),
      ),
      findsOneWidget,
    );
    await t.pumpAndSettle();
  });
}
