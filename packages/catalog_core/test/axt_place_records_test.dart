import 'dart:typed_data';

import 'package:catalog_core/catalog_core.dart';
import 'package:test/test.dart';

/// A Clowder as an AXT Place with its responsible person as a Person
/// (cat-1044).
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore sender, keeper;
  late String home, mimi;
  final today = DateTime(2026, 12, 8);

  setUp(() {
    sender = CatalogStore.inMemory()..author = 'Vet';
    keeper = CatalogStore.inMemory()..author = 'Anna';
    home = sender.createClowder('Foster home Weber');
    sender.append(home, 'f:address', 'Lindenweg 3, 12345 Berlin');
    sender.append(home, 'f:responsible', 'Eva Weber');
    sender.append(home, 'f:phone', '+49 30 1234');
    sender.append(home, 'f:email', 'eva@example.org');
    sender.append(home, 'f:remarks', 'Ring twice');
    mimi = sender.createCat('Mimi', clowderId: home);
  });

  tearDown(() {
    sender.close();
    keeper.close();
  });

  Future<Uint8List> export({bool includePrivate = false}) async =>
      (await writeExportFile(sender, await openAxtNode(sender), [mimi],
              kinds: const ShareKinds(),
              includePrivate: includePrivate,
              today: today))
          .file;

  Future<(ReceivePlan, ReceiveResult)> receive(Uint8List file,
      {void Function(ReceivePlan)? choose}) async {
    final node = await openAxtNode(keeper);
    final plan = await planReceive(keeper, node, await node.inspect(file));
    choose?.call(plan);
    final result = await applyReceive(keeper, node, plan, acceptSender: true);
    return (plan, result);
  }

  test('a Clowder goes out as a Place related to its responsible Person', () {
    final place = placeValue(sender, home, includePrivate: false);
    expect(place['name'], 'Foster home Weber');
    expect((place['address'] as Map)['street'], 'Lindenweg 3, 12345 Berlin');
    expect(place['notes'], 'Ring twice');
    // The phone and the email go with the person.
    expect(place['phones'], isEmpty);
    expect(place['emails'], isEmpty);
    final relation = (place['relations'] as List).single as Map;
    expect(relation['kind'], 'axt.related');

    final person = responsiblePersonValue(sender, home, includePrivate: false);
    expect(person?['display_name'], 'Eva Weber');
    expect((person?['phones'] as List).single, {
      'label': '',
      'number': '+49 30 1234',
    });
    expect((person?['emails'] as List).single, {
      'label': '',
      'address': 'eva@example.org',
    });
  });

  test('without a responsible person the Place keeps phone and email', () {
    final bare = sender.createClowder('Shelter');
    sender.append(bare, 'f:phone', '+49 30 9999');
    sender.append(bare, 'f:email', 'info@example.org');
    expect(responsiblePersonValue(sender, bare, includePrivate: false), isNull);
    final place = placeValue(sender, bare, includePrivate: false);
    expect((place['phones'] as List).single, {
      'label': '',
      'number': '+49 30 9999',
    });
    expect((place['emails'] as List).single, {
      'label': '',
      'address': 'info@example.org',
    });
    expect(place['relations'], isEmpty);
    expect(place['address'], isNull);
  });

  test('a private value stays home unless private data is shared', () {
    sender.setFieldPrivate(home, 'f:address', true);
    expect(placeValue(sender, home, includePrivate: false)['address'], isNull);
    expect(
        placeValue(sender, home, includePrivate: true)['address'], isNotNull);
  });

  test('a share carries the Place and the Person of the Cats', () {
    final records = shareRecords(sender, [mimi],
            kinds: const ShareKinds(), includePrivate: false, today: today)
        .records;
    final types = records.map((r) => r.type?.name);
    expect(types, contains(AxtTypes.place));
    expect(types, contains(AxtTypes.person));
  });

  test('a received Place becomes a Clowder with its responsible person',
      () async {
    final (plan, result) = await receive(await export());
    expect(plan.placeChoice.values.single, isNull);
    expect(result.skipped, isEmpty);
    final clowder = keeper.clowders().single;
    expect(clowder.name, 'Foster home Weber');
    expect(
        keeper.current(clowder.id, 'f:address'), 'Lindenweg 3, 12345 Berlin');
    expect(keeper.current(clowder.id, 'f:responsible'), 'Eva Weber');
    expect(keeper.current(clowder.id, 'f:phone'), '+49 30 1234');
    expect(keeper.current(clowder.id, 'f:email'), 'eva@example.org');
    expect(keeper.current(clowder.id, 'f:remarks'), 'Ring twice');
  });

  test('a Place suggests the Clowder of the same name, and updates it',
      () async {
    final own = keeper.createClowder('foster home weber');
    final (plan, _) = await receive(await export());
    expect(plan.placeChoice.values.single, own);
    expect(keeper.clowders(), hasLength(1));
    expect(keeper.current(own, 'f:responsible'), 'Eva Weber');

    sender.append(home, 'f:responsible', 'Max Weber');
    final (again, _) = await receive(await export());
    expect(again.placeChoice.values.single, own);
    expect(keeper.current(own, 'f:responsible'), 'Max Weber');
  });

  test('the keeper can send a Place to a new Clowder', () async {
    final own = keeper.createClowder('Foster home Weber');
    await receive(await export(),
        choose: (plan) => plan.placeChoice.updateAll((_, __) => null));
    expect(keeper.clowders(), hasLength(2));
    expect(keeper.current(own, 'f:responsible'), isNull);
  });
}
