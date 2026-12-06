import 'package:axt_protocol/axt_protocol.dart';

import '../fields.dart';
import '../store.dart';
import '../units.dart';
import 'axt_node.dart';
import 'axt_values.dart';
import 'cat_records.dart';

/// The UCUM code of a Dimension's base unit (AXT Measurement `unit`).
String ucumOf(Dimension d) => switch (d) {
      Dimension.weight => 'g',
      Dimension.length => 'cm',
      Dimension.volume => 'mL',
      Dimension.temperature => 'Cel',
    };

/// The Dimension whose base unit is the UCUM code [unit], or null.
Dimension? dimensionOfUcum(String unit) {
  for (final d in Dimension.values) {
    if (ucumOf(d) == unit) return d;
  }
  return null;
}

/// Every dated value of every Unit Value Field of the Cats [catIds], each
/// as an AXT Measurement related to its Pet (cat-1034).
///
/// A plan (a reminder) is not a measurement, and the values of a private
/// Field stay home unless [includePrivate].
List<OutgoingRecord> measurementRecords(
  CatalogStore store,
  Iterable<String> catIds, {
  required bool includePrivate,
}) {
  final type = axtType(AxtTypes.measurement);
  final defs = [
    for (final def in store.fieldDefs(scope: FieldScope.cat))
      if (def.type == FieldType.unitValue) def,
  ];
  final records = <OutgoingRecord>[];
  for (final cat in {for (final id in catIds) store.resolveEntity(id)}) {
    for (final def in defs) {
      if (!includePrivate && store.isFieldPrivate(cat, def.key)) continue;
      for (final e in store.fieldHistory(cat, def.key)) {
        final amount = double.tryParse(e.value ?? '');
        if (e.reminder || amount == null) continue;
        final id = 'measurement:${e.device}:${e.dseq}';
        records.add(OutgoingRecord(axtIdOf(id), type, {
          'quantity': def.name,
          'value': amount,
          'unit': ucumOf(def.unitDimension),
          'measured_at': floatingDateTime(e.date.toLocal()),
          'subject': store.current(cat, Keys.name) ?? '',
          'notes': '',
          'relations': [relationToPet(store, id, cat)],
          'extensions': <Object?>[],
        }));
      }
    }
  }
  return records;
}
