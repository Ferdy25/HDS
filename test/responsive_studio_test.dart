import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/compact_payload.dart';
import 'package:hds/core/database/habit_store_persistence.dart';
import 'package:hds/core/providers/database_providers.dart';
import 'package:hds/features/accountability/presentation/viewmodels/accountability_viewmodel.dart';
import 'package:hds/features/auth/presentation/active_workspace_identity.dart';
import 'package:hds/features/date_context/data/date_context_store.dart';
import 'package:hds/features/habits/data/habit_store.dart';
import 'package:hds/features/home/presentation/home_screen.dart';
import 'package:hds/features/home/presentation/widgets/recommendation_section.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/journal/presentation/creative_editor.dart';
import 'package:hds/features/journal/presentation/journal_import.dart';
import 'package:image/image.dart' as im;

import 'journal_studio_test.dart' show example, isolated;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'legacy and compact storage round-trip with unchanged sync data',
    () async {
      const short = '{"v":1}';
      expect(unpackHabit(short), short);
      expect(packHabit(short), short);
      final data = {
        'body': 'Test 🧭\n' * 900,
        'pages': List.generate(50, (i) => {'id': 'page-$i', 'text': 'Hello'}),
      };
      final raw = jsonEncode(data);
      final encoded = packHabit(raw);
      expect(encoded.length, lessThan(raw.length));
      expect(unpackHabit(encoded), raw);
      final key = await AesGcm.with256bits().newSecretKey();
      final cipher = JournalCipher(key);
      final sealed = await cipher.seal('hds-note-demo', data);
      expect(sealed.length, lessThan(raw.length));
      expect(await cipher.open('hds-note-demo', sealed), data);
      final box = await AesGcm.with256bits().encrypt(
        utf8.encode(raw),
        secretKey: key,
        aad: utf8.encode('old'),
      );
      final legacy = jsonEncode({
        'format': 'hds-journal-aesgcm-v1',
        'cipher': base64Encode(box.cipherText),
        'nonce': base64Encode(box.nonce),
        'mac': base64Encode(box.mac.bytes),
      });
      expect(await cipher.open('old', legacy), data);
    },
  );
  test(
    'changing one encrypted note keeps other rows cached and drops deletions',
    () async {
      final repo = isolated();
      final one = CreativeDocument.create(
        note: true,
        title: 'A',
        color: 0xff123456,
      );
      final two = CreativeDocument.create(
        note: true,
        title: 'B',
        color: 0xff123456,
      );
      await repo.save(one);
      await repo.save(two);
      final stream = repo.watch().asBroadcastStream();
      final before = await stream.first;
      final next = stream.firstWhere(
        (rows) => rows.any((v) => v.title == 'Updated'),
      );
      await repo.save(one.withData({...one.data, 'title': 'Updated'}));
      final after = await next;
      expect(
        after.singleWhere((v) => v.id == two.id),
        same(before.singleWhere((v) => v.id == two.id)),
      );
      final removed = stream.firstWhere((rows) => rows.length == 1);
      await repo.delete(two.id);
      expect((await removed).single.id, one.id);
    },
  );
  test('new photo is smaller and a tiny file stays byte-identical', () async {
    final frame = im.Image(width: 1100, height: 420);
    for (int y = 0; y < frame.height; y++) {
      for (int x = 0; x < frame.width; x++) {
        frame.setPixelRgb(
          x,
          y,
          (x + y) % 256,
          (x * 3 + y * 7) % 256,
          (x * 2 + y) % 256,
        );
      }
    }
    final source = im.encodeJpg(frame, quality: 100);
    final output = await prepareImage(source);
    expect(output.length, lessThan(source.length));
    expect(im.decodeJpg(output)?.width, frame.width);
    final small = Uint8List.fromList([1, 2, 3]);
    expect(await prepareImage(small), same(small));
  });
  testWidgets('Home adapts to tablet and restores phone order', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1189, 660);
    addTearDown(t.view.reset);
    final repo = isolated();
    final store = HabitStore(seed: false);
    final dates = DateContextStore();
    addTearDown(store.dispose);
    addTearDown(dates.dispose);
    final adapter = (await t.runAsync(
      () => HabitStorePersistence.attach(db: repo.db, store: store),
    ))!;
    addTearDown(adapter.shutdown);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          hdsDatabaseProvider.overrideWithValue(repo.db),
          workspaceDateProvider.overrideWithValue(dates),
          creativeRepositoryProvider.overrideWithValue(repo),
          activeWorkspaceIdentityProvider.overrideWithValue(
            const WorkspaceIdentity.guest(),
          ),
          habitStorePersistenceProvider.overrideWithValue(adapter),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await t.pump();
    void checkOrder() {
      expect(find.byKey(const ValueKey('home-columns')), findsNothing);
      expect(
        t.getBottomLeft(find.byType(RecommendationSection)).dy,
        lessThan(t.getTopLeft(find.text('Archived Habits')).dy),
      );
    }

    expect(find.byKey(const ValueKey('home-columns')), findsOneWidget);
    expect(
      t.getBottomLeft(find.byType(RecommendationSection)).dy,
      lessThanOrEqualTo(
        t.getTopLeft(find.byKey(const ValueKey('home-columns'))).dy,
      ),
    );
    t.view.physicalSize = const Size(390, 840);
    await t.pumpAndSettle();
    checkOrder();
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 10));
  });
  for (final layout in ['Vertical', 'Book', 'Infinite']) {
    testWidgets(
      'Two fingers zoom on $layout while drawing without leaving ink',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1024, 720);
        addTearDown(t.view.reset);
        final original = example();
        final page = newJournalPage()..['infinite'] = layout == 'Infinite';
        final doc = original.withData({
          ...original.data,
          'pages': [page, newJournalPage()],
          'layout': layout,
        });
        final repo = isolated();
        await t.pumpWidget(
          ProviderScope(
            overrides: [creativeRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(home: CreativeEditorScreen(document: doc)),
          ),
        );
        await t.pumpAndSettle();
        final toolbar = find.byKey(const ValueKey('journal-toolbar'));
        expect(toolbar, findsOneWidget);
        expect(find.byTooltip('Tools'), findsOneWidget);
        expect(find.text('Quick Note'), findsNothing);
        await t.tap(find.text('Draw'));
        await t.pumpAndSettle();
        expect(toolbar, findsOneWidget);
        final c = t.getCenter(find.byType(PageView));
        final a = await t.startGesture(c - const Offset(40, 0));
        final b = await t.startGesture(c + const Offset(40, 0));
        await t.pump();
        await a.moveBy(const Offset(-40, 0));
        await b.moveBy(const Offset(40, 0));
        await t.pump();
        expect(find.text('200%'), findsOneWidget);
        await a.moveBy(const Offset(40, 0));
        await b.moveBy(const Offset(-40, 0));
        await a.up();
        await b.up();
        await t.pumpAndSettle();
        expect(find.text('200%'), findsNothing);
        expect(
          t
              .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo))
              .onPressed,
          isNull,
        );
        if (layout != 'Infinite') expect(find.text('1 / 2'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(milliseconds: 10));
      },
    );
  }

  testWidgets(
    'A pinch in Type mode writes nothing and does not select another page',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final doc = example().withData({
        'layout': 'Vertical',
        'title': 'Demo',
        'pages': [newJournalPage(), newJournalPage()],
      });
      await t.pumpWidget(
        ProviderScope(
          overrides: [creativeRepositoryProvider.overrideWithValue(isolated())],
          child: MaterialApp(home: CreativeEditorScreen(document: doc)),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Type'));
      await t.pumpAndSettle();
      final c = t.getCenter(find.byType(PageView));
      final a = await t.startGesture(c - const Offset(32, 0));
      final b = await t.startGesture(c + const Offset(32, 0));
      await a.moveBy(const Offset(-32, 0));
      await b.moveBy(const Offset(32, 0));
      await t.pump();
      await b.up();
      await a.up();
      await t.pumpAndSettle();
      expect(find.text('200%'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      await t.tap(find.text('200%'));
      await t.pumpAndSettle();
      expect(find.text('200%'), findsNothing);
      expect(find.text('1 / 2'), findsOneWidget);
      t.view.physicalSize = const Size(1189, 661);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('journal-toolbar')), findsOneWidget);
      await t.tap(find.byTooltip('Search pages'));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await t.tap(find.text('Page 2'));
      await t.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Swipe recommendation in both directions at 320 dp with large text',
    (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                textScaler: TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: RecommendationSection(),
            ),
          ),
        ),
      );
      expect(find.text('01 / 12'), findsOneWidget);
      await t.drag(find.byType(RecommendationSection), const Offset(-90, 0));
      await t.pumpAndSettle();
      expect(find.text('02 / 12'), findsOneWidget);
      await t.drag(find.byType(RecommendationSection), const Offset(90, 0));
      await t.pumpAndSettle();
      expect(find.text('01 / 12'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
