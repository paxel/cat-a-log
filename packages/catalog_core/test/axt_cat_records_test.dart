import 'dart:typed_data';

import 'package:avro/avro.dart';
import 'package:axt_protocol/axt_protocol.dart';
import 'package:catalog_core/catalog_core.dart';
import 'package:test/test.dart';

/// A Cat as an AXT Pet with the catalog's other Fields as an extension
/// (cat-1032).
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore store;
  late String mimi;

  setUp(() {
    store = CatalogStore.inMemory()..author = 'Anna';
    mimi = store.createCat('Mimi');
    store.append(mimi, 'f:gender', 'female');
    store.append(mimi, 'f:breed', 'Maine Coon');
    store.append(mimi, 'f:neutered', 'yes');
    store.append(mimi, 'f:birthdate', '2024-05');
    store.append(mimi, 'f:chipid', '276098106543210');
    store.append(mimi, 'f:remarks', 'Shy with dogs.');
    store.append(mimi, 'f:color', 'tabby');
  });

  tearDown(() => store.close());

  test('a cat keeps its UUID; other ids get a stable one', () {
    expect(axtIdOf(mimi), mimi.substring('cat:'.length));
    final derived = axtIdOf('clowder:home-1');
    expect(derived, axtIdOf('clowder:home-1'));
    expect(derived, isNot(axtIdOf('clowder:home-2')));
    expect(derived, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-8')));
  });

  test('the Pet carries the Fields it has', () {
    final pet = petValue(store, mimi, includePrivate: false);
    expect(pet['name'], 'Mimi');
    expect(pet['species'], 'cat');
    expect(pet['breed'], 'Maine Coon');
    expect(pet['sex'], 'FEMALE');
    expect(pet['neutered'], isTrue);
    expect(pet['birthday'], {'year': 2024, 'month': 5, 'day': null});
    expect(pet['microchip'], '276098106543210');
    expect(pet['notes'], 'Shy with dogs.');
    expect(pet['extensions'], isEmpty);
    // The value fits the type: encoding it does not throw.
    AvroCodec(writer: axtType(AxtTypes.pet).schema).encodeSingleObject(pet);
  });

  test('a cat without values is a Pet of defaults', () {
    final bare = store.createCat('Nobody');
    final pet = petValue(store, bare, includePrivate: true);
    expect(pet['sex'], 'UNKNOWN');
    expect(pet['neutered'], isNull);
    expect(pet['birthday'], isNull);
    expect(pet['microchip'], '');
  });

  test('a private value stays home unless the share sends private data', () {
    store.setFieldPrivate(mimi, 'f:chipid', true);
    expect(petValue(store, mimi, includePrivate: false)['microchip'], '');
    expect(petValue(store, mimi, includePrivate: true)['microchip'],
        '276098106543210');
  });

  test('the other Fields travel as the extension and read back', () {
    final pet = petValue(store, mimi, includePrivate: false, withFields: true);
    final extensions = pet['extensions'] as List<Object?>;
    final extension = extensions.single as Map<String, Object?>;
    expect(extension['name'], catFieldsType);
    final type = catFieldsDescription(store);
    final names = [for (final f in type.schema.fields) f.name];
    expect(names, contains('f_color'));
    expect(names, isNot(contains('f_breed')));
    expect(names, isNot(contains('f_weight')));
    expect(names, isNot(contains('f_mother')));
    final codec = AvroCodec(writer: type.schema);
    final back = codec.decodeSingleObject(extension['data'] as Uint8List)
        as Map<String, Object?>;
    expect(back['f_color'], 'tabby');
    AvroCodec(writer: axtType(AxtTypes.pet).schema).encodeSingleObject(pet);
  });

  test('a new Field gives the extension a new version', () {
    final before = catFieldsDescription(store);
    store.defineField('Vet', FieldType.text, scope: FieldScope.cat);
    final after = catFieldsDescription(store);
    expect(after.schema.fields.length, before.schema.fields.length + 1);
    expect(after.fingerprint, isNot(before.fingerprint));
  });

  test('a Pet goes through a file', () async {
    final other = CatalogStore.inMemory();
    addTearDown(other.close);
    final sender = await openAxtNode(store);
    final receiver = await openAxtNode(other);
    final file = await sender.writeFile([
      OutgoingRecord(
        axtIdOf(mimi),
        axtType(AxtTypes.pet),
        petValue(store, mimi, includePrivate: false, withFields: true),
        withLinks: true,
      ),
    ], receiver: receiver.publicKey);
    final got = <RecordChange>[];
    await receiver.apply(await receiver.inspect(file),
        acceptSender: true,
        onRecord: (c) async => got.add(c),
        currentValue: (s, i) async => null);
    expect(got.single.id, axtIdOf(mimi));
    expect(got.single.value?['breed'], 'Maine Coon');
    expect(got.single.value?['extensions'], hasLength(1));
  });
}
