import 'package:catalog_core/catalog_core.dart';
import 'package:catlog/l10n/app_localizations.dart';
import 'package:catlog/src/screens/messenger_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Messenger: the whole catalog as one file for any app that moves
/// files.
void main() {
  setUpAll(useSystemSqlite);

  const share = MethodChannel('dev.fluttercommunity.plus/share');
  late CatalogStore store;
  late List<Map<Object?, Object?>> shared;

  setUp(() {
    store = CatalogStore.inMemory()..author = 'test';
    store.createCat('Miezi');
    shared = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(share, (call) async {
          shared.add(call.arguments as Map<Object?, Object?>);
          return 'dev.fluttercommunity.plus/share/success';
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(share, null);
    store.close();
  });

  testWidgets('the catalog goes out as one .catsync file', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MessengerScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Share private data'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );

    await tester.runAsync(() async {
      await tester.tap(find.byIcon(Icons.ios_share));
      for (var i = 0; i < 100 && shared.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(shared, hasLength(1));
    expect('${shared.single['paths']}', contains('.catsync'));
  });
}
