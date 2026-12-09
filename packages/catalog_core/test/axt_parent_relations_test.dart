import 'dart:typed_data';

import 'package:avro/avro.dart';
import 'package:catalog_core/catalog_core.dart';
import 'package:test/test.dart';

/// A Cat's Mother and Father as AXT relations of kind `axt.parent`
/// (cat-1045).
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore sender, keeper;
  late String mama, papa, kitten;
  final today = DateTime(2026, 12, 8);

  setUp(() {
    sender = CatalogStore.inMemory()..author = 'Vet';
    keeper = CatalogStore.inMemory()..author = 'Anna';
    mama = sender.createCat('Mama');
    papa = sender.createCat('Papa');
    kitten = sender.createCat('Kitten');
    sender.append(kitten, 'f:mother', mama);
    sender.append(kitten, 'f:father', papa);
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

  Future<Uint8List> export(List<String> cats) async =>
      (await writeExportFile(sender, await openAxtNode(sender), cats,
              kinds: const ShareKinds(), includePrivate: false, today: today))
          .file;

  Future<void> receive(Uint8List file) async {
    final node = await openAxtNode(keeper);
    final plan = await planReceive(keeper, node, await node.inspect(file));
    await applyReceive(keeper, node, plan, acceptSender: true);
  }

  String catNamed(String name) =>
      keeper.cats().firstWhere((c) => c.name == name).id;

  test('Mother and Father go as parent relations with their role', () {
    final relations = parentRelations(sender, kitten, includePrivate: false);
    expect(relations, hasLength(2));
    expect(relations.map((r) => r['kind']), everyElement('axt.parent'));
    expect(relations.map((r) => r['attributes']), [
      {'role': 'mother'},
      {'role': 'father'},
    ]);
    expect(target(relations.first)['id'], axtIdOf(mama));
    expect(target(relations.first)['text'], 'Mama');
    expect(petValue(sender, kitten, includePrivate: false)['relations'],
        hasLength(2));
  });

  test('a private Mother stays home', () {
    sender.setFieldPrivate(kitten, 'f:mother', true);
    final relations = parentRelations(sender, kitten, includePrivate: false);
    expect(relations.single['attributes'], {'role': 'father'});
    expect(parentRelations(sender, kitten, includePrivate: true), hasLength(2));
  });

  test('a received kitten gets the Mother and Father of the same file',
      () async {
    // The kitten comes first: its parents are taken after it.
    await receive(await export([kitten, mama, papa]));
    final k = catNamed('Kitten');
    expect(keeper.current(k, 'f:mother'), catNamed('Mama'));
    expect(keeper.current(k, 'f:father'), catNamed('Papa'));
  });

  test('a parent that never came is left out', () async {
    await receive(await export([kitten]));
    final k = catNamed('Kitten');
    expect(keeper.current(k, 'f:mother'), isNull);
    expect(keeper.current(k, 'f:father'), isNull);
  });
}
