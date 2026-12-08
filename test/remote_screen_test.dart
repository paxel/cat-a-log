import 'dart:io';

import 'package:catalog_core/catalog_core.dart';
import 'package:catlog/l10n/app_localizations.dart';
import 'package:catlog/src/notes.dart';
import 'package:catlog/src/screens/remote_screen.dart';
import 'package:catlog/src/sync/sync_watch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'notes_helper.dart';

/// Remote: sync through a shared folder.
void main() {
  setUpAll(useSystemSqlite);

  late Directory dir;
  late CatalogStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('catlog-remote');
    store = CatalogStore.inMemory()..author = 'test';
    store.createCat('Miezi');
  });

  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: RemoteScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> syncNow(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.tap(find.text('Sync folder now'));
      for (var i = 0; i < 100 && NoteQueue.instance.notes.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
  }

  testWidgets('without a folder nothing can be synced', (tester) async {
    await pump(tester);
    expect(find.text('No folder chosen yet'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Sync folder now'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
    expect(find.text('Tell me when changes wait in the folder'), findsNothing);
  });

  testWidgets('the folder of the other catalogs is one tap away, and '
      'watched from then on', (tester) async {
    store.setLocalSetting('syncFolderLast', dir.path);
    await pump(tester);
    await tester.tap(find.text('Use the same folder as the other catalogs'));
    await tester.pumpAndSettle();

    expect(store.localSetting('syncFolder'), dir.path);
    expect(find.text(dir.path), findsOneWidget);
    expect(syncWatchOn(store), isTrue);

    await tester.tap(find.text('Merge them on their own'));
    await tester.pumpAndSettle();
    expect(store.localSetting(syncAutoKey), '1');
    await tester.tap(find.text('Tell me when changes wait in the folder'));
    await tester.pumpAndSettle();
    expect(store.localSetting(syncWatchKey), '0');
    expect(find.text('Merge them on their own'), findsNothing);

    await tester.tap(find.text('Share private data'));
    await tester.pumpAndSettle();
    expect(store.localSetting(syncPrivateKey), '1');
  });

  testWidgets('a sync writes this catalog into the folder', (tester) async {
    store.setLocalSetting('syncFolder', dir.path);
    await pump(tester);
    await syncNow(tester);

    expect(notesSaid(), isNotEmpty);
    expect(dir.listSync(recursive: true).whereType<File>(), isNotEmpty);
  });

  testWidgets('a folder that is gone says so', (tester) async {
    store.setLocalSetting('syncFolder', '${dir.path}/gone/away');
    File('${dir.path}/gone').writeAsStringSync('not a folder');
    await pump(tester);
    await syncNow(tester);

    expect(notesSaid().join(), contains('folder'));
  });
}
