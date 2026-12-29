import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/journal/presentation/creative_editor.dart';
import 'package:hds/features/journal/presentation/creative_view_model.dart';

import 'journal_studio_test.dart' show example, isolated;

void main() {
  for (final screen in [
    const Size(360, 740),
    const Size(790, 660),
    const Size(1220, 710),
  ]) {
    testWidgets(
      'Page picker, reading mode and adding pages work at ${screen.width} dp',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = screen;
        addTearDown(t.view.reset);
        final original = example();
        final doc = original.withData({
          ...original.data,
          'pages': [newJournalPage(), newJournalPage()],
        });
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              creativeRepositoryProvider.overrideWithValue(isolated()),
            ],
            child: MaterialApp(
              home: CreativeEditorScreen(document: doc, initialPage: 1),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> press(String label) async {
          final f = find.byTooltip(label);
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          expect(f.hitTestable(), findsOneWidget, reason: label);
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await press('Switch to book');
        expect(find.text('2 / 2'), findsOneWidget);
        expect(t.widget<PageView>(find.byType(PageView)).controller!.page, 1);
        await press('Add page');
        expect(find.text('Create page'), findsOneWidget);
        final create = find.text('Create new page');
        await t.ensureVisible(create);
        await t.pumpAndSettle();
        await t.tap(create);
        await t.pumpAndSettle();
        expect(find.text('3 / 3'), findsOneWidget);
        expect(find.byTooltip('Switch to vertical'), findsOneWidget);
        await press('Previous page');
        expect(find.text('2 / 3'), findsOneWidget);
        await press('Switch to vertical');
        expect(t.widget<PageView>(find.byType(PageView)).controller!.page, 1);
        final view = find.byType(PageView);
        await t.drag(view, Offset(0, -t.getSize(view).height * .71));
        await t.pumpAndSettle();
        expect(find.text('3 / 3'), findsOneWidget);
        await press('Tools');
        expect(find.text('Laser Pointer'), findsOneWidget);
        await t.ensureVisible(find.text('Fit page'));
        await t.pumpAndSettle();
        await t.tap(find.text('Fit page'));
        await t.pumpAndSettle();
        await press('All pages');
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(milliseconds: 10));
      },
    );
  }
  for (final mode in ['Vertical', 'Book']) {
    testWidgets(
      '$mode keeps page two when choosing Type, opening the keyboard and editing',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        final doc = example().withData({
          'title': 'test',
          'pages': [newJournalPage(), newJournalPage(), newJournalPage()],
          'layout': mode,
        });
        final repo = isolated();
        await t.pumpWidget(
          ProviderScope(
            overrides: [creativeRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(home: CreativeEditorScreen(document: doc)),
          ),
        );
        await t.pumpAndSettle();
        final container = ProviderScope.containerOf(
          t.element(find.byType(CreativeEditorScreen)),
        );
        if (mode == 'Book') {
          final edge = find.byKey(const ValueKey('edge-true-true'));
          expect(t.getSize(edge).width, greaterThanOrEqualTo(48));
          final page = find.byType(PageView);
          await t.drag(page, const Offset(-5, 80));
          await t.pumpAndSettle();
          expect(find.text('1 / 3'), findsOneWidget);
          await t.drag(page, const Offset(-55, 4));
          await t.pumpAndSettle();
          expect(find.text('2 / 3'), findsOneWidget);
          await t.drag(page, const Offset(55, 4));
          await t.pumpAndSettle();
          expect(find.text('1 / 3'), findsOneWidget);
          await t.drag(edge, const Offset(-90, -12));
        } else {
          await t.tap(find.byTooltip('Next page'));
        }
        await t.pumpAndSettle();
        expect(find.text('2 / 3'), findsOneWidget);
        await t.tap(find.text('Type'));
        await t.pumpAndSettle();
        double? active() =>
            t.widget<PageView>(find.byType(PageView)).controller!.page;
        expect(active(), closeTo(1, .01));
        await t.tapAt(t.getCenter(find.byType(PageView)));
        await t.pumpAndSettle();
        t.view.viewInsets = const FakeViewPadding(bottom: 310);
        await t.pumpAndSettle();
        expect(active(), closeTo(1, .01));
        await t.enterText(find.byType(EditableText).last, 'page two');
        await t.pump();
        final pages = container
            .read(creativeEditorProvider(doc))
            .document
            .pages;
        expect(pages[0]['elements'], isEmpty);
        expect((pages[1]['elements'] as List).single['text'], 'page two');
        t.view.resetViewInsets();
        await t.pumpAndSettle();
        expect(active(), closeTo(1, .01));
        await t.ensureVisible(find.byTooltip('Done'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Done'));
        await t.pumpAndSettle();
        await t.ensureVisible(find.byTooltip('Style'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Style'));
        await t.pumpAndSettle();
        for (final label in [
          'Element style',
          'Font size',
          'Letter spacing',
          'Line spacing',
        ]) {
          final text = t.element(find.textContaining(label));
          final ink = DefaultTextStyle.of(text).style.color!;
          expect(ink.computeLuminance(), greaterThan(.6));
        }
        expect(find.text('bold'), findsNothing);
        expect(find.text('italic'), findsNothing);
        expect(find.text('Left'), findsNothing);
        final line = find.byKey(const ValueKey('number-Line spacing'));
        await t.enterText(line, '1.45');
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Apply'));
        await t.pumpAndSettle();
        await t.tap(find.text('Apply'));
        await t.pumpAndSettle();
        expect(active(), closeTo(1, .01));
        final saved = container.read(creativeEditorProvider(doc)).document;
        expect((saved.pages[1]['elements'] as List).single['lineHeight'], 1.45);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(milliseconds: 10));
      },
    );
  }
}
