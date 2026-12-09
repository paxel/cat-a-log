import 'dart:typed_data';

import 'package:avro/avro.dart';
import 'package:catalog_core/catalog_core.dart';
import 'package:test/test.dart';

/// Where a Cat lived as AXT relations of kind `axt.located_at` to the
/// Places of its Clowders (cat-1046).
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore sender, keeper;
  late String foster, forever, mimi;
  final today = DateTime(2026, 12, 8);

  setUp(() {
    sender = CatalogStore.inMemory()..author = 'Vet';
    keeper = CatalogStore.inMemory()..author = 'Anna';
    foster = sender.createClowder('Foster home');
    forever = sender.createClowder('Forever home');
    mimi = sender.createCat('Mimi',
        clowderId: foster, date: DateTime(2026, 3, 1, 10, 30));
    sender.moveCat(mimi, forever, date: DateTime(2026, 6, 15, 9));
  });

  tearDown(() {
    sender.close();
    keeper.close();
  });

  Map<String, Object?> target(Map<String, Object?> relation) =>
      switch (relation['target']) {
        final Branch t => t.value as Map<String, Object?>,
        final Object? t => t as Map<String, Object?>,
      };

  Future<Uint8List> export() async =>
      (await writeExportFile(sender, await openAxtNode(sender), [mimi],
              kinds: const ShareKinds(), includePrivate: false, today: today))
          .file;

  Future<void> receive(Uint8List file) async {
    final node = await openAxtNode(keeper);
    final plan = await planReceive(keeper, node, await node.inspect(file));
    await applyReceive(keeper, node, plan, acceptSender: true);
  }

  test('each stay is one relation from its Move in to its Move out', () {
    final stays = locatedAtRelations(sender, mimi);
    expect(stays, hasLength(2));
    expect(stays.map((r) => r['kind']), everyElement('axt.located_at'));
    expect(target(stays.first)['id'], axtIdOf(foster));
    expect(target(stays.first)['type'], AxtTypes.place);
    expect(wallClockOf(stays.first['start']), DateTime(2026, 3, 1));
    expect(wallClockOf(stays.first['end']), DateTime(2026, 6, 15));
    expect(target(stays.last)['id'], axtIdOf(forever));
    expect(stays.last['end'], isNull);
  });

  test('a Stray between two homes ends the stay without a new one', () {
    sender.moveCat(mimi, null, date: DateTime(2026, 9, 1));
    sender.moveCat(mimi, foster, date: DateTime(2026, 10, 1));
    final stays = staysOf(sender, mimi);
    expect(stays.map((s) => s.clowder), [foster, forever, foster]);
    expect(stays[1].end?.toLocal(), DateTime(2026, 9, 1));
    expect(stays.last.end, isNull);
  });

  test('a share sends the Places of every home the Cat lived in', () {
    final places = placeRecords(sender, [mimi], includePrivate: false);
    expect(places.map((r) => r.id), [axtIdOf(foster), axtIdOf(forever)]);
  });

  test('received stays become the Moves of the Cat, once', () async {
    await receive(await export());
    final cat = keeper.cats().single.id;
    final homes = {for (final c in keeper.clowders()) c.name: c.id};
    expect(keeper.current(cat, Keys.clowder), homes['Forever home']);
    final moves = keeper.fieldHistory(cat, Keys.clowder).reversed.toList();
    expect(moves.map((e) => (e.value, e.date.toLocal())), [
      (homes['Foster home'], DateTime(2026, 3, 1)),
      (homes['Forever home'], DateTime(2026, 6, 15)),
    ]);

    await receive(await export());
    expect(keeper.fieldHistory(cat, Keys.clowder), hasLength(2));
  });

  test('a stay that ended with no new home makes the Cat a Stray', () async {
    sender.moveCat(mimi, null, date: DateTime(2026, 9, 1));
    await receive(await export());
    final cat = keeper.cats().single.id;
    expect(keeper.current(cat, Keys.clowder), isNull);
    expect(keeper.fieldHistory(cat, Keys.clowder).first.date.toLocal(),
        DateTime(2026, 9, 1));
  });
}
