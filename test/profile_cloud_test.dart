import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:hds/features/auth/presentation/feature_permissions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/database/workspace_key.dart';
import 'package:hds/core/sync/habit_sync_transport.dart';
import 'package:hds/features/profile/data/profile_appearance.dart';
import 'package:hds/features/focus/data/focus_lock_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'A manual focus habit with implicit intervention never asks for App Lock',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await requestHabitFeaturePermissions(
        tester.element(find.byType(SizedBox).last),
        {
          'focusEnabled': true,
          'appLockEnabled': false,
          'antiInterventionEnabled': true,
          'reminderEnabled': false,
        },
      );
      expect(find.text('App Lock permission'), findsNothing);
    },
  );
  late Map<String, dynamic> remote;
  late int revision;
  late bool offline;
  setUp(() {
    remote = {};
    revision = 0;
    offline = false;
  });
  Future<HabitSyncResponse> exchange(
    String access,
    Map<String, dynamic> data,
  ) async {
    expect(access, 'alice-token');
    if (offline) throw StateError('offline');
    final seed = data['seed'] as Map<String, dynamic>,
        edits = data['edits'] as Map<String, dynamic>;
    if (seed.isNotEmpty || edits.isNotEmpty) {
      remote = {...seed, ...remote, ...edits};
      revision++;
    }
    return HabitSyncResponse(200, {
      'revision': revision,
      'appearance': revision == data['revision'] ? null : remote,
    });
  }

  ProfileCloud device({bool guest = false, AppearanceExchange? api}) {
    final db = HdsDatabase.forTesting(
      NativeDatabase.memory(),
      workspaceKey: guest ? guestWorkspaceKey : accountWorkspaceKey('alice'),
    );
    final sync = ProfileCloud(db, () async => 'alice-token', api ?? exchange);
    addTearDown(() async {
      await sync.close();
      await db.close();
    });
    return sync;
  }

  Future<void> legacy(ProfileCloud cloud) async {
    await cloud.store.read();
    await cloud.store.db.customStatement(
      'INSERT INTO profile_appearance(id,color,avatar,banner) VALUES(1,?,?,?)',
      [
        0xff334455,
        Uint8List.fromList([1, 2]),
        Uint8List.fromList([5, 6]),
      ],
    );
  }

  test('Existing web photos migrate, empty phone never clears them, deletion persists', () async {
    final web = device(), phone = device(), older = device();
    await legacy(web);
    await legacy(older);
    expect(await phone.sync(), true);
    expect(await web.sync(), true);
    expect(await phone.sync(), true);
    final look = await phone.store.read();
    expect(look.avatar, [1, 2]);
    expect(look.banner, [5, 6]);
    expect(look.color, 0xff334455);
    await phone.store.save(const ProfileAppearance());
    expect(await phone.sync(), true);
    expect(await older.sync(), true);
    expect(await web.sync(), true);
    expect((await web.store.read()).avatar, isNull);
    expect((await older.store.read()).banner, isNull);
    expect((await older.store.read()).color, const ProfileAppearance().color);
    final clean = revision;
    await web.sync();
    await phone.sync();
    expect(revision, clean);
  });
  test('Different fields merge after offline retry and editor does not replace newer image', () async {
    final a = device(), b = device();
    final original = await b.store.read();
    await a.store.save(ProfileAppearance(avatar: Uint8List.fromList([3])));
    offline = true;
    expect(await a.sync(), false);
    offline = false;
    expect(await a.sync(), true);
    await b.sync();
    await b.store.save(
      const ProfileAppearance(color: 0xff224455),
      original: original,
    );
    await b.sync();
    await a.sync();
    expect((await a.store.read()).color, 0xff224455);
    expect((await b.store.read()).avatar, [3]);
  });
  test('Guest workspace cannot send a profile', () async {
    final guest = device(guest: true);
    await guest.store.save(const ProfileAppearance(color: 0xffabcdef));
    expect(await guest.sync(), false);
    expect(revision, 0);
  });
  test('A local edit made during a pull survives the response', () async {
    final a = device();
    await legacy(a);
    await a.sync();
    late ProfileCloud b;
    bool once = true;
    b = device(
      api: (token, body) async {
        final result = await exchange(token, body);
        if (once) {
          once = false;
          await b.store.save(const ProfileAppearance(color: 0xff121212));
        }
        return result;
      },
    );
    expect(await b.sync(), true);
    expect((await b.store.read()).color, 0xff121212);
    expect((await b.store.read()).avatar, [1, 2]);
  });
  test(
    'Focus banner does not request lock access or modify selected apps',
    () async {
      const channel = MethodChannel('com.hds.app.hds/focus_lock');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'focusBannerReady' ? false : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const platform = FocusLockPlatform(lease: 'active');
      await platform.syncBanner('Read', 500, 100);
      expect(await platform.bannerReady(), false);
      expect(calls.map((c) => c.method), [
        'setFocusBanner',
        'focusBannerReady',
      ]);
      await platform.openBannerSettings();
      await platform.syncBanner('', 0, 0);
      expect(calls.map((c) => c.method), [
        'setFocusBanner',
        'focusBannerReady',
        'focusBannerSettings',
        'setFocusBanner',
      ]);
      expect(calls.first.arguments['workspaceLease'], 'active');
      expect(calls.last.arguments['deadline'], 0);
    },
  );
}
