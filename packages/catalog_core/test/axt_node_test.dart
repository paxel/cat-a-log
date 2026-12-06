import 'dart:typed_data';

import 'package:axt_protocol/axt_protocol.dart';
import 'package:catalog_core/catalog_core.dart';
import 'package:test/test.dart';

/// Each catalog's AXT key and the AXT library's state in the catalog
/// database (cat-1031).
void main() {
  setUpAll(useSystemSqlite);

  test('the AXT key is made once per catalog and apart from the sync key', () {
    final store = CatalogStore.inMemory();
    addTearDown(store.close);
    final seed = store.axtSeed;
    expect(seed, hasLength(32));
    expect(store.axtSeed, seed);
    expect(seed, isNot(store.signingKey.seed));
    final other = CatalogStore.inMemory();
    addTearDown(other.close);
    expect(other.axtSeed, isNot(seed));
  });

  test('the store reads, writes, lists and deletes by prefix', () async {
    final store = CatalogStore.inMemory();
    addTearDown(store.close);
    final axt = CatalogAxtStore(store);
    await axt.write('record/a/1', Uint8List.fromList([1]));
    await axt.write('record/a/2', Uint8List.fromList([2]));
    await axt.write('sender/a', Uint8List.fromList([3]));
    expect(await axt.read('record/a/2'), [2]);
    expect(await axt.read('nothing'), isNull);
    expect((await axt.list('record/a/'))..sort(), ['record/a/1', 'record/a/2']);
    await axt.delete('record/a/1');
    expect(await axt.list('record/'), ['record/a/2']);
  });

  test('a failing transaction leaves the store and the catalog as they were',
      () async {
    final store = CatalogStore.inMemory()..author = 'Anna';
    addTearDown(store.close);
    final axt = CatalogAxtStore(store);
    final before = store.cats().length;
    await expectLater(
      axt.transaction(() async {
        await axt.write('k', Uint8List.fromList([1]));
        store.transaction(() => store.createCat('Mimi'));
        throw StateError('broken file');
      }),
      throwsStateError,
    );
    expect(await axt.read('k'), isNull);
    expect(store.cats(), hasLength(before));
  });

  test('every example type has a valid description', () {
    for (final name in AxtTypes.all) {
      expect(axtType(name).name, name);
    }
    expect(() => axtType('org.example.Nothing'), throwsArgumentError);
  });

  test('two catalogs exchange a Pet through a file', () async {
    final a = CatalogStore.inMemory();
    final b = CatalogStore.inMemory();
    addTearDown(a.close);
    addTearDown(b.close);
    final sender = await openAxtNode(a);
    final receiver = await openAxtNode(b);
    final id = newRecordId();
    final file = await sender.writeFile([
      OutgoingRecord(id, axtType(AxtTypes.pet), {
        'name': 'Mimi',
        'species': 'cat',
        'breed': '',
        'sex': 'FEMALE',
        'neutered': null,
        'birthday': null,
        'microchip': '',
        'notes': '',
        'relations': <Object?>[],
        'extensions': <Object?>[],
      }),
    ], receiver: receiver.publicKey);
    final preview = await receiver.inspect(file);
    expect(preview.appName, 'cat(a)log');
    expect(preview.firstContact, isTrue);
    expect(preview.fitting, {AxtTypes.pet: 1});
    final got = <RecordChange>[];
    final result = await receiver.apply(
      preview,
      acceptSender: true,
      onRecord: (change) async => got.add(change),
      currentValue: (sender, id) async => null,
    );
    expect(result.accepted, isTrue);
    expect(got.single.value?['name'], 'Mimi');
    expect(b.axtKeys('sender/'), hasLength(1));
  });
}
