import 'package:avro/avro.dart';
import 'package:catalog_core/catalog_core.dart';
import 'package:test/test.dart';

/// Unit Values as AXT Measurements (cat-1034).
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore store;
  late String mimi;

  setUp(() {
    store = CatalogStore.inMemory()..author = 'Anna';
    mimi = store.createCat('Mimi');
    store.append(mimi, 'f:weight', '3200', date: DateTime(2026, 9, 1));
    store.append(mimi, 'f:weight', '3450', date: DateTime(2026, 10, 1));
  });

  tearDown(() => store.close());

  test('every dated value is its own Measurement', () {
    final records = measurementRecords(store, [mimi], includePrivate: false);
    expect(records, hasLength(2));
    final values = [for (final r in records) r.value ?? const {}];
    expect(values.map((v) => v['value']), containsAll([3200.0, 3450.0]));
    final first = values.firstWhere((v) => v['value'] == 3200.0);
    expect(first['quantity'], 'Weight');
    expect(first['unit'], 'g');
    expect(first['subject'], 'Mimi');
    expect(wallClockOf(first['measured_at']), DateTime(2026, 9, 1));
    expect(first['relations'], hasLength(1));
    for (final v in values) {
      AvroCodec(writer: axtType(AxtTypes.measurement).schema)
          .encodeSingleObject(v);
    }
  });

  test('the same value is the same record every time', () {
    final a = measurementRecords(store, [mimi], includePrivate: false);
    final b = measurementRecords(store, [mimi], includePrivate: false);
    expect([for (final r in a) r.id], [for (final r in b) r.id]);
  });

  test('a private Field stays home', () {
    store.setFieldPrivate(mimi, 'f:weight', true);
    expect(measurementRecords(store, [mimi], includePrivate: false), isEmpty);
    expect(
        measurementRecords(store, [mimi], includePrivate: true), hasLength(2));
  });

  test('the base units have UCUM codes both ways', () {
    for (final d in Dimension.values) {
      expect(dimensionOfUcum(ucumOf(d)), d);
    }
    expect(dimensionOfUcum('[lb_av]'), isNull);
  });
}
