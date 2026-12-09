import 'dart:io';

import 'package:catalog_core/catalog_core.dart';
import 'package:catlog/l10n/app_localizations.dart';
import 'package:catlog/src/screens/card_screen.dart';
import 'package:catlog/src/screens/clowder_card_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// A Cat's and a Clowder's Card: facts and codes on one sheet, shared
/// as an image or a PDF.
void main() {
  setUpAll(useSystemSqlite);

  late Directory dir;
  late CatalogStore store;
  late String home;
  late List<String> calls;

  const printing = MethodChannel('net.nfet.printing');
  const share = MethodChannel('dev.fluttercommunity.plus/share');
  const paths = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() {
    dir = Directory.systemTemp.createTempSync('catlog-clowder-card');
    store = CatalogStore.open('${dir.path}/catlog.db')..author = 'test';
    home = store.createClowder('Foster home Weber');
    store.append(home, 'f:address', 'Lindenweg 3');
    store.append(home, 'f:responsible', 'Eva Weber');
    store.append(home, 'f:position', '52.52,13.405');
    final mimi = store.createCat('Mimi', clowderId: home);
    store.addImage(
      mimi,
      CatalogStore.compressImage(
        Uint8List.fromList(img.encodeJpg(img.Image(width: 300, height: 200))),
      ),
    );
    final mascot = store.createCat('Moritz', clowderId: home);
    store.defineField('Mascot', FieldType.cat, scope: FieldScope.clowder);
    store.append(home, 'f:mascot', mascot);
    store.defineField(
      'Licence',
      FieldType.id,
      scope: FieldScope.clowder,
      idDisplay: IdDisplay.qr,
    );
    store.append(home, 'f:licence', 'L-2026-17');
    store.defineField(
      'Register',
      FieldType.id,
      scope: FieldScope.clowder,
      idDisplay: IdDisplay.barcode,
    );
    store.append(home, 'f:register', '276098102345678');
    store.defineField(
      'Old register',
      FieldType.id,
      scope: FieldScope.clowder,
      idDisplay: IdDisplay.barcode,
    );
    store.append(home, 'f:old-register', 'ÄÖÜ 1234');

    calls = [];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(printing, (call) async {
      calls.add(call.method);
      return call.method == 'sharePdf' ? 1 : null;
    });
    messenger.setMockMethodCallHandler(paths, (call) async => dir.path);
    messenger.setMockMethodCallHandler(share, (call) async {
      calls.add(call.method);
      return 'dev.fluttercommunity.plus/share/unavailable';
    });
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(printing, null);
    messenger.setMockMethodCallHandler(share, null);
    messenger.setMockMethodCallHandler(paths, null);
    store.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> pump(WidgetTester tester, [Widget? screen]) async {
    tester.view.physicalSize = const Size(600, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen ?? ClowderCardScreen(store: store, clowderId: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the card shows the cats, the facts and the codes', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Card — Foster home Weber'), findsOneWidget);
    expect(find.text('Mimi'), findsOneWidget);
    expect(find.text('Lindenweg 3'), findsOneWidget);
    expect(find.text('Eva Weber'), findsOneWidget);
    // A linked cat prints by name.
    expect(find.text('Moritz'), findsWidgets);
    // A QR shows a caption; a value Code128 cannot carry prints as text.
    expect(find.text('Licence: L-2026-17'), findsOneWidget);
    expect(find.text('Old register: ÄÖÜ 1234'), findsOneWidget);
    // The position stays off a shared card until it is picked.
    expect(find.textContaining('Location:'), findsNothing);
  });

  testWidgets('a picked position shows as a Plus Code and is remembered', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('On the card'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Location'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Location: 9F4MG'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Cats'));
    await tester.pumpAndSettle();
    expect(find.text('Mimi'), findsNothing);
    expect(store.localSetting('clowderCardFields'), contains('f:position'));
    expect(store.localSetting('clowderCardFields'), isNot(contains(r'$cats')));
  });

  Future<void> shareBoth(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Share as image'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
    expect(calls, contains('share'));

    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Share as PDF'));
      for (var i = 0; i < 100 && !calls.contains('sharePdf'); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    await tester.pumpAndSettle();
    expect(calls, contains('sharePdf'));
    expect(tester.takeException(), isNull);
  }

  testWidgets('the clowder card goes out as an image and as a PDF', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('On the card'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Location'));
    await tester.pumpAndSettle();
    await shareBoth(tester);
  });

  testWidgets('the cat card shows its codes and goes out as image and PDF', (
    tester,
  ) async {
    final mimi = store.cats().firstWhere((c) => c.name == 'Mimi').id;
    store.append(mimi, 'f:position', '52.52,13.405');
    store.defineField(
      'Tasso',
      FieldType.id,
      scope: FieldScope.cat,
      idDisplay: IdDisplay.qr,
    );
    store.append(mimi, 'f:tasso', 'S2983764');
    store.append(mimi, Keys.userField('chipid'), '276098102345678');
    await pump(tester, CardScreen(store: store, catId: mimi));
    await tester.tap(find.text('On the card'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Location'));
    await tester.pumpAndSettle();

    expect(find.text('Tasso: S2983764'), findsOneWidget);
    expect(find.textContaining('Location: 9F4MG'), findsOneWidget);
    await shareBoth(tester);
  });
}
