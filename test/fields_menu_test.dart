import 'package:catalog_core/catalog_core.dart';
import 'package:catlog/l10n/app_localizations.dart';
import 'package:catlog/src/screens/fields_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The menu on each row of the Fields page.
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore store;
  late String diet;

  setUp(() {
    store = CatalogStore.inMemory()..author = 'test';
    store.defineField(
      'Diet',
      FieldType.choice,
      scope: FieldScope.cat,
      options: const ['wet', 'dry'],
    );
    diet = store.fieldDefs().firstWhere((d) => d.slug == 'diet').id;
  });

  tearDown(() => store.close());

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(600, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: FieldsScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String item) async {
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Diet'),
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  testWidgets('a field is marked private and back', (tester) async {
    await pump(tester);
    await choose(tester, 'Mark as private');
    expect(store.isPrivate(diet), isTrue);
    await choose(tester, 'Remove private mark');
    expect(store.isPrivate(diet), isFalse);
  });

  testWidgets('a field is hidden on this device', (tester) async {
    await pump(tester);
    await choose(tester, 'Hide on this device');
    expect(store.isHidden(diet), isTrue);
  });

  testWidgets('the options of a choice field are edited one per line', (
    tester,
  ) async {
    await pump(tester);
    await choose(tester, 'Edit options…');
    await tester.enterText(find.byType(TextField), 'wet\n dry \n\nraw');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.fieldDefs().firstWhere((d) => d.slug == 'diet').options, [
      'wet',
      'dry',
      'raw',
    ]);
    expect(find.textContaining('wet, dry, raw'), findsOneWidget);
  });
}
