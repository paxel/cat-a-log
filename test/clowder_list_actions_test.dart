import 'package:catalog_core/catalog_core.dart';
import 'package:catlog/l10n/app_localizations.dart';
import 'package:catlog/src/screens/about_screen.dart';
import 'package:catlog/src/screens/agenda_screen.dart';
import 'package:catlog/src/screens/clowder_list_screen.dart';
import 'package:catlog/src/screens/duplicates_screen.dart';
import 'package:catlog/src/screens/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The home list: what its menu opens, the long-press menu of a
/// clowder, the table sorted by count and by a field, and the agenda
/// that opens by itself.
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore store;
  late String hof;

  setUp(() {
    agendaAutoOpened = false;
    store = CatalogStore.inMemory()..author = 'test';
    hof = store.createClowder('Hof');
    store.append(hof, Keys.userField('status'), 'barn');
    final adopter = store.createClowder('Adopter');
    store.append(adopter, Keys.userField('status'), 'forever-home');
    store.createCat('Miezi', clowderId: hof);
    store.createCat('Mohrle', clowderId: hof);
    store.createCat('Foundling');
  });

  tearDown(() => store.close());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ClowderListScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openFromMenu(WidgetTester tester, String label) async {
    final inBar = find.byTooltip(label);
    if (inBar.evaluate().isEmpty) {
      await tester.tap(find.byType(PopupMenuButton<int>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
    } else {
      await tester.tap(inBar.first);
    }
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.pageBack();
    await tester.pumpAndSettle();
  }

  testWidgets('the menu opens settings, duplicates and about', (tester) async {
    await pump(tester);

    await openFromMenu(tester, 'Settings');
    expect(find.byType(SettingsScreen), findsOneWidget);
    await back(tester);

    await openFromMenu(tester, 'Find duplicates');
    expect(find.byType(DuplicatesScreen), findsOneWidget);
    await back(tester);

    await openFromMenu(tester, 'About & feedback');
    expect(find.byType(AboutScreen), findsOneWidget);
    await back(tester);
    expect(find.text('Hof'), findsOneWidget);
  });

  testWidgets('a long-press hides a clowder on this device', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('Adopter'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    await tester.tap(find.text('Hide on this device'));
    await tester.pumpAndSettle();
    expect(
      store.isHidden(
        store.clowders().firstWhere((c) => c.name == 'Adopter').id,
      ),
      isTrue,
    );
  });

  testWidgets('the table sorts by the number of cats and by a field', (
    tester,
  ) async {
    store.setLocalSetting(clowderViewKey, 'table');
    await pump(tester);

    await tester.tap(find.text('Cats').last);
    await tester.pumpAndSettle();
    expect(store.localSetting(clowderSortKey), startsWith('count'));
    // Adopter has no cat, Hof two: fewest first.
    expect(
      tester.getTopLeft(find.text('Adopter')).dy,
      lessThan(tester.getTopLeft(find.text('Hof')).dy),
    );

    await tester.tap(find.text('Type').last);
    await tester.pumpAndSettle();
    expect(
      store.localSetting(clowderSortKey),
      startsWith(Keys.userField('status')),
    );
    // "barn" sorts before "forever-home".
    expect(
      tester.getTopLeft(find.text('Hof')).dy,
      lessThan(tester.getTopLeft(find.text('Adopter')).dy),
    );
  });

  testWidgets('something due within three days opens the agenda once', (
    tester,
  ) async {
    final cat = store.cats().first.id;
    store.append(
      cat,
      Keys.userField('remarks'),
      'deworm',
      date: DateTime.now().add(const Duration(days: 1)),
      reminder: true,
    );
    await pump(tester);
    expect(find.byType(AgendaScreen), findsOneWidget);
    expect(agendaAutoOpened, isTrue);
  });
}
