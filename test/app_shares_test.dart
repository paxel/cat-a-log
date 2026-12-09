import 'dart:async';
import 'dart:io';

import 'package:catalog_core/catalog_core.dart';
import 'package:catlog/l10n/app_localizations.dart';
import 'package:catlog/src/axt_files.dart';
import 'package:catlog/src/notes.dart';
import 'package:catlog/src/screens/app_shares_screen.dart';
import 'package:catlog/src/screens/axt_preview_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'notes_helper.dart';

/// Shares with apps and the preview of a received AXT file (cat-1039).
void main() {
  setUpAll(useSystemSqlite);
  setUp(() => NoteQueue.instance.clear());

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  CatalogStore newStore() {
    final store = CatalogStore.inMemory()..author = 'Anna';
    addTearDown(store.close);
    return store;
  }

  testWidgets('an app is shared with, saved and stopped', (tester) async {
    final store = newStore();
    final mimi = store.createCat('Mimi');
    store.rememberApp('ab', 'Vet app');
    await pump(tester, AppSharesScreen(store: store));
    expect(find.text('Vet app'), findsOneWidget);
    expect(find.text('Nothing shared'), findsOneWidget);

    await tester.tap(find.text('Vet app'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mimi'));
    await tester.tap(find.text('Appointments'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.appShare('ab')?.cats, [mimi]);
    expect(store.appShare('ab')?.kinds.appointments, isTrue);
    expect(find.text('1 shared'), findsOneWidget);

    await tester.tap(find.text('Vet app'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Stop sharing'), 200);
    await tester.tap(find.text('Stop sharing'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Stop sharing'));
    await tester.pumpAndSettle();
    expect(store.appShare('ab'), isNull);
  });

  testWidgets('a blocked app is listed and can be unblocked', (tester) async {
    final store = newStore();
    store.blockApp('cd', 'Spam app');
    await pump(tester, AppSharesScreen(store: store));
    expect(find.text('Blocked apps'), findsOneWidget);
    await tester.tap(find.text('Spam app'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unblock'));
    await tester.pumpAndSettle();
    expect(store.isAppBlocked('cd'), isFalse);
  });

  testWidgets('without apps the page says how one comes', (tester) async {
    final store = newStore();
    await pump(tester, AppSharesScreen(store: store));
    expect(find.textContaining('No app yet'), findsOneWidget);
  });

  testWidgets('the page offers to pair with a computer (cat-1047)', (
    tester,
  ) async {
    final store = newStore();
    await pump(tester, AppSharesScreen(store: store));
    expect(find.text('Pair with a computer'), findsOneWidget);
    expect(
      find.text('Apps then see this phone and the computer as one sender.'),
      findsOneWidget,
    );
  });

  testWidgets('a cat is ticked into an app share from its page', (
    tester,
  ) async {
    final store = newStore();
    final mimi = store.createCat('Mimi');
    store.rememberApp('ab', 'Vet app');
    await pump(tester, CatAppSharesScreen(store: store, catId: mimi));
    expect(find.text('AXT file for any app'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(store.appShare('ab')?.cats, [mimi]);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(store.appShare('ab')?.cats, isEmpty);

    await tester.tap(find.text('Vet app'));
    await tester.pumpAndSettle();
    expect(find.text('What goes along'), findsOneWidget);
  });

  Future<ReceivePlan> planFrom(
    WidgetTester tester,
    CatalogStore keeper, {
    String? home,
  }) async {
    final plan = await tester.runAsync(() async {
      final sender = CatalogStore.inMemory()..author = 'Vet';
      try {
        final mimi = sender.createCat(
          'Mimi',
          clowderId: home == null ? null : sender.createClowder(home),
        );
        sender.append(mimi, 'f:weight', '3200', date: DateTime(2026, 9, 1));
        final node = await openAxtNode(keeper);
        final hex = node.publicKey
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        final written = await writeShareFile(
          sender,
          await openAxtNode(sender),
          AppShare(
            receiver: hex,
            appName: 'Keeper',
            cats: [mimi],
            kinds: const ShareKinds(measurements: true),
          ),
          today: DateTime(2026, 12, 7),
        );
        return await planReceive(
          keeper,
          node,
          await node.inspect(written.file),
        );
      } finally {
        sender.close();
      }
    });
    if (plan == null) throw StateError('no plan');
    return plan;
  }

  testWidgets('the preview shows a first contact and takes choices', (
    tester,
  ) async {
    final keeper = newStore();
    final own = keeper.createCat('Minka');
    final plan = await planFrom(tester, keeper);
    bool? taken;
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            taken = await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => AxtPreviewScreen(store: keeper, plan: plan),
              ),
            );
          },
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('never sent you a file'), findsOneWidget);
    expect(find.text('New cat'), findsOneWidget);
    expect(find.text('Measured values'), findsOneWidget);

    await tester.tap(find.text('Mimi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Minka').last);
    await tester.pumpAndSettle();
    expect(plan.petChoice.values.single, own);
    expect(find.text('Updates Minka'), findsOneWidget);

    await tester.tap(find.textContaining('3200').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave out').last);
    await tester.pumpAndSettle();
    expect(plan.fieldChoice.values.single, isNull);

    await tester.tap(find.text('Accept and take'));
    await tester.pumpAndSettle();
    expect(taken, isTrue);
  });

  testWidgets('the preview lists a received home and takes a choice', (
    tester,
  ) async {
    final keeper = newStore();
    final own = keeper.createClowder('Shelter');
    final plan = await planFrom(tester, keeper, home: 'Foster home Weber');
    await pump(tester, AxtPreviewScreen(store: keeper, plan: plan));
    expect(find.text('Clowders'), findsOneWidget);
    expect(find.text('New clowder'), findsOneWidget);

    await tester.tap(find.text('Foster home Weber'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shelter').last);
    await tester.pumpAndSettle();
    expect(plan.placeChoice.values.single, own);
    expect(find.text('Updates Shelter'), findsOneWidget);
  });

  testWidgets('blocking from the preview drops the app', (tester) async {
    final keeper = newStore();
    final plan = await planFrom(tester, keeper);
    await pump(tester, AxtPreviewScreen(store: keeper, plan: plan));
    await tester.scrollUntilVisible(find.text('Block this app'), 200);
    await tester.tap(find.text('Block this app'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Block this app'));
    await tester.pumpAndSettle();
    expect(keeper.isAppBlocked(plan.preview.sender), isTrue);
  });

  testWidgets('a file that is not AXT says so', (tester) async {
    final store = newStore();
    late BuildContext ctx;
    await pump(
      tester,
      Builder(
        builder: (context) {
          ctx = context;
          return const SizedBox();
        },
      ),
    );
    await tester.runAsync(
      () => openAxtFile(ctx, store, Uint8List.fromList([1, 2, 3])),
    );
    expect(notesSaid(), contains('This is not an AXT file, or it is damaged.'));
  });

  /// An AXT file from a vet app with Mimi in it, for [keeper].
  Future<Uint8List> fileFor(WidgetTester tester, CatalogStore keeper) async {
    final file = await tester.runAsync(() async {
      final sender = CatalogStore.inMemory()..author = 'Vet';
      try {
        final mimi = sender.createCat('Mimi');
        sender.append(mimi, 'f:weight', '3200', date: DateTime(2026, 9, 1));
        final node = await openAxtNode(keeper);
        final hex = node.publicKey
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        return (await writeShareFile(
          sender,
          await openAxtNode(sender),
          AppShare(
            receiver: hex,
            appName: 'Keeper',
            cats: [mimi],
            kinds: const ShareKinds(measurements: true),
          ),
          today: DateTime(2026, 12, 7),
        )).file;
      } finally {
        sender.close();
      }
    });
    if (file == null) throw StateError('no file');
    return file;
  }

  /// Lets real async work and frames take turns until [done].
  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<BuildContext> host(WidgetTester tester) async {
    late BuildContext ctx;
    await pump(
      tester,
      Builder(
        builder: (context) {
          ctx = context;
          return const SizedBox();
        },
      ),
    );
    return ctx;
  }

  testWidgets('an opened file is taken after the preview, once', (
    tester,
  ) async {
    final keeper = newStore();
    final file = await fileFor(tester, keeper);
    final ctx = await host(tester);

    var done = false;
    unawaited(openAxtFile(ctx, keeper, file).then((_) => done = true));
    await settle(
      tester,
      () => find.byType(AxtPreviewScreen).evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Accept and take'));
    await settle(tester, () => keeper.cats().isNotEmpty);
    expect(keeper.cats().single.name, 'Mimi');
    // The summary of what came; back from it the open is over.
    Navigator.of(ctx).pop();
    await settle(tester, () => done);
    expect(done, isTrue);

    // The same file again brings nothing new.
    done = false;
    unawaited(openAxtFile(ctx, keeper, file).then((_) => done = true));
    await settle(
      tester,
      () => find.byType(AxtPreviewScreen).evaluate().isNotEmpty,
    );
    // A known app asks no more.
    await tester.tap(find.text('Take'));
    await settle(tester, () => done);
    expect(notesSaid(), contains('Nothing new from cat(a)log.'));
  });

  testWidgets('a file of a blocked app is refused at once', (tester) async {
    final keeper = newStore();
    final file = await fileFor(tester, keeper);
    final preview = await tester.runAsync(
      () async => (await openAxtNode(keeper)).inspect(file),
    );
    keeper.blockApp(preview?.sender ?? '', 'Vet');
    final ctx = await host(tester);
    await tester.runAsync(() => openAxtFile(ctx, keeper, file));
    expect(notesSaid().join(), contains('are blocked'));
    expect(find.byType(AxtPreviewScreen), findsNothing);
  });

  testWidgets('a path that cannot be read says the file is no AXT file', (
    tester,
  ) async {
    final store = newStore();
    final ctx = await host(tester);
    await tester.runAsync(
      () => openAxtPath(ctx, store, '/nonexistent/file.axt'),
    );
    expect(notesSaid(), contains('This is not an AXT file, or it is damaged.'));
  });

  testWidgets('an export and a share file go to the share sheet', (
    tester,
  ) async {
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    final sent = <Object?>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(share, (call) async {
      sent.add(call.arguments);
      return 'dev.fluttercommunity.plus/share/success';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(share, null));
    final store = newStore();
    final mimi = store.createCat('Mimi');
    final vet = newStore();
    final receiver = await tester.runAsync(
      () async =>
          (await openAxtNode(vet)).publicKey
              .map((b) => b.toRadixString(16).padLeft(2, '0'))
              .join(),
    );
    final ctx = await host(tester);

    await tester.runAsync(() => exportAxtFile(ctx, store, [mimi]));
    await tester.runAsync(
      () => sendShareFile(
        ctx,
        store,
        AppShare(
          receiver: receiver ?? '',
          appName: 'Vet app',
          cats: [mimi],
          kinds: const ShareKinds(),
        ),
      ),
    );
    expect(notesSaid(), isEmpty);
    expect(sent, hasLength(2));
    expect('${sent.first}', contains('.axt'));
  });

  test('an AXT file is known by its first bytes', () {
    final dir = Directory.systemTemp.createTempSync('axt-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final axt = File('${dir.path}/a')
      ..writeAsBytesSync([0x4f, 0x62, 0x6a, 1, 0]);
    final zip = File('${dir.path}/b')..writeAsBytesSync([0x50, 0x4b, 3, 4]);
    expect(looksLikeAxt(axt.path), isTrue);
    expect(looksLikeAxt(zip.path), isFalse);
    expect(looksLikeAxt('${dir.path}/missing'), isFalse);
  });
}
