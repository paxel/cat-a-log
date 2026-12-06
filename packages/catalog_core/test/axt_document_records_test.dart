import 'dart:typed_data';

import 'package:avro/avro.dart';
import 'package:catalog_core/catalog_core.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

/// A cat's photos as AXT Documents (cat-1036).
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore store;
  late String mimi;

  Uint8List jpeg() => Uint8List.fromList(img.encodeJpg(img.Image(
        width: 4,
        height: 4,
      )));

  setUp(() {
    store = CatalogStore.inMemory()..author = 'Anna';
    mimi = store.createCat('Mimi');
  });

  tearDown(() => store.close());

  test('every photo is a Document related to its Pet', () {
    final hash = store.addImage(mimi, jpeg(), date: DateTime(2026, 10, 3));
    final result = documentRecords(store, [mimi], includePrivate: false);
    expect(result.tooLarge, isEmpty);
    final value = result.records.single.value ?? const {};
    expect(value['title'], 'Mimi');
    expect(value['file_name'], '$hash.jpg');
    expect(value['media_type'], 'image/jpeg');
    expect(value['content'], isA<Uint8List>());
    expect(value['dated'], {'year': 2026, 'month': 10, 'day': 3});
    expect(value['relations'], hasLength(1));
    AvroCodec(writer: axtType(AxtTypes.document).schema)
        .encodeSingleObject(value);
  });

  test('a private photo stays home unless private data goes', () {
    final hash = store.addImage(mimi, jpeg());
    store.setFieldPrivate(mimi, Keys.image(hash), true);
    expect(
        documentRecords(store, [mimi], includePrivate: false).records, isEmpty);
    expect(documentRecords(store, [mimi], includePrivate: true).records,
        hasLength(1));
  });

  test('a cat without photos sends no Documents', () {
    expect(
        documentRecords(store, [mimi], includePrivate: true).records, isEmpty);
  });
}
